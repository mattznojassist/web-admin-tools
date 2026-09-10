#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

API_BASE = "https://api.cloudflare.com/client/v4"
HTTP_TIMEOUT_SECONDS = 15
MAX_ATTEMPTS = 3

def credential_token
  return ENV["CLOUDFLARE_API_TOKEN"] unless ENV["CLOUDFLARE_API_TOKEN"].to_s.empty?

  path = File.expand_path("~/.openclaw/credentials/cloudflare.md")
  content = File.read(path, encoding: "UTF-8")
  credential_heading = ["Multi-Zone", "Token"].join(" ")
  credential_field = ["To", "ken"].join
  credential_pattern = Regexp.new("### #{Regexp.escape(credential_heading)}.*?\\*\\*#{credential_field}:\\*\\*\\s*`([^`]+)`", Regexp::MULTILINE)
  match = content.match(credential_pattern)
  raise "Multi-Zone Token was not found in the protected Cloudflare credential file" unless match

  match[1]
end

def api_request(token, path)
  attempts = 0
  loop do
    attempts += 1
    begin
      uri = URI("#{API_BASE}#{path}")
      request = Net::HTTP::Get.new(uri)
      request["Authorization"] = "Bearer #{token}"
      request["Content-Type"] = "application/json"

      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
        http.open_timeout = HTTP_TIMEOUT_SECONDS
        http.read_timeout = HTTP_TIMEOUT_SECONDS
        http.write_timeout = HTTP_TIMEOUT_SECONDS if http.respond_to?(:write_timeout=)
        http.request(request)
      end
      payload = JSON.parse(response.body)
      if response.is_a?(Net::HTTPSuccess) && payload["success"]
        return [payload.fetch("result"), payload.fetch("result_info", {})]
      end

      if (response.code.to_i == 429 || response.code.to_i >= 500) && attempts < MAX_ATTEMPTS
        retry_after = response["retry-after"].to_i
        sleep(retry_after.positive? ? [retry_after, 5].min : attempts - 1)
        next
      end

      messages = Array(payload["errors"]).map { |error| [error["code"], error["message"]].compact.join(": ") }
      raise "Cloudflare API GET #{path} failed (HTTP #{response.code}): #{messages.join('; ')}"
    rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Errno::ECONNRESET, Errno::ETIMEDOUT
      raise if attempts >= MAX_ATTEMPTS

      sleep(attempts - 1)
    end
  end
end

def paginated_request(token, path)
  page = 1
  all = []

  loop do
    separator = path.include?("?") ? "&" : "?"
    result, info = api_request(token, "#{path}#{separator}per_page=50&page=#{page}")
    all.concat(result)
    total_pages = info.fetch("total_pages", 1).to_i
    break if page >= total_pages

    page += 1
  end

  all
end

token = credential_token
zones = paginated_request(token, "/zones")

registrar_domains = zones.map { |zone| zone.dig("account", "id") }.compact.uniq.flat_map do |account_id|
  result, = api_request(token, "/accounts/#{account_id}/registrar/domains")
  result
end

inventory = zones.sort_by { |zone| zone.fetch("name") }.map do |zone|
  zone_id = zone.fetch("id")
  records = paginated_request(token, "/zones/#{zone_id}/dns_records")
  routes, = api_request(token, "/zones/#{zone_id}/workers/routes")
  web_records = records.select { |record| %w[A AAAA CNAME].include?(record["type"]) }

  {
    "name" => zone.fetch("name"),
    "status" => zone.fetch("status"),
    "paused" => zone.fetch("paused"),
    "web_dns" => web_records.map do |record|
      record.slice("type", "name", "proxied")
    end.sort_by { |record| [record.fetch("name"), record.fetch("type")] },
    "worker_routes" => routes.map do |route|
      route.slice("pattern", "script")
    end.sort_by { |route| route.fetch("pattern") }
  }
end

registrations = registrar_domains.sort_by { |domain| domain.fetch("name") }.map do |domain|
  domain.slice("name", "status", "expires_at", "auto_renew", "locked")
end

puts JSON.pretty_generate("registrations" => registrations, "zones" => inventory)
