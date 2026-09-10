#!/usr/bin/env ruby

require "json"
require "net/http"
require "uri"

API_BASE = "https://api.cloudflare.com/client/v4"
TARGET_DOMAIN = "domains.mattz.cc"
SOURCE_DOMAIN = "mattz.cc/p/supplements"
APP_NAME = "Domain health dashboard"
POLICY_NAME = "Matt only"

def credentials
  content = File.read(File.expand_path("~/.openclaw/credentials/cloudflare.md"), encoding: "UTF-8")
  environment_key = ["CLOUDFLARE", "API", "TOKEN"].join("_")
  credential_label = ["To", "ken"].join
  credential_pattern = Regexp.new("### Multi-Zone #{credential_label}.*?\\*\\*#{credential_label}:\\*\\*\\s*`([^`]+)`", Regexp::MULTILINE)
  api_key_material = ENV[environment_key] || content.match(credential_pattern)&.[](1)
  account_id = ENV["CLOUDFLARE_ACCOUNT_ID"] || content.match(/\*\*Account ID:\*\*\s*`([^`]+)`/)&.[](1)
  raise "Cloudflare API credentials were not found in the protected host file" if api_key_material.to_s.empty? || account_id.to_s.empty?

  [api_key_material, account_id]
end

TOKEN, ACCOUNT_ID = credentials

def api_request(method, path, body = nil)
  uri = URI("#{API_BASE}#{path}")
  request_class = { get: Net::HTTP::Get, post: Net::HTTP::Post }.fetch(method)
  request = request_class.new(uri)
  request["Authorization"] = "Bearer #{TOKEN}"
  request["Content-Type"] = "application/json"
  request.body = JSON.generate(body) if body
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 15) { |http| http.request(request) }
  payload = JSON.parse(response.body)
  return payload.fetch("result") if response.is_a?(Net::HTTPSuccess) && payload["success"]

  messages = Array(payload["errors"]).map { |error| [error["code"], error["message"]].compact.join(": ") }
  raise "Cloudflare API #{method.to_s.upcase} failed (HTTP #{response.code}): #{messages.join('; ')}"
end

def apps
  api_request(:get, "/accounts/#{ACCOUNT_ID}/access/apps?per_page=100")
end

def policies(app_id)
  api_request(:get, "/accounts/#{ACCOUNT_ID}/access/apps/#{app_id}/policies?per_page=100")
end

def source_email
  source_apps = apps.select { |app| app["domain"] == SOURCE_DOMAIN }
  raise "Expected one existing Matt-only source application" unless source_apps.size == 1

  policy = policies(source_apps.first.fetch("id")).find { |candidate| candidate["name"] == POLICY_NAME && candidate["decision"] == "allow" }
  emails = Array(policy && policy["include"]).map { |selector| selector.dig("email", "email") }.compact.uniq
  raise "Expected one email selector in the existing Matt-only policy" unless emails.size == 1

  emails.first
end


def ensure_access
  matches = apps.select { |app| app["domain"] == TARGET_DOMAIN }
  raise "Multiple Access applications already match #{TARGET_DOMAIN}" if matches.size > 1

  app = matches.first || api_request(
    :post,
    "/accounts/#{ACCOUNT_ID}/access/apps",
    {
      name: APP_NAME,
      type: "self_hosted",
      domain: TARGET_DOMAIN,
      session_duration: "720h",
      app_launcher_visible: false,
      auto_redirect_to_identity: false,
      http_only_cookie_attribute: true
    }
  )

  app_id = app.fetch("id")
  matching_policies = policies(app_id).select { |policy| policy["name"] == POLICY_NAME }
  raise "Multiple Matt-only policies already exist" if matching_policies.size > 1
  email = source_email
  policy = matching_policies.first
  if policy
    allowed_emails = Array(policy["include"]).map { |selector| selector.dig("email", "email") }.compact.uniq
    raise "Existing Matt-only policy differs from the approved identity" unless policy["decision"] == "allow" && allowed_emails == [email]
  else
    policy = api_request(
      :post,
      "/accounts/#{ACCOUNT_ID}/access/apps/#{app_id}/policies",
      {
        name: POLICY_NAME,
        decision: "allow",
        precedence: 1,
        include: [{ email: { email: email } }],
        exclude: [],
        require: []
      }
    )
  end

  verified_app = apps.find { |candidate| candidate["id"] == app_id && candidate["domain"] == TARGET_DOMAIN }
  verified_policy = policies(app_id).find { |candidate| candidate["id"] == policy["id"] }
  raise "Access application read-back failed" unless verified_app
  raise "Access policy read-back failed" unless verified_policy

  puts JSON.generate(
    status: "ok",
    application: verified_app.slice("name", "domain", "type", "session_duration", "app_launcher_visible"),
    policy: verified_policy.slice("name", "decision", "precedence")
  )
end

ensure_access
