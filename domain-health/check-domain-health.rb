#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "optparse"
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

  def check_target(target, known_issue:)
    name = target.fetch("name")
    https_uri = URI.parse(target.fetch("url"))

    check_http_upgrade(name, https_uri) if target.fetch("http_upgrade", true)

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

  def check_http_upgrade(name, https_uri)
    http_uri = URI.parse(https_uri.to_s.sub(/\Ahttps:/, "http:"))
    response, error = request(http_uri)
    if error
      add("FAIL", name, "HTTP upgrade check failed: #{error.class}: #{error.message}")
      return
    end

    unless [301, 308].include?(response.code.to_i)
      add("FAIL", name, "HTTP returned #{response.code}, not a permanent HTTPS redirect")
      return
    end

    location = response["location"]
    resolved = location && URI.join(http_uri.to_s, location).to_s
    if resolved == https_uri.to_s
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
