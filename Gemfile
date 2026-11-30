# frozen_string_literal: true
ruby '~> 3.4.0'

source 'https://rubygems.org'

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
# Bundler-audit: Rails 8.1.4.1 closes the 2026-11 Action Pack, Action View,
# Active Storage, Active Support, and Action Mailbox advisories.
gem 'rails', '~> 8.1.1', '>= 8.1.4.1'
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem 'propshaft'
# Use sqlite3 as the database for Active Record
# Bundler-audit: sqlite3 query truncation — need >= 2.10.2
gem 'sqlite3', '>= 2.10.2'
# PostgreSQL adapter for client business databases (Text-to-SQL)
gem 'pg', '~> 1.5.0'
# Use the Puma web server [https://github.com/puma/puma]
# Bundler-audit: Puma 8.0.4 closes the 8.0 reactor, TLS, and parser advisories.
gem 'puma', '~> 8.0.4'
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem 'importmap-rails'
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem 'turbo-rails'
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem 'stimulus-rails'
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem 'jbuilder'

# Authentication
gem 'devise', '>= 5.0.4'

# Patched Trix (Rails actiontext; GHSA-53p3-c7vp-4mcc / prior GHSA-qmpg-8xg6-ph5q)
gem 'action_text-trix', '>= 2.1.18'

# Bundler-audit: addressable template ReDoS and path normalization — need >= 2.9.1
gem 'addressable', '>= 2.9.1'

# Bundler-audit: nokogiri UAF and HTML5 serialization — need >= 1.19.5
gem 'nokogiri', '>= 1.19.5'

# Bundler-audit: CVE-2026-54297 (faraday NestedParamsEncoder DoS) — need >= 2.14.3
gem 'faraday', '>= 2.14.3'

# Bundler-audit: CVE-2026-45363 (jwt < 3.2.0, via twilio-ruby)
gem 'jwt', '>= 3.2.0'

# Bundler-audit: CVE-2026-54904/54905/54906 (concurrent-ruby < 1.3.7)
gem 'concurrent-ruby', '>= 1.3.7'

# Bundler-audit: GHSA-pq4g-8rxf-4g29 (crass CSS sanitizer bypass) — need >= 1.0.8
gem 'crass', '>= 1.0.8'

# Bundler-audit: CVE-2026-71847 (ResumableParser UAF on truncated streams) — need >= 2.21.2
gem 'json', '>= 2.21.2', '< 3'

# Bundler-audit: CVE-2026-63435 (mail RFC 2047 address spoofing) — need >= 2.9.1
gem 'mail', '>= 2.9.1'

# Bundler-audit: msgpack decoder allocation — need >= 1.8.7
gem 'msgpack', '>= 1.8.7'

# Bundler-audit: GHSA-pf93-24xc-xgxc (websocket-driver message corruption) — need >= 0.9.0
gem 'websocket-driver', '>= 0.9.0'
# Bundler-audit: loofah HTML/CSS sanitizer bypasses — need >= 2.25.3
gem 'loofah', '>= 2.25.3'
# Bundler-audit: rack host, multipart, and static path advisories — need >= 3.2.8
gem 'rack', '>= 3.2.8'
# Bundler-audit: rails-html-sanitizer ReDoS and shared scrubber state — need >= 1.7.2
gem 'rails-html-sanitizer', '>= 1.7.2'
# Bundler-audit: net-ssh host verification and pre-auth DoS — need >= 7.3.10
gem 'net-ssh', '~> 7.3.10'

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem 'tzinfo-data', platforms: %i[windows jruby]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem 'solid_cable'
gem 'solid_cache'
gem 'solid_queue'
gem 'mission_control-jobs'

# Reduces boot times through caching; required in config/boot.rb
gem 'bootsnap', require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem 'thruster', require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem 'image_processing', '~> 1.2'
gem 'ruby-vips'

# PDF processing
gem 'pdf-reader'
gem 'hexapdf'

# OpenAI integration
gem 'ruby-openai'

# AWS Bedrock integration
gem 'aws-sdk-bedrock'
gem 'aws-sdk-bedrockagent'
gem 'aws-sdk-bedrockagentruntime'
gem 'aws-sdk-bedrockruntime'

# AWS services for metrics
gem 'aws-sdk-cloudwatch'
gem 'aws-sdk-rds'
gem 'aws-sdk-s3', '>= 1.208.0'

# Speech-to-text baseline for the certifier module (SpeechToText::AmazonTranscribeAdapter)
gem 'aws-sdk-transcribeservice'

gem 'twilio-ruby'

gem "appsignal"
gem 'httparty'

# Anthropic Claude API (Batch API for bulk ingestion)
gem 'anthropic'

# ZIP file extraction for bulk uploads
# Bundler-audit: CVE-2026-85396 (path traversal in pre-3.4.0) — need >= 3.4.0
gem 'rubyzip', '>= 3.4.0'



group :development, :test do
  # Environment variables management
  gem 'dotenv-rails'


  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem 'debug', platforms: %i[mri windows], require: 'debug/prelude'

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem 'bundler-audit', require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem 'brakeman', '~> 8.1.0', require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem 'rubocop-rails-omakase', require: false

  gem 'rubocop-capybara', require: false

  # OpenStruct for Ruby 4.0 compatibility
  gem 'ostruct'
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem 'web-console'
  gem "kamal", "~> 2.0", require: false
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem 'capybara'
  gem 'selenium-webdriver'
end

gem "tailwindcss-rails", "~> 4.4"
