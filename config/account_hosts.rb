# frozen_string_literal: true

# Host → Account.slug map (single source of truth for tenant routing).
# Required early from production.rb for config.hosts; also loaded by the initializer.
module AccountHosts
  PRODUCTION = {
    "elevator.danebo.ai"        => "danebo-legacy",
    "ascensoresclimb.danebo.ai" => "elevadores-climb",
    "piloto.danebo.ai"          => "danebo-pilot-elevator"
  }.freeze

  # www.example.com / example.com: Rails default integration-test host.
  DEVELOPMENT = PRODUCTION.merge(
    "localhost"                 => "danebo-legacy",
    "elevator.localhost"        => "danebo-legacy",
    "ascensoresclimb.localhost" => "elevadores-climb",
    "piloto.localhost"          => "danebo-pilot-elevator",
    "www.example.com"           => "danebo-legacy",
    "example.com"               => "danebo-legacy"
  ).freeze

  # The name printed on a case report. One production host per account.
  def self.canonical_host(slug)
    PRODUCTION.each do |host, mapped|
      return host if mapped == slug && !host.start_with?("www.")
    end
    "elevator.danebo.ai"
  end
end
