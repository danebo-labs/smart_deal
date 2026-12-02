# frozen_string_literal: true

require "test_helper"
require "csv"
require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "rubygems/package"
require "tmpdir"

class PilotMetricsCommandTest < ActiveSupport::TestCase
  setup do
    @tmpdir = Dir.mktmpdir("pilot-metrics-command")
    @fake_bin = File.join(@tmpdir, "bin")
    @output_root = File.join(@tmpdir, "exports")
    @ssh_log = File.join(@tmpdir, "ssh.jsonl")
    @source_capture = File.join(@tmpdir, "source-events.capture")
    FileUtils.mkdir_p(@fake_bin)
    write_deploy_config
    write_fake_ssh
    write_fake_rails
    @env = {
      "PATH" => "#{@fake_bin}:#{ENV.fetch('PATH')}",
      "PILOT_METRICS_DEPLOY_CONFIG" => File.join(@tmpdir, "deploy.yml"),
      "PILOT_METRICS_OUTPUT_ROOT" => @output_root,
      # Cap lock wait so a missing parent dir or a stuck lock cannot stall CI
      # for the production default of 300s per test.
      "PILOT_METRICS_LOCK_WAIT_SECONDS" => "2",
      "PILOT_METRICS_RAILS_BIN" => File.join(@fake_bin, "rails"),
      "PILOT_METRICS_RUBY" => RbConfig.ruby,
      "FAKE_SSH_LOG" => @ssh_log,
      "FAKE_SOURCE_CAPTURE" => @source_capture,
      "FAKE_VALIDATION_TAR" => "",
      # The fake ssh and rails are plain Ruby. bin/rails sets BUNDLER_SETUP,
      # and this script then points BUNDLE_PATH at vendor/bundle. Native gems
      # built for another Ruby abort the package step before the fake rails runs.
      "BUNDLER_SETUP" => nil,
      "RUBYOPT" => nil,
      "BUNDLE_GEMFILE" => nil,
      "BUNDLE_PATH" => nil
    }
  end

  teardown do
    FileUtils.remove_entry(@tmpdir) if File.exist?(@tmpdir)
  end

  test "the capture index runs without Rails and does not call a capture unreadable" do
    capture_root = File.join(@tmpdir, "captures")
    request = File.join(capture_root, "probe")
    FileUtils.mkdir_p(request)
    File.write(File.join(request, "capture.json"), JSON.generate(
      "events" => [
        { "kind" => "published_answer", "correlation_id" => "probe:capture", "answer" => "sonda" },
        { "kind" => "capture_probe", "correlation_id" => "probe:capture", "result" => "write_probe" }
      ]
    ))
    destination = File.join(@tmpdir, "validation_capture_index.json")

    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby,
      Rails.root.join("script/pilot_metrics_validation_index.rb").to_s,
      capture_root,
      destination
    )

    assert status.success?, stderr
    document = JSON.parse(File.read(destination))
    assert_equal "partial", document["status"]
    assert_equal "probe:capture", document.dig("turns", 0, "correlation_id")
    assert_equal [ "capture_probe" ], document.dig("turns", 0, "markers")
    assert_equal "present", document.dig("turns", 0, "components", "published_text")
    assert_not_equal "unreadable", document.dig("turns", 0, "status")
  end

  test "uses direct non-PTY SSH and writes the complete artifact package" do
    stdout, stderr, status = run_command("--format", "both")

    assert status.success?, stderr
    assert_match(/Cohort: account_id=7 slug=pilot-account user_ids=11,12 count=2/, stderr)
    assert_match(/Rendered pilot metrics 2026-07-22/, stdout)
    assert_match(/"date":"2026-07-22"/, stdout)

    expected_files.each { |name| assert_path_exists File.join(output_dir, name) }
    manifest = JSON.parse(File.read(File.join(output_dir, "manifest.json")))
    assert_equal({ "from" => "2026-07-22", "to" => "2026-07-22" }, manifest.fetch("range"))
    assert_equal 7, manifest.dig("cohort", "account_id")
    assert_equal [ "web", "worker" ], manifest.fetch("roles_downloaded")
    assert_equal "registry.example/smart-deal:abc123", manifest.fetch("image_version")
    assert_equal "not_requested", manifest.dig("strict_validation", "status")
    assert_equal "absent", manifest.dig("validation_captures", "status")
    assert_equal "absent", manifest.dig("validation_captures", "archive")
    assert_equal "validation_capture_index.json", manifest.dig("validation_captures", "path")
    index = JSON.parse(File.read(File.join(output_dir, "validation_capture_index.json")))
    assert_equal "absent", index["status"]
    assert_equal "absent", index["archive"]
    assert_equal [], index["turns"]
    assert_not File.exist?(File.join(output_dir, "validation_captures"))
    assert_equal 1, JSON.parse(File.read(File.join(output_dir, "valor.json"))).dig("adoption", "active_users")
    assert_includes File.read(File.join(output_dir, "dossier.html")), "Dossier"
    assert_equal 1, CSV.read(File.join(output_dir, "interactions.csv"), headers: true).size

    source = File.read(File.join(output_dir, "source_events.jsonl"))
    assert_includes source, '"role":"web"'
    assert_includes source, '"role":"worker"'
    assert_includes source, "[PILOT_AUDIT]"
    assert_includes source, "[TURN_EVIDENCE]"
    assert_includes source, "R1A_PROBE"
    assert_equal source, File.read(@source_capture)
    assert_match(/full RAG trace/, stderr)
    assert_equal 0o700, File.stat(output_dir).mode & 0o777

    ssh_calls = File.readlines(@ssh_log, chomp: true).map { |line| JSON.parse(line) }
    assert ssh_calls.none? { |args| args.include?("-t") || args.include?("-it") }
    assert ssh_calls.any? { |args| args.last.include?("label=service=test-service") && args.last.include?("label=role=web") }
    assert ssh_calls.any? { |args| args.last.include?("docker exec -i") && args.last.include?("pilot_metrics_export.rb") && args.last.include?("--with-questions") }
    verify_hashes
  end

  test "human format still preserves report JSON in the artifact package" do
    stdout, stderr, status = run_command("--format", "human")

    assert status.success?, stderr
    assert_equal "Rendered pilot metrics 2026-07-22\n", stdout
    assert_path_exists File.join(output_dir, "report.json")
    assert_equal "2026-07-22", JSON.parse(File.read(File.join(output_dir, "report.json"))).fetch("date")
  end

  test "with questions restricts artifact permissions and prints a warning" do
    _stdout, stderr, status = run_command("--with-questions", "--format", "raw")

    assert status.success?, stderr
    assert_match(/full RAG trace/, stderr)
    expected_files.each do |name|
      assert_equal 0o600, File.stat(File.join(output_dir, name)).mode & 0o777
    end
    assert_includes File.read(File.join(output_dir, "source_events.jsonl")),
      '[PILOT_AUDIT] {"role":"web"'
    assert_equal 0o700, File.stat(output_dir).mode & 0o777
  end

  test "merges a local manual outcomes CSV into report JSON by correlation id" do
    outcomes_path = File.join(@tmpdir, "manual-outcomes.csv")
    File.write(outcomes_path, <<~CSV)
      correlation_id,correct_answer,resolved,helpfulness
      query:web,yes,no,helpful
    CSV

    _stdout, stderr, status = run_command("--manual-outcomes", outcomes_path, "--format", "raw")

    assert status.success?, stderr
    interaction = JSON.parse(File.read(File.join(output_dir, "report.json")))
      .dig("interactions", "by_correlation").sole
    assert_equal "yes", interaction.fetch("correct_answer")
    assert_equal "no", interaction.fetch("resolved")
    assert_equal "helpful", interaction.fetch("technician_helpfulness")
  end

  test "reads exited containers so a deploy does not truncate the window" do
    _stdout, stderr, status = run_command("--format", "raw")

    assert status.success?, stderr
    source = File.read(File.join(output_dir, "source_events.jsonl"))
    assert_includes source, "query:web-exited"
    assert_includes source, '"correlation_id":"query:web"'

    # Oldest container first, so the concatenated stream stays chronological.
    assert_operator source.index("query:web-exited"), :<, source.index('"correlation_id":"query:web"')

    manifest = JSON.parse(File.read(File.join(output_dir, "manifest.json")))
    assert_equal [ "web:bbb222", "web:abc123", "worker:def456" ], manifest.fetch("containers_read")
    assert_empty manifest.fetch("containers_unreadable")
    assert_equal [ "web", "worker" ], manifest.fetch("roles_downloaded")

    # `docker exec` targets must stay on the running container.
    ssh_calls = File.readlines(@ssh_log, chomp: true).map { |line| JSON.parse(line) }
    exec_calls = ssh_calls.select { |args| args.last.include?("docker exec") }
    assert exec_calls.any?
    assert exec_calls.all? { |args| args.last.include?("'abc123'") }
    assert ssh_calls.any? { |args| args.last.match?(/docker ps --all .*label=role=web/) }
  end

  test "caps how far back the container history is walked" do
    _stdout, stderr, status = run_command(
      "--format", "raw",
      env: { "FAKE_WEB_ALL" => "abc123\nbbb222\nccc333", "PILOT_METRICS_CONTAINER_HISTORY" => "2" }
    )

    assert status.success?, stderr
    containers = JSON.parse(File.read(File.join(output_dir, "manifest.json"))).fetch("containers_read")
    assert_equal [ "web:bbb222", "web:abc123", "worker:def456" ], containers
    assert_not_includes containers, "web:ccc333"
  end

  test "strict fails when a resolved container's logs cannot be read" do
    _stdout, stderr, status = run_command("--strict", env: { "FAKE_UNREADABLE_CONTAINER" => "bbb222" })

    assert_not status.success?
    assert_match(/strict: unreadable logs for container\(s\): web:bbb222/, stderr)
  end

  test "an unreadable container is recorded rather than silently dropped" do
    _stdout, stderr, status = run_command("--format", "raw", env: { "FAKE_UNREADABLE_CONTAINER" => "bbb222" })

    assert status.success?, stderr
    assert_match(/could not fetch web logs from bbb222/, stderr)
    manifest = JSON.parse(File.read(File.join(output_dir, "manifest.json")))
    assert_equal [ "web:bbb222" ], manifest.fetch("containers_unreadable")
    assert_equal [ "web:abc123", "worker:def456" ], manifest.fetch("containers_read")
    assert_equal [ "web", "worker" ], manifest.fetch("roles_downloaded")
  end

  test "strict fails when a declared role has no log events" do
    _stdout, stderr, status = run_command("--strict", env: { "FAKE_EMPTY_ROLE" => "worker" })

    assert_not status.success?
    assert_match(/strict: empty or unavailable logs for role\(s\): worker/, stderr)
  end

  test "strict fails when the report declares partial telemetry" do
    _stdout, stderr, status = run_command("--strict", env: { "FAKE_USAGE_STATUS" => "partial" })

    assert_not status.success?
    assert_match(/strict report validation failed/, stderr)
    assert_match(/Artifacts: /, stderr)
    expected_files.each { |name| assert_path_exists File.join(output_dir, name) }
    manifest = JSON.parse(File.read(File.join(output_dir, "manifest.json")))
    assert_equal "failed", manifest.dig("strict_validation", "status")
    assert_includes manifest.dig("strict_validation", "failures"), "telemetry status is partial"
    verify_hashes
  end

  test "strict fails stale pending reconciliation but permits the current UTC day" do
    _stdout, stale_stderr, stale_status = run_command(
      "--strict",
      env: {
        "FAKE_COST_STATUS" => "pending_reconciliation",
        "FAKE_MISSING_DATES" => "2026-07-20",
        "PILOT_METRICS_NOW" => "2026-07-22T05:00:00Z"
      }
    )
    assert_not stale_status.success?
    assert_match(/strict report validation failed/, stale_stderr)

    _stdout, current_stderr, current_status = run_command(
      "--strict",
      env: {
        "FAKE_COST_STATUS" => "pending_reconciliation",
        "FAKE_MISSING_DATES" => "2026-07-22",
        "PILOT_METRICS_NOW" => "2026-07-22T12:00:00Z"
      }
    )
    assert current_status.success?, current_stderr
  end

  test "strict rejects an empty cohort" do
    _stdout, stderr, status = run_command("--strict", env: { "FAKE_COHORT_EMPTY" => "true" })

    assert_not status.success?
    assert_match(/strict: cohort is empty/, stderr)
  end

  test "creates a missing output root instead of waiting on a false lock" do
    assert_not File.exist?(@output_root)

    _stdout, stderr, status = run_command("--format", "raw")

    assert status.success?, stderr
    assert_path_exists File.join(output_dir, "report.json")
    assert_not File.exist?("#{output_dir}.lock")
  end

  test "refuses to start when another export holds the lock" do
    FileUtils.mkdir_p("#{output_dir}.lock")

    _stdout, stderr, status = run_command(
      "--format", "raw",
      env: { "PILOT_METRICS_LOCK_WAIT_SECONDS" => "0" }
    )

    assert_not status.success?
    assert_match(/another export for 2026-07-22_2026-07-22_pilot-account is still running/, stderr)
    assert_not File.exist?(File.join(output_dir, "report.json"))
  end

  test "rejects an inverted range before opening SSH" do
    _stdout, stderr, status = run_command("--from", "2026-07-23", "--to", "2026-07-22", include_defaults: false)

    assert_not status.success?
    assert_match(/--from must be on or before --to/, stderr)
    assert_not File.exist?(@ssh_log)
  end

  test "keeps validation captures in the package after the temporary archive is removed" do
    body = "observacion local de prueba"
    tar = File.join(@tmpdir, "captures.tar")
    write_capture_tar(tar, body)
    scratch = File.join(@tmpdir, "scratch")
    FileUtils.mkdir_p(scratch)

    _stdout, stderr, status = run_command(
      "--format", "raw",
      env: { "FAKE_VALIDATION_TAR" => tar, "TMPDIR" => scratch }
    )

    assert status.success?, stderr
    assert_not_includes stderr, body
    assert_empty Dir.children(scratch)

    capture = File.join(output_dir, "validation_captures", "turn", "capture.json")
    body_path = File.join(output_dir, "validation_captures", "turn", "bodies", "b0001.txt")
    assert_equal body, File.read(body_path)
    assert_equal 0o600, File.stat(capture).mode & 0o777
    assert_equal 0o600, File.stat(body_path).mode & 0o777
    assert_equal 0o700, File.stat(File.dirname(capture)).mode & 0o777
    assert_equal 0o700, File.stat(File.dirname(body_path)).mode & 0o777

    index = JSON.parse(File.read(File.join(output_dir, "validation_capture_index.json")))
    turn = index["turns"].sole
    assert_equal "present", index["archive"]
    assert_equal "turn/capture.json", turn["path"]
    assert_equal [], turn["unresolved_bodies"]
    assert_not_includes JSON.generate(index), body
    assert File.exist?(File.join(output_dir, "validation_captures", "turn", "capture.json"))
    verify_hashes
    listed = File.readlines(File.join(output_dir, "SHA256SUMS"), chomp: true).map { |line| line.split(/\s+/, 2).last }
    assert_includes listed, "validation_captures/turn/capture.json"
    assert_includes listed, "validation_captures/turn/bodies/b0001.txt"
  end

  test "declares a missing body and does not create the file" do
    capture_root = File.join(@tmpdir, "missing-body")
    request = File.join(capture_root, "turn")
    FileUtils.mkdir_p(request)
    body = "cuerpo que no debe fabricarse"
    File.write(File.join(request, "capture.json"), JSON.generate(capture_document(body)))

    document = Rag::ValidationCaptureIndex.build(capture_root)
    turn = document["turns"].sole

    assert_equal "partial", document["status"]
    assert_equal "partial", turn["status"]
    assert_equal [ { "path" => "bodies/b0001.txt", "status" => "absent" } ], turn["unresolved_bodies"]
    assert_not File.exist?(File.join(request, "bodies", "b0001.txt"))
    assert_not_includes JSON.generate(document), body
  end

  test "declares a body whose bytes do not match the recorded sha256" do
    capture_root = File.join(@tmpdir, "mismatched-body")
    request = File.join(capture_root, "turn", "bodies")
    FileUtils.mkdir_p(request)
    stored = "bytes reales del paquete"
    File.write(File.join(request, "b0001.txt"), stored)
    File.write(File.join(capture_root, "turn", "capture.json"), JSON.generate(capture_document("otros bytes")))

    document = Rag::ValidationCaptureIndex.build(capture_root)

    assert_equal [ { "path" => "bodies/b0001.txt", "status" => "hash_mismatch" } ], document.dig("turns", 0, "unresolved_bodies")
    assert_equal "partial", document.dig("turns", 0, "status")
    assert_equal stored, File.read(File.join(request, "b0001.txt"))
    assert_not_includes JSON.generate(document), stored
  end

  test "an unreadable validation archive is declared and leaves no capture tree" do
    tar = File.join(@tmpdir, "broken.tar")
    File.binwrite(tar, "not a tar")

    _stdout, stderr, status = run_command("--format", "raw", env: { "FAKE_VALIDATION_TAR" => tar })

    assert status.success?, stderr
    assert_match(/did not unpack/, stderr)
    index = JSON.parse(File.read(File.join(output_dir, "validation_capture_index.json")))
    manifest = JSON.parse(File.read(File.join(output_dir, "manifest.json")))
    assert_equal "unreadable", index["status"]
    assert_equal "unpack_failed", index["archive"]
    assert_equal 0, index["capture_files"]
    assert_equal [], index["turns"]
    assert_equal "unreadable", manifest.dig("validation_captures", "status")
    assert_equal "unpack_failed", manifest.dig("validation_captures", "archive")
    assert_not File.exist?(File.join(output_dir, "validation_captures"))
    verify_hashes
  end

  test "a validation archive with a parent path is not unpacked" do
    tar = File.join(@tmpdir, "escape.tar")
    body = "fuera-del-paquete"
    File.open(tar, "wb") do |file|
      Gem::Package::TarWriter.new(file) do |writer|
        writer.add_file_simple("../outside.txt", 0o600, body.bytesize) { |io| io.write(body) }
      end
    end

    _stdout, stderr, status = run_command("--format", "raw", env: { "FAKE_VALIDATION_TAR" => tar })

    assert status.success?, stderr
    assert_not_includes stderr, body
    index = JSON.parse(File.read(File.join(output_dir, "validation_capture_index.json")))
    assert_equal "unpack_failed", index["archive"]
    assert_not File.exist?(File.join(output_dir, "validation_captures"))
    assert_not File.exist?(File.join(output_dir, "outside.txt"))
    assert_not File.exist?(File.join(@output_root, "outside.txt"))
  end

  private

  def output_dir
    File.join(@output_root, "2026-07-22_2026-07-22_pilot-account")
  end

  def expected_files
    %w[
      report.json report.txt valor.json dossier.html interactions.csv
      source_events.jsonl validation_capture_index.json manifest.json SHA256SUMS
    ]
  end

  def run_command(*args, env: {}, include_defaults: true)
    defaults = %w[--from 2026-07-22 --to 2026-07-22 --account pilot-account]
    command_args = include_defaults ? defaults + args : args + %w[--account pilot-account]
    Open3.capture3(
      @env.merge(env),
      Rails.root.join("bin/pilot_metrics").to_s,
      *command_args,
      chdir: Rails.root.to_s
    )
  end

  def verify_hashes
    File.readlines(File.join(output_dir, "SHA256SUMS"), chomp: true).each do |line|
      expected, filename = line.split(/\s+/, 2)
      actual = Digest::SHA256.file(File.join(output_dir, filename)).hexdigest
      assert_equal expected, actual
    end
  end

  def write_deploy_config
    File.write(File.join(@tmpdir, "deploy.yml"), <<~YAML)
      service: test-service
      servers:
        web:
          hosts:
            - 127.0.0.1
      ssh:
        user: tester
        keys:
          - /tmp/fake-key
    YAML
  end

  def write_fake_ssh
    path = File.join(@fake_bin, "ssh")
    File.write(path, <<~RUBY)
      #!#{RbConfig.ruby}
      require "json"

      File.open(ENV.fetch("FAKE_SSH_LOG"), "a") { |file| file.puts(JSON.generate(ARGV)) }
      command = ARGV.last
      case command
      when /docker ps.*label=role=web/
        # `docker ps --all` lists newest first: the current container, then the
        # one the previous deploy left `exited` still holding earlier days.
        puts(command.include?("--all") ? ENV.fetch("FAKE_WEB_ALL", "abc123\\nbbb222") : "abc123")
      when /docker ps.*label=role=worker/
        puts(command.include?("--all") ? ENV.fetch("FAKE_WORKER_ALL", "def456") : "def456")
      when /Account\.find_by!/
        empty = ENV["FAKE_COHORT_EMPTY"] == "true"
        puts JSON.generate(
          account_id: 7,
          account_slug: "pilot-account",
          user_ids: empty ? [] : [ 11, 12 ],
          user_count: empty ? 0 : 2
        )
      when /docker logs/
        container = command[/'([0-9a-f]+)'\\s*\\z/, 1].to_s
        exit 1 if ENV["FAKE_UNREADABLE_CONTAINER"] == container
        case container
        when "abc123"
          unless ENV["FAKE_EMPTY_ROLE"] == "web"
            puts %(2026-07-22T00:00:00-04:00 [PILOT_USAGE] {"event":"interaction_completed","ts":"2026-07-22T00:00:00-04:00","correlation_id":"query:web"})
            puts %(2026-07-22T12:00:00-04:00 [PILOT_AUDIT] {"ts":"2026-07-22T12:00:00-04:00","user_id":11,"correlation_id":"query:web","type":"interaction","question":"question","answer":"answer"})
            puts %(2026-07-22T12:00:01-04:00 [TURN_EVIDENCE] {"correlation_id":"query:web","original_query":"pregunta","sources":[{"title":"Monarch","page":18}]})
            puts %(2026-07-22T12:00:02-04:00 R1A_PROBE {"correlation_id":"query:web","stage":"bedrock_request_filter"})
          end
        when "bbb222"
          unless ENV["FAKE_EMPTY_ROLE"] == "web"
            puts %(2026-07-22T00:00:00-04:00 [PILOT_USAGE] {"event":"interaction_completed","ts":"2026-07-22T00:00:00-04:00","account_id":7,"correlation_id":"query:web-exited"})
          end
        when "def456"
          unless ENV["FAKE_EMPTY_ROLE"] == "worker"
            puts %(2026-07-22T23:59:59-04:00 [RAG_QUALITY] {"ts":"2026-07-22T23:59:59-04:00","account_id":7,"correlation_id":"query:worker","evidence_present":true})
          end
        end
      when /validation_captures/
        tar_path = ENV["FAKE_VALIDATION_TAR"].to_s
        if tar_path.empty?
          warn "validation captures absent"
          exit 1
        end
        IO.copy_stream(tar_path, $stdout)
      when /docker inspect/
        puts "registry.example/smart-deal:abc123"
      when /pilot_metrics_export\.rb/
        source = $stdin.read
        File.write(ENV.fetch("FAKE_SOURCE_CAPTURE"), source)
        report = {
          date: "2026-07-22",
          timezone: "America/Santiago",
          generated_at: "2026-07-23T00:00:00-04:00",
          technical_and_cost: {
            totals: {
              rag_llm_calls: 1,
              visual_llm_calls: 0,
              photo_cache_hits: 0,
              visual_llm_calls_avoided: 0,
              photo_cache_hit_rate: 0.0,
              input_tokens: 10,
              output_tokens: 2,
              attributed_cost_usd: 0.001,
              provider_usage_usd: 0.0,
              estimated_usd: 0.001,
              estimated_cost_avoided: 0.0
            },
            cost_authority: {
              status: ENV.fetch("FAKE_COST_STATUS", "reconciled"),
              missing_utc_dates: ENV.fetch("FAKE_MISSING_DATES", "").split(",").reject(&:empty?),
              reconciled_bedrock_usd: 0.001,
              scope: "platform_wide_all_accounts",
              utc_day_overlap: "partial"
            },
            evidence_route_summary: { status: "logs_not_available" },
            per_user: [],
            per_account: []
          },
          interactions: {
            status: "available",
            by_correlation: [
              {
                correlation_id: "query:web",
                account_id: 7,
                correct_answer: nil,
                resolved: nil,
                technician_helpfulness: nil
              }
            ]
          },
          adoption_signals: {
            active_users: 1,
            active_accounts: 1,
            sessions: 1,
            user_messages: 1,
            assistant_messages: 1,
            rag_llm_calls: 1,
            photo_requests: 0
          },
          repeat_usage: { status: "logs_not_available" },
          evidence_quality: { status: "logs_not_available", records: nil },
          knowledge_gap_signals: {
            data_not_available_count: 0,
            require_field_verification_count: 0,
            reformulation_count: 0
          },
          commercial_outcomes: { status: "REQUIRES_MANUAL_SURVEY" },
          data_quality: {
            usage_log: ENV.fetch("FAKE_USAGE_STATUS", "loaded"),
            messages_without_timestamp_excluded: 0,
            unattributed_messages: 0,
            limits: []
          }
        }
        puts JSON.generate(report)
      else
        warn "unexpected fake ssh command: \#{command}"
        exit 1
      end
    RUBY
    File.chmod(0o755, path)
  end

  def capture_document(body)
    {
      "events" => [
        {
          "kind" => "published_answer",
          "correlation_id" => "turn:local",
          "account_id" => 7,
          "ts" => "2026-07-22T12:00:00-04:00",
          "answer" => {
            "evidence" => "external",
            "path" => "bodies/b0001.txt",
            "sha256" => Digest::SHA256.hexdigest(body),
            "absent" => false
          }
        }
      ]
    }
  end

  def write_capture_tar(path, body)
    json = JSON.generate(capture_document(body))
    File.open(path, "wb") do |file|
      Gem::Package::TarWriter.new(file) do |writer|
        writer.mkdir("turn", 0o700)
        writer.mkdir("turn/bodies", 0o700)
        writer.add_file_simple("turn/capture.json", 0o600, json.bytesize) { |io| io.write(json) }
        writer.add_file_simple("turn/bodies/b0001.txt", 0o600, body.bytesize) { |io| io.write(body) }
      end
    end
  end

  def write_fake_rails
    path = File.join(@fake_bin, "rails")
    File.write(path, <<~RUBY)
      #!#{RbConfig.ruby}
      require "csv"
      require "fileutils"
      require "json"

      script_index = ARGV.index { |argument| argument.end_with?("pilot_metrics_package.rb") }
      abort("unexpected fake rails arguments: \#{ARGV.inspect}") unless script_index

      report_path = ARGV.fetch(script_index + 1)
      output_dir = ARGV.fetch(script_index + 2)
      outcomes_path = ARGV[script_index + 3]
      report = JSON.parse(File.read(report_path))
      if outcomes_path
        outcomes = CSV.read(outcomes_path, headers: true).each_with_object({}) do |outcome, index|
          index[outcome["correlation_id"]] = outcome
        end
        Array(report.dig("interactions", "by_correlation")).each do |interaction|
          outcome = outcomes[interaction["correlation_id"]]
          next unless outcome

          interaction["correct_answer"] = outcome["correct_answer"]
          interaction["resolved"] = outcome["resolved"]
          interaction["technician_helpfulness"] = outcome["helpfulness"]
        end
      end
      FileUtils.mkdir_p(output_dir)
      File.write(report_path, JSON.generate(report))
      File.write(File.join(output_dir, "report.txt"), "Rendered pilot metrics \#{report.fetch("date")}\n")
      File.write(File.join(output_dir, "valor.json"), JSON.generate(adoption: { active_users: 1 }))
      File.write(File.join(output_dir, "dossier.html"), "<!doctype html><title>Dossier</title>")
      CSV.open(File.join(output_dir, "interactions.csv"), "w") do |csv|
        csv << [ "correlation_id" ]
        Array(report.dig("interactions", "by_correlation")).each { |interaction| csv << [ interaction["correlation_id"] ] }
      end
    RUBY
    File.chmod(0o755, path)
  end
end
