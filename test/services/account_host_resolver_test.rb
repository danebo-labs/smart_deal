# frozen_string_literal: true

require "test_helper"

class AccountHostResolverTest < ActiveSupport::TestCase
  test "canonical host is the account production name" do
    assert_equal "elevator.danebo.ai", AccountHosts.canonical_host("danebo-legacy")
    assert_equal "ascensoresclimb.danebo.ai", AccountHosts.canonical_host("elevadores-climb")
    assert_equal "piloto.danebo.ai", AccountHosts.canonical_host("danebo-pilot-elevator")
    assert_equal "elevator.danebo.ai", AccountHosts.canonical_host("missing")
  end

  # The apex and www belong to the marketing landing, not to the app.
  test "resolves production hosts to account slugs" do
    assert_equal accounts(:legacy), AccountHostResolver.account_for("elevator.danebo.ai")
    assert_nil AccountHostResolver.account_for("danebo.ai")
    assert_nil AccountHostResolver.account_for("www.danebo.ai")
    assert_equal accounts(:climb), AccountHostResolver.account_for("ascensoresclimb.danebo.ai")
    assert_equal accounts(:pilot), AccountHostResolver.account_for("piloto.danebo.ai")
  end

  # A host in the map that kamal-proxy does not terminate TLS for is unreachable;
  # a host in proxy.hosts with no mapping 404s on every request. Asserted against
  # the example because the real config/deploy.yml is gitignored.
  test "every production host is declared in the Kamal proxy host list" do
    proxy_hosts = YAML.load_file(Rails.root.join("config/deploy.yml.example")).dig("proxy", "hosts")

    assert_equal AccountHosts::PRODUCTION.keys.sort, proxy_hosts.sort
  end

  test "resolves localhost to danebo-legacy in non-production" do
    assert_equal accounts(:legacy), AccountHostResolver.account_for("localhost")
  end

  test "resolves loopback IPs as localhost in non-production" do
    assert_equal accounts(:legacy), AccountHostResolver.account_for("127.0.0.1")
    assert_equal accounts(:legacy), AccountHostResolver.account_for("::1")
    assert_equal accounts(:legacy), AccountHostResolver.account_for("[::1]")
  end

  test "loopback aliases stay unmapped in production" do
    original = AccountHostResolver.method(:host_map)
    AccountHostResolver.define_singleton_method(:host_map) { AccountHosts::PRODUCTION }
    begin
      assert_nil AccountHostResolver.account_for("127.0.0.1")
      assert_nil AccountHostResolver.account_for("::1")
      assert_nil AccountHostResolver.account_for("[::1]")
    ensure
      AccountHostResolver.define_singleton_method(:host_map, original)
    end
  end

  test "resolves Rails default test host to danebo-legacy" do
    assert_equal accounts(:legacy), AccountHostResolver.account_for("www.example.com")
  end

  test "returns nil for unknown host" do
    assert_nil AccountHostResolver.account_for("chat.danebo.ai")
    assert_nil AccountHostResolver.account_for("evil.example.com")
  end

  test "allowed_hosts matches active map keys" do
    assert_not_includes AccountHostResolver.allowed_hosts, "danebo.ai"
    assert_not_includes AccountHostResolver.allowed_hosts, "www.danebo.ai"
    assert_includes AccountHostResolver.allowed_hosts, "elevator.danebo.ai"
    assert_includes AccountHostResolver.allowed_hosts, "ascensoresclimb.danebo.ai"
    assert_includes AccountHostResolver.allowed_hosts, "localhost"
    assert_not_includes AccountHostResolver.allowed_hosts, "chat.danebo.ai"
  end

  test "unknown host falls back to DEV_TUNNEL_FALLBACK_ACCOUNT_SLUG in development" do
    with_rails_env("development") do
      with_env("DEV_TUNNEL_FALLBACK_ACCOUNT_SLUG" => accounts(:legacy).slug) do
        assert_equal accounts(:legacy), AccountHostResolver.account_for("random-tunnel-id.lhr.life")
      end
    end
  end

  test "unknown host stays nil in development when the fallback env var is unset" do
    with_rails_env("development") do
      with_env("DEV_TUNNEL_FALLBACK_ACCOUNT_SLUG" => nil) do
        assert_nil AccountHostResolver.account_for("random-tunnel-id.lhr.life")
      end
    end
  end

  test "the dev tunnel fallback never applies outside development, even if the env var is set" do
    with_env("DEV_TUNNEL_FALLBACK_ACCOUNT_SLUG" => accounts(:legacy).slug) do
      assert_nil AccountHostResolver.account_for("random-tunnel-id.lhr.life")
    end
  end

  test "host_map uses PRODUCTION keys only when stubbed as production map" do
    original = AccountHostResolver.method(:host_map)
    AccountHostResolver.define_singleton_method(:host_map) { AccountHosts::PRODUCTION }
    begin
      assert_equal "danebo-legacy", AccountHostResolver.host_map["elevator.danebo.ai"]
      assert_nil AccountHostResolver.host_map["localhost"]
    ensure
      AccountHostResolver.define_singleton_method(:host_map, original)
    end
  end

  private

  def with_rails_env(env_name)
    original = Rails.method(:env)
    Rails.define_singleton_method(:env) { ActiveSupport::StringInquirer.new(env_name) }
    yield
  ensure
    Rails.define_singleton_method(:env, original)
  end

  def with_env(vars)
    original = {}
    vars.each do |key, value|
      original[key] = ENV.fetch(key, nil)
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
    yield
  ensure
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
