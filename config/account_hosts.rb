# frozen_string_literal: true

# Host → Account.slug map (single source of truth for tenant routing).
# Required early from production.rb for config.hosts; also loaded by the initializer.
#
# danebo.ai / www.danebo.ai temporarily serve the app (danebo-legacy) until the
# marketing landing is ready; then remove them from proxy.hosts + this map.
module AccountHosts
  PRODUCTION = {
    "danebo.ai"                 => "danebo-legacy",
    "www.danebo.ai"             => "danebo-legacy",
    "elevator.danebo.ai"        => "danebo-legacy",
    "ascensoresclimb.danebo.ai" => "elevadores-climb",
    "piloto.danebo.ai"          => "danebo-pilot-elevator"
  }.freeze

  # www.example.com / example.com: Rails default integration-test host.
  DEVELOPMENT = PRODUCTION.merge(
    "localhost"                    => "danebo-legacy",
    "elevator.localhost"           => "danebo-legacy",
    "ascensoresclimb.localhost"    => "elevadores-climb",
    "piloto.localhost"             => "danebo-pilot-elevator",
    "www.example.com"              => "danebo-legacy",
    "example.com"                  => "danebo-legacy"
  ).freeze

  # The name printed on a case report. One production host per account.
  # danebo-legacy keeps danebo.ai; www and elevator are aliases.
  def self.canonical_host(slug)
    PRODUCTION.each do |host, mapped|
      return host if mapped == slug && !host.start_with?("www.")
    end
    "danebo.ai"
  end
end
