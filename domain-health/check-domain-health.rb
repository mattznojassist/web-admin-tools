#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "optparse"
require "resolv"
require "socket"
require "time"
require "timeout"
require "uri"

class DomainHealth
  Result = Struct.new(:level, :name, :message, keyword_init: true)

  def initialize(config, inventory: nil, timeout_seconds: 12)
    @config = config
    @inventory = inventory
    @timeout_seconds = timeout_seconds
    @results = []
    @tls_checked = {}
  end

  attr_reader :results

  def run
    validate_config
    check_inventory if @inventory
    @config.fetch("targets").each { |target| check_target(target, known_issue: false) }
    @config.fetch("known_issues", []).each { |target| check_target(target, known_issue: true) }
    self
  end

  def failed?
    @results.any? { |result| result.level == "FAIL" }
  end

  def summary
    counts = @results.group_by(&:level).transform_values(&:length)
    {
      "domain" => @config.fetch("domain"),
      "checked_at" => Time.now.utc.iso8601,
      "counts" => { "pass" => counts.fetch("PASS", 0), "warn" => counts.fetch("WARN", 0), "fail" => counts.fetch("FAIL", 0), "info" => counts.fetch("INFO", 0) },
      "ok" => !failed?,
      "results" => @results.map { |r| { "level" => r.level, "name" => r.name, "message" => r.message } }
    }
  end

  private

  def validate_config
    raise "config.domain is required" unless @config["domain"].is_a?(String)
    raise "config.targets must be an array" unless @config["targets"].is_a?(Array)
    if @config["registered_domains"]
      raise "config.registered_domains must be an array" unless @config["registered_domains"].is_a?(Array)
      raise "config.zone_domains must be an array" unless @config["zone_domains"].is_a?(Array)
    end

    (@config.fetch("targets") + @config.fetch("known_issues", [])).each do |target|
      raise "target name is required" unless target["name"].is_a?(String)
      uri = URI.parse(target.fetch("url"))
      raise "target URL must use HTTPS: #{target['url']}" unless uri.is_a?(URI::HTTPS)
    end
  end

  def add(level, name, message)
    @results << Result.new(level: level, name: name, message: message)
  end

  def check_inventory
    return check_multi_zone_inventory if @inventory.key?("zones")

    records = @inventory.fetch("web_dns")
    routes = @inventory.fetch("worker_routes")
    proxied_hosts = records.select { |record| record["proxied"] }.map { |record| record.fetch("name") }.uniq.sort

    inventory_config = @config.fetch("inventory")
    required = inventory_config.fetch("required_proxied_hosts").sort
    known = inventory_config.fetch("known_issue_hosts", []).sort
    expected = (required + known).uniq.sort

    missing_required = required - proxied_hosts
    unexpected = proxied_hosts - expected
    missing_known = known - proxied_hosts

    add(missing_required.empty? ? "PASS" : "FAIL", "Cloudflare inventory", missing_required.empty? ? "all required proxied hosts are present" : "missing required hosts: #{missing_required.join(', ')}")
    add(unexpected.empty? ? "PASS" : "FAIL", "Cloudflare inventory", unexpected.empty? ? "no unexpected proxied web hosts" : "unexpected proxied hosts: #{unexpected.join(', ')}")
    add("INFO", "Cloudflare inventory", "known-issue hosts no longer present: #{missing_known.join(', ')}") unless missing_known.empty?

    actual_routes = routes.map { |route| [route.fetch("pattern"), route.fetch("script")] }.sort
    expected_routes = inventory_config.fetch("worker_routes").map { |route| [route.fetch("pattern"), route.fetch("script")] }.sort
    if actual_routes == expected_routes
      add("PASS", "Cloudflare Worker routes", "routes match the approved manifest")
    else
      add("FAIL", "Cloudflare Worker routes", "route inventory differs from the approved manifest")
    end
  rescue KeyError, TypeError => e
    add("FAIL", "Cloudflare inventory", "invalid inventory data: #{e.message}")
  end

  def check_multi_zone_inventory
    check_registrations

    zones = @inventory.fetch("zones")
    zones_by_name = zones.to_h { |zone| [zone.fetch("name"), zone] }
    expected_zone_names = @config.fetch("zone_domains").sort
    actual_zone_names = zones_by_name.keys.sort

    missing_zones = expected_zone_names - actual_zone_names
    unexpected_zones = actual_zone_names - expected_zone_names
    add(missing_zones.empty? ? "PASS" : "FAIL", "Cloudflare zones", missing_zones.empty? ? "all expected DNS zones are present" : "missing zones: #{missing_zones.join(', ')}")
    add(unexpected_zones.empty? ? "PASS" : "FAIL", "Cloudflare zones", unexpected_zones.empty? ? "no unexpected DNS zones" : "unexpected zones: #{unexpected_zones.join(', ')}")

    @config.fetch("inventory").fetch("zones").each do |zone_config|
      name = zone_config.fetch("name")
      zone = zones_by_name[name]
      next unless zone

      if zone["status"] == "active" && zone["paused"] == false
        add("PASS", name, "Cloudflare zone is active and not paused")
      else
        add("FAIL", name, "Cloudflare zone status is #{zone['status'].inspect}; paused=#{zone['paused'].inspect}")
      end

      records = zone.fetch("web_dns")
      all_web_hosts = records.map { |record| record.fetch("name") }.uniq.sort
      proxied_hosts = records.select { |record| record["proxied"] }.map { |record| record.fetch("name") }.uniq.sort
      required_web_hosts = zone_config.fetch("required_web_hosts", []).sort
      required_proxied_hosts = zone_config.fetch("required_proxied_hosts", []).sort
      known_proxied_hosts = zone_config.fetch("known_issue_hosts", []).sort
      expected_proxied_hosts = (required_proxied_hosts + known_proxied_hosts).uniq.sort

      missing_web = required_web_hosts - all_web_hosts
      missing_proxied = required_proxied_hosts - proxied_hosts
      unexpected_proxied = proxied_hosts - expected_proxied_hosts

      add(missing_web.empty? ? "PASS" : "FAIL", "#{name} DNS inventory", missing_web.empty? ? "all required web hosts are present" : "missing web hosts: #{missing_web.join(', ')}")
      add(missing_proxied.empty? ? "PASS" : "FAIL", "#{name} DNS inventory", missing_proxied.empty? ? "all required proxied hosts are present" : "missing proxied hosts: #{missing_proxied.join(', ')}")
      add(unexpected_proxied.empty? ? "PASS" : "FAIL", "#{name} DNS inventory", unexpected_proxied.empty? ? "no unexpected proxied web hosts" : "unexpected proxied hosts: #{unexpected_proxied.join(', ')}")

      actual_routes = zone.fetch("worker_routes").map { |route| [route.fetch("pattern"), route["script"]] }.sort
      expected_routes = zone_config.fetch("worker_routes", []).map { |route| [route.fetch("pattern"), route["script"]] }.sort
      add(actual_routes == expected_routes ? "PASS" : "FAIL", "#{name} Worker routes", actual_routes == expected_routes ? "routes match the approved manifest" : "route inventory differs from the approved manifest")
    end
  rescue KeyError, TypeError => e
    add("FAIL", "Cloudflare inventory", "invalid multi-zone inventory data: #{e.message}")
  end

  def check_registrations
    registrations = @inventory.fetch("registrations")
    registrations_by_name = registrations.to_h { |domain| [domain.fetch("name"), domain] }
    expected = @config.fetch("registered_domains").sort
    actual = registrations_by_name.keys.sort

    missing = expected - actual
    unexpected = actual - expected
    add(missing.empty? ? "PASS" : "FAIL", "Domain registrations", missing.empty? ? "all expected registered domains are present" : "missing registrations: #{missing.join(', ')}")
    add(unexpected.empty? ? "PASS" : "FAIL", "Domain registrations", unexpected.empty? ? "no unexpected registered domains" : "new registrations require review: #{unexpected.join(', ')}")

    warn_days = @config.fetch("registration_warn_days", 60).to_i
    expected.each do |name|
      domain = registrations_by_name[name]
      next unless domain

      expires_at = Time.parse(domain.fetch("expires_at"))
      days = ((expires_at - Time.now) / 86_400).floor
      add(days >= warn_days ? "PASS" : "FAIL", name, "registration valid for #{days} more days")
      add(domain["auto_renew"] == true ? "PASS" : "FAIL", name, domain["auto_renew"] == true ? "registrar auto-renew is enabled" : "registrar auto-renew is disabled")
      add(domain["locked"] == true ? "PASS" : "FAIL", name, domain["locked"] == true ? "registrar lock is enabled" : "registrar lock is disabled")
      check_nameservers(name)
    rescue ArgumentError, KeyError, TypeError => e
      add("FAIL", name, "invalid registrar expiration data: #{e.message}")
    end
  end

  def check_nameservers(name)
    nameservers = []
    Timeout.timeout(@timeout_seconds) do
      Resolv::DNS.open do |dns|
        nameservers = dns.getresources(name, Resolv::DNS::Resource::IN::NS).map { |record| record.name.to_s.downcase }.uniq.sort
      end
    end

    if nameservers.size >= 2
      add("PASS", name, "#{nameservers.size} authoritative nameservers resolve")
    else
      add("FAIL", name, "fewer than two authoritative nameservers resolve")
    end
  rescue StandardError => e
    add("FAIL", name, "nameserver lookup failed: #{e.class}: #{e.message}")
  end

  def check_target(target, known_issue:)
    name = target.fetch("name")
    https_uri = URI.parse(target.fetch("url"))

    http_upgrade = target.fetch("http_upgrade", true)
    check_http_upgrade(name, https_uri, target, known_issue: http_upgrade == "known_issue") unless http_upgrade == false

    response, error = request(https_uri)
    if error
      if known_issue && target["expect_tls_failure"] && error.is_a?(OpenSSL::SSL::SSLError)
        add("WARN", name, "known issue unchanged: HTTPS TLS handshake fails")
      else
        add("FAIL", name, "HTTPS request failed: #{error.class}: #{error.message}")
      end
      return
    end

    status = response.code.to_i
    expected_statuses = Array(target.fetch("https_status", [200])).map(&:to_i)

    if known_issue
      check_known_issue_response(target, response, status)
      return
    end

    if expected_statuses.include?(status)
      add("PASS", name, "HTTPS returned expected status #{status}")
    else
      add("FAIL", name, "HTTPS returned #{status}; expected #{expected_statuses.join(' or ')}")
    end

    if target.key?("https_redirect_url")
      location = response["location"]
      resolved = location && URI.join(https_uri.to_s, location).to_s
      expected = target.fetch("https_redirect_url")
      add(resolved == expected ? "PASS" : "FAIL", name, resolved == expected ? "HTTPS redirects to the approved URL" : "HTTPS redirect target differs: #{resolved || '(missing Location)'}")
    end

    if target.key?("redirect_host_suffix")
      location = response["location"]
      host = begin
        location ? URI.join(https_uri.to_s, location).host.to_s.downcase : ""
      rescue URI::InvalidURIError
        ""
      end
      suffix = target.fetch("redirect_host_suffix").downcase
      matches = host == suffix || host.end_with?(".#{suffix}")
      add(matches ? "PASS" : "FAIL", name, matches ? "redirect leads to the approved authentication host" : "redirect does not lead to the approved authentication host")
    end

    if target.key?("body_equals")
      expected_body = target.fetch("body_equals")
      if response.body == expected_body
        add("PASS", name, "response body exactly matches the approved content")
      else
        add("FAIL", name, "response body differs from the approved content")
      end
    end

    target.fetch("required_headers", {}).each do |header, expected|
      actual = response[header]
      if actual && Regexp.new(expected, Regexp::IGNORECASE).match?(actual)
        add("PASS", name, "header #{header} is present and valid")
      else
        add("FAIL", name, "header #{header} missing or unexpected")
      end
    end

    check_tls(name, https_uri.host)
  end

  def check_known_issue_response(target, response, status)
    name = target.fetch("name")
    if (200..399).cover?(status)
      add("INFO", name, "known issue may be resolved: HTTPS returned #{status}")
      check_tls(name, URI.parse(target.fetch("url")).host)
      return
    end

    expected_statuses = Array(target.fetch("https_status", [])).map(&:to_i)
    body_marker = target["body_contains"]
    status_matches = expected_statuses.empty? || expected_statuses.include?(status)
    body_matches = body_marker.nil? || response.body.include?(body_marker)

    if status_matches && body_matches
      add("WARN", name, "known issue unchanged: HTTPS returned #{status}#{body_marker ? " with marker #{body_marker}" : ""}")
    else
      add("FAIL", name, "known issue changed unexpectedly: HTTPS returned #{status}")
    end
  end

  def check_http_upgrade(name, https_uri, target, known_issue: false)
    http_uri = URI.parse(https_uri.to_s.sub(/\Ahttps:/, "http:"))
    response, error = request(http_uri)
    if error
      add("FAIL", name, "HTTP upgrade check failed: #{error.class}: #{error.message}")
      return
    end


    if known_issue
      if [301, 308].include?(response.code.to_i)
        location = response["location"]
        resolved = location && URI.join(http_uri.to_s, location).to_s
        expected = target.fetch("http_redirect_url", https_uri.to_s)
        add(resolved == expected ? "INFO" : "FAIL", name, resolved == expected ? "known HTTP issue may be resolved: permanent HTTPS redirect is active" : "known HTTP issue changed: redirect target is #{resolved || '(missing Location)'}")
      elsif Array(target.fetch("known_http_status", [200])).map(&:to_i).include?(response.code.to_i)
        add("WARN", name, "known issue unchanged: HTTP remains available with status #{response.code}")
      else
        add("FAIL", name, "known HTTP issue changed unexpectedly: status #{response.code}")
      end
      return
    end

    unless [301, 308].include?(response.code.to_i)
      add("FAIL", name, "HTTP returned #{response.code}, not a permanent HTTPS redirect")
      return
    end

    location = response["location"]
    resolved = location && URI.join(http_uri.to_s, location).to_s
    expected = target.fetch("http_redirect_url", https_uri.to_s)
    if resolved == expected
      add("PASS", name, "HTTP permanently redirects to the exact HTTPS URL")
    else
      add("FAIL", name, "HTTP redirect target differs: #{resolved || '(missing Location)'}")
    end
  end

  def request(uri)
    http = Net::HTTP.new(uri.host, uri.port, nil)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = @timeout_seconds
    http.read_timeout = @timeout_seconds
    http.write_timeout = @timeout_seconds if http.respond_to?(:write_timeout=)
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER if http.use_ssl?
    request = Net::HTTP::Get.new(uri.request_uri.empty? ? "/" : uri.request_uri)
    request["User-Agent"] = "mattz-domain-health/1.0"
    [http.request(request), nil]
  rescue StandardError => e
    [nil, e]
  end

  def check_tls(name, host)
    return if @tls_checked[host]
    @tls_checked[host] = true

    tcp = nil
    ssl = nil
    Timeout.timeout(@timeout_seconds) do
      tcp = TCPSocket.new(host, 443)
      context = OpenSSL::SSL::SSLContext.new
      context.set_params(verify_mode: OpenSSL::SSL::VERIFY_PEER)
      ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
      ssl.hostname = host
      ssl.sync_close = true
      ssl.connect
      ssl.post_connection_check(host)
      cert = ssl.peer_cert
      days = ((cert.not_after - Time.now) / 86_400).floor
      warn_days = @config.fetch("tls_warn_days", 21).to_i
      add(days >= warn_days ? "PASS" : "FAIL", name, "TLS certificate valid for #{days} more days")
    end
  rescue StandardError => e
    add("FAIL", name, "TLS validation failed: #{e.class}: #{e.message}")
  ensure
    ssl&.close rescue nil
    tcp&.close rescue nil
  end
end

options = {
  config: File.expand_path("targets.json", __dir__),
  inventory: nil,
  json: false,
  quiet: false,
  validate: false,
  timeout: 12
}

OptionParser.new do |parser|
  parser.banner = "Usage: ruby check-domain-health.rb [options]"
  parser.on("--config PATH", "Target manifest (default: targets.json)") { |value| options[:config] = value }
  parser.on("--inventory PATH", "Sanitized Cloudflare inventory JSON") { |value| options[:inventory] = value }
  parser.on("--json", "Print machine-readable JSON") { options[:json] = true }
  parser.on("--quiet", "Print only warnings, failures, and summary") { options[:quiet] = true }
  parser.on("--validate-config", "Validate the manifest without network checks") { options[:validate] = true }
  parser.on("--timeout SECONDS", Integer, "Per-operation timeout") { |value| options[:timeout] = value }
end.parse!

config = JSON.parse(File.read(options[:config]))
inventory = options[:inventory] ? JSON.parse(File.read(options[:inventory])) : nil

if options[:validate]
  DomainHealth.new(config, inventory: inventory, timeout_seconds: options[:timeout]).send(:validate_config)
  puts "Configuration valid: #{options[:config]}"
  exit 0
end

check = DomainHealth.new(config, inventory: inventory, timeout_seconds: options[:timeout]).run
summary = check.summary

if options[:json]
  puts JSON.pretty_generate(summary)
else
  check.results.each do |result|
    next if options[:quiet] && ["PASS", "INFO"].include?(result.level)
    puts "#{result.level.ljust(4)}  #{result.name}: #{result.message}"
  end
  counts = summary.fetch("counts")
  puts "SUMMARY #{summary['domain']}: #{counts['pass']} pass, #{counts['warn']} known warning(s), #{counts['fail']} failure(s)"
end

exit(check.failed? ? 1 : 0)
