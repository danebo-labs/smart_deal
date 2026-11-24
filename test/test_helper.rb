# frozen_string_literal: true

ENV['RAILS_ENV'] ||= 'test'

# Load vips (or mock) before environment—image_processing may require it during boot.
begin
  require 'vips'
rescue LoadError
  require_relative 'support/mock_vips'
end

require_relative '../config/environment'
require 'rails/test_help'
require_relative 'support/live_aws_block'

LiveAwsBlock.install!

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers.
    # - CI: single worker (avoids connection-pool exhaustion in the GH runner).
    # - Local: capped at 2 by default to limit Postgres test-DB proliferation
    #   (Rails creates 4 DBs × N workers: smart_deal_test{,_cache,_queue,_cable}-N).
    #   Override with TEST_WORKERS=N when you need a faster local run.
    if ENV['CI']
      parallelize(workers: 1)
    else
      parallelize(workers: ENV.fetch('TEST_WORKERS', 2).to_i)
    end

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Phase1QueueGuard is process-local. A turn that armed it must not leave
    # the flag set for the next test in the same worker.
    setup do
      Rag::Phase1QueueGuard.disarm! if defined?(Rag::Phase1QueueGuard)
      # Historical off values. Absence enables the companion at request time.
      # A test that wants that product default deletes the key inside the example.
      ENV["FIELD_COMPANION_EPISODE_ENABLED"] = "false"
      ENV["FIELD_COMPANION_TURN_ENABLED"] = "false"
      ENV["HAIKU_QUERY_ANALYSIS_MODE"] = "off"
      ENV["RAG_COMPANION_TURN"] = "0"
      ENV["RAG_COMPANION_GENERATION"] = "plan"
      ENV["DOCUMENT_IDENTITY_SCOPE_ENABLED"] = "false"
    end

    # FIELD_CHECK_OUTCOME for one block. nil removes it (the default, which is on). Pass "false" for the previous path.
    def with_check_outcome_flag(value)
      previous = ENV["FIELD_CHECK_OUTCOME"]
      value.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = value
      yield
    ensure
      previous.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = previous
    end

    def require_historical_capture(path)
      skip "Historical capture unavailable: #{path}" unless Rails.root.join(path).file?
    end

    # Completed non-photo ledger with a chunk prefix. Promotion to
    # danebo_general requires this evidence. A row without it stays private.
    # A test stub of perform_later lives on the singleton class. Removing it
    # reveals the ancestor method. Reinstalling a Method captured after
    # Phase1QueueGuard.install! calls the prepended method again.
    def restore_perform_later(job)
      singleton = job.singleton_class
      return unless singleton.instance_methods(false).include?(:perform_later)

      singleton.remove_method(:perform_later)
    end

    def index_manual_for_retrieval!(document)
      WebManualBatch.create!(
        account: document.account,
        kb_document: document,
        s3_key: document.s3_key,
        filename: File.basename(document.s3_key.to_s),
        sha256: SecureRandom.hex(32),
        ingestion_contract_version: "v1",
        status: "complete",
        chunks_s3_prefix: "bulk_chunks/#{document.id}"
      )
    end
  end
end

# WA channel is disabled for MVP. Flip to false to re-enable dormant WA test files.
WHATSAPP_CHANNEL_DISABLED = ENV.fetch("WHATSAPP_CHANNEL_DISABLED", "true").casecmp?("true")

module WhatsappDisabledSkip
  def setup
    super
    if WHATSAPP_CHANNEL_DISABLED &&
        (self.class.name.match?(/Whatsapp|Twilio/i) || name.to_s.match?(/whatsapp/i))
      skip "WhatsApp channel disabled for MVP (WHATSAPP_CHANNEL_DISABLED=true)"
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) do
  include WhatsappDisabledSkip
end

# Kill-switches such as ACTIVITY_DASHBOARD_ENABLED live in ENV. dotenv loads a
# local `.env` into the test process, and Minitest cases in the same worker
# share that process. Tests that care about a flag must pin it and restore.
module EnvIsolation
  def isolate_env(key, value)
    previous = ENV[key]
    assign_env(key, value)
    yield
  ensure
    assign_env(key, previous)
  end

  def assign_env(key, value)
    if value.nil?
      ENV.delete(key)
    else
      ENV[key] = value
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) do
  include EnvIsolation
end

# N0 multimodal contracts stay skipped until N0_CONTRACTS=1.
# The five FieldPhotoAnalysisJob contracts for N2–N4 now run in the
# normal suite: they pass against the local stubs. Do not use this gate
# to hide a contract that already passes.
module N0Contract
  def n0_contract!(phase)
    return if ENV["N0_CONTRACTS"] == "1"

    skip "N0 contract — expected to become green in #{phase}"
  end
end

ActiveSupport.on_load(:active_support_test_case) do
  include N0Contract
end
