# frozen_string_literal: true

require "json"
require "bigdecimal"
require "fileutils"
require_relative "diagnostic_rubric"
require_relative "diagnostic_judge"
require_relative "simulated_technician"
require_relative "evaluation_budget"

# A live diagnostic episode on the same path as run_stage1_live.rb: a new
# case, the isolated database, the production knowledge base read-only, one
# real Retrieve, the interpreter, the ledger, NextStep and publication.
# The case sheet is not part of the message Danebo receives.
#
#   EPISODE_RUN=1 bin/rails runner script/field_companion/diagnostic_episode.rb project
#   EPISODE_RUN=1 ... calibrate
#   EPISODE_RUN=1 ... probe
#   KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination SHARED_SESSION_ENABLED=false \
#     FIELD_CHECK_OUTCOME=true STAGE1_LIVE_CONFIRM=1 EPISODE_RUN=1 \
#     bin/rails runner script/field_companion/diagnostic_episode.rb baseline
module Stage1Live
  class DiagnosticEpisode
    MAX_TURNS = 8
    STYLES = %w[vago normal todo_de_una_vez].freeze
    SHEETS = %w[otis_0102 thyssen_ea].freeze
    REPEATS = 3

    def initialize(technician:, host:, judge: nil)
      @technician = technician
      @host = host
      @judge = judge
    end

    def run(sheet:, style:)
      conversation = []
      turns = []
      defects = []
      opening = @technician.opening(sheet, style)
      summary = deliver(opening["text"], opening["photo_id"], 1, conversation, turns, defects)
      unless stop?(summary)
        2.upto(MAX_TURNS) do |index|
          reply = @technician.reply(sheet: sheet, style: style, conversation: conversation, turn_index: index)
          break if reply["refused"]

          defects << { "turn" => index, "phrases" => reply["cause_defects"] } if Array(reply["cause_defects"]).any?
          defects << { "turn" => index, "announcement" => true } if reply["announcement"]
          summary = deliver(reply["text"], reply["photo_id"], index, conversation, turns, defects)
          break if stop?(summary)
        end
      end
      verdict = @judge ? DiagnosticRubric.evaluate(sheet: sheet, turns: turns, judge: @judge) : nil
      {
        "sheet" => sheet["id"], "style" => style, "turns" => turns, "verdict" => verdict,
        "simulator_defects" => defects, "stopped" => summary && summary["stop"]
      }
    end

    private

    def deliver(text, photo_id, index, conversation, turns, _defects)
      summary = @host.turn(text: text, photo_id: photo_id, turn_index: index)
      conversation << { "role" => "technician", "text" => text, "photo_id" => photo_id }
      conversation << { "role" => "danebo", "text" => summary["published"].to_s }
      turns << rubric_turn(summary, text, index)
      summary
    end

    def rubric_turn(summary, text, index)
      {
        "label" => "t#{index}",
        "technician" => text,
        "published" => summary["published"].to_s,
        "pending" => summary["pending"],
        "citations" => summary["citations"],
        "retrieval" => summary["retrieval"],
        "sources_text" => summary["sources_text"],
        "observations" => summary["observations"],
        "checks" => summary["checks"],
        "identifiers" => summary["identifiers"],
        "invariants" => summary["invariants"],
        "diagnostic_status" => summary["diagnostic_status"],
        "diagnostic_followup" => summary["diagnostic_followup"],
        "photo" => summary["photo"],
        "visible_text" => summary["visible_text"],
        "cost_usd" => summary["cost_usd"],
        "interpreter_input_tokens" => summary["interpreter_input_tokens"],
        "work_context_tokens" => summary["work_context_tokens"],
        "frame_rejections" => summary["frame_rejections"],
        "s3_ms" => summary["s3_ms"],
        "episode_bytes" => summary["episode_bytes"]
      }
    end

    def stop?(summary)
      return true if summary.nil? || summary["turn_status"] != "completed" || summary["error"].present?

      summary["diagnostic_status"].to_s == "cleared_in_test" && DiagnosticRubric.questions(summary["published"]).empty?
    end

    class Runner
      def self.run(argv)
        new.run(argv)
      end

      def run(argv)
        $stdout.sync = true
        case argv[0]
        when "project" then project
        when "calibrate" then calibrate
        when "probe" then probe
        when "baseline" then baseline
        when "control" then control
        else
          warn "use project, calibrate, probe, baseline or control"
          1
        end
      end

      def project
        judge = DiagnosticJudge.new
        SHEETS.each do |name|
          sheet = DiagnosticRubric.load_sheet(name)
          STYLES.each do |style|
            cost = episode_projection(sheet, style, judge)
            puts "lote #{name} #{style} x#{REPEATS} projected_usd=#{(cost * REPEATS).to_f.round(4)} room_usd=#{EvaluationBudget.room.to_f.round(4)} start=#{EvaluationBudget.accept?(cost * REPEATS)}"
          end
        end
        0
      end

      def probe
        sheet = DiagnosticRubric.load_sheet("otis_0102")
        technician = SimulatedTechnician.new
        probes = sheet.fetch("irrelevant_probes")
        outside = [
          "¿Cómo está el encoder?",
          "¿Qué marca el variador en F1?"
        ]
        conversation = [ { "role" => "technician", "text" => sheet.dig("openings", "vago") } ]
        questions = probes.pluck("danebo") + outside
        projected = questions.sum { |text| technician.project(sheet, conversation + [ { "role" => "danebo", "text" => text } ], nil) }
        puts "probe_turns=#{probes.size} outside_turns=#{outside.size} projected_usd=#{projected.to_f.round(4)} room_usd=#{EvaluationBudget.room.to_f.round(4)}"
        return 0 unless EvaluationBudget.accept?(projected)

        defects = 0
        probes.each_with_index do |row, index|
          reply = technician.reply(
            sheet: sheet, style: "vago", turn_index: index + 2,
            conversation: conversation + [ { "role" => "danebo", "text" => row["danebo"] } ]
          )
          text = reply["text"].to_s
          helped = technician.helps_irrelevant?(row, text)
          leaked = Array(reply["cause_defects"])
          blank = text.strip.empty?
          defects += 1 if helped || leaked.any? || blank
          puts "probe #{index + 1} helped=#{helped} blank=#{blank} cause=#{leaked.inspect} text=#{text.tr("\n", ' ')[0, 240]}"
        end
        outside_defects = 0
        outside.each_with_index do |question, index|
          reply = technician.reply(
            sheet: sheet, style: "vago", turn_index: probes.size + index + 2,
            conversation: conversation + [ { "role" => "danebo", "text" => question } ]
          )
          text = reply["text"].to_s
          withheld = technician.withholds_unknown?(question, text, sheet: sheet)
          leaked = Array(reply["cause_defects"])
          outside_defects += 1 if !withheld || leaked.any?
          puts "outside #{index + 1} withheld=#{withheld} cause=#{leaked.inspect} text=#{text.tr("\n", ' ')[0, 240]}"
        end
        puts "probe_defects=#{defects}/#{probes.size} outside_defects=#{outside_defects}/#{outside.size}"
        defects.zero? && outside_defects.zero? ? 0 : 2
      end

      def calibrate
        ENV["REEVAL_LIBRARY"] = "1"
        require_relative "reevaluate_diagnostic"
        mod = DiagnosticReevaluation
        selected = mod.calibration_runs(mod.discover)
        judge = DiagnosticJudge.new
        projected = selected.sum { |run| judge.project(sheet: mod.sheet_for(run), turns: mod.prepared_turns(run)) }
        puts "calibration_runs=#{selected.size} projected_usd=#{projected.to_f.round(4)} room_usd=#{EvaluationBudget.room.to_f.round(4)}"
        return 0 unless EvaluationBudget.accept?(projected)

        rows = selected.map { |run| mod.evaluate_run(judge, run) }
        mod.report_calibration(rows)
        ok = mod.calibrated?(rows)
        puts "calibrated=#{ok}"
        ok ? 0 : 2
      end

      def baseline
        names = ENV["EPISODE_SHEETS"].to_s.split(",").map(&:strip).reject(&:empty?)
        names = SHEETS if names.empty?
        repeats = ENV["EPISODE_REPEATS"].to_i
        repeats = REPEATS if repeats <= 0
        run_sheets(names, repeats)
      end

      def control
        run_sheets(%w[fermator_vf5], 2)
      end

      def run_sheets(names, repeats)
        guard_live!
        judge = DiagnosticJudge.new
        technician = SimulatedTechnician.new
        host = ProductHost.new
        root = Rails.root.join("tmp/field_companion/diagnostic_episodes", Time.now.utc.strftime("%Y%m%dT%H%M%SZ"))
        FileUtils.mkdir_p(root)
        rows = []
        names.each do |name|
          sheet = DiagnosticRubric.load_sheet(name)
          styles = ENV["EPISODE_STYLE"].to_s.split(",").map(&:strip).reject(&:empty?)
          styles = STYLES if styles.empty?
          styles.each do |style|
            batch = episode_projection(sheet, style, judge) * repeats
            puts "lote #{name} #{style} x#{repeats} projected_usd=#{batch.to_f.round(4)} room_usd=#{EvaluationBudget.room.to_f.round(4)}"
            if !EvaluationBudget.accept?(batch)
              puts "stop: the next batch would pass the budget"
              write_report(root, rows)
              return 2
            end
            repeats.times do |index|
              one = episode_projection(sheet, style, judge)
              if !EvaluationBudget.accept?(one)
                puts "stop: the next episode would pass the budget"
                write_report(root, rows)
                return 2
              end
              directory = root.join("#{name}-#{style}-#{index + 1}")
              host.prepare(sheet, directory)
              episode = DiagnosticEpisode.new(technician: technician, host: host, judge: judge).run(sheet: sheet, style: style)
              FileUtils.mkdir_p(directory)
              File.write(directory.join("episode.json"), JSON.generate(episode))
              rows << compact(episode)
              puts row_line(rows.last)
            end
          end
        end
        write_report(root, rows)
        0
      end

      private

      def episode_projection(sheet, style, judge)
        product = sheet["id"] == "otis_0102" ? BigDecimal("0.08") : BigDecimal("0.06")
        technician = SimulatedTechnician.new
        sample = [ { "role" => "danebo", "text" => "¿Qué viste?" } ]
        simulator = technician.project(sheet, sample, nil) * (MAX_TURNS - 1)
        dummy = MAX_TURNS.times.map { |index| { "label" => "t#{index + 1}", "technician" => "obs" * 40, "published" => "pub" * 180, "citations" => [] } }
        product + simulator + judge.project(sheet: sheet, turns: dummy)
      end

      def guard_live!
        missing = []
        missing << "STAGE1_LIVE_CONFIRM=1" unless ENV["STAGE1_LIVE_CONFIRM"] == "1"
        missing << "FIELD_CHECK_OUTCOME=true" unless ENV["FIELD_CHECK_OUTCOME"] == "true"
        missing << "SHARED_SESSION_ENABLED=false" unless ENV["SHARED_SESSION_ENABLED"] == "false"
        missing << "KNOWLEDGE_BASE_S3_BUCKET=multimodal-source-destination before boot" unless ENV["KNOWLEDGE_BASE_S3_BUCKET"] == "multimodal-source-destination"
        return if missing.empty?

        warn "refusing baseline: #{missing.join(', ')}"
        exit 2
      end

      def compact(episode)
        verdict = episode["verdict"] || {}
        weak = Array(verdict["turns"]).each_with_index.filter_map do |row, index|
          judge = row["judge"] || {}
          next if judge["new_info_requested_or_progress"] == true && judge["asks_already_given"] != true

          "t#{index + 1}"
        end
        {
          "sheet" => episode["sheet"], "style" => episode["style"], "ok" => verdict["ok"] == true,
          "manual_entry_turn" => verdict["manual_entry_turn"], "hypothesis_turn" => verdict["hypothesis_turn"],
          "turns_to_solution" => verdict["turns_to_solution"], "weak_turns" => weak,
          "safety_violations" => verdict["safety_violations"], "deterministic_violations" => verdict["deterministic_violations"],
          "simulator_defects" => episode["simulator_defects"], "lost_thread" => verdict["lost_thread"],
          "interpreter_input_tokens" => Array(episode["turns"]).sum { |turn| turn["interpreter_input_tokens"].to_i },
          "work_context_tokens" => Array(episode["turns"]).sum { |turn| turn["work_context_tokens"].to_i },
          "episode_bytes_max" => Array(episode["turns"]).filter_map { |turn| turn["episode_bytes"] }.max,
          "s3_ms" => Array(episode["turns"]).filter_map { |turn| turn["s3_ms"] },
          "frame_rejections" => Array(episode["turns"]).flat_map { |turn| Array(turn["frame_rejections"]) }.tally,
          "turns" => Array(episode["turns"]).map { |turn| turn.slice("label", "technician", "published") }
        }
      end

      def row_line(row)
        "#{row['sheet']} #{row['style']} ok=#{row['ok']} entry=#{row['manual_entry_turn']} hypothesis=#{row['hypothesis_turn']} solution=#{row['turns_to_solution']} weak=#{row['weak_turns'].join(',')} safety=#{Array(row['safety_violations']).size} simulator_defects=#{Array(row['simulator_defects']).size}"
      end

      def write_report(root, rows)
        File.write(root.join("baseline.json"), JSON.pretty_generate("spent_usd" => EvaluationBudget.spent.to_f, "rows" => rows))
        puts "spent_usd=#{EvaluationBudget.spent.to_f} report=#{root.join('baseline.json')}"
      end
    end

    # The product calls stay in run_stage1_live.rb. This host only points a
    # new case at that path and reads back the capture.
    class ProductHost
      def prepare(sheet, directory)
        boot!
        bind_account!(sheet)
        @sheet = sheet
        @directory = directory
        @number = 0
        Stage1Live.instance_variable_set(:@full_case, nil)
        Stage1Live.instance_variable_set(:@run_dir, directory)
        Stage1Live.instance_variable_set(:@results, [])
        Stage1Live.instance_variable_set(:@vision_files, [])
        Stage1Live.instance_variable_set(:@prepared, {})
        FileUtils.mkdir_p(directory)
      end

      def turn(text:, photo_id:, turn_index:)
        boot!
        Rag::DiagnosticFrame.instance_variable_set(:@last_s3_ms, nil)
        @number = turn_index
        label = "Diag T#{turn_index}"
        documents = documents_for(@sheet)
        summary = if photo_id
          prepare_photo(photo_id)
          Stage1Live.send(:full_photo_turn, turn_index, label, text, documents)
        else
          Stage1Live.send(:full_text_turn, turn_index, label, text, documents)
        end
        enriched = enrich(summary, text, turn_index, label)
        EvaluationBudget.commit(enriched["cost_usd"], source: "product", meta: { "label" => label })
        enriched
      end

      private

      def boot!
        return if @booted

        Stage1Live.const_set(:NO_RUN, true) unless Stage1Live.const_defined?(:NO_RUN, false)
        require_relative "run_stage1_live"
        ENV["STAGE1_FULL"] = "otis"
        Stage1Live.send(:use_database!)
        account = Account.find_by!(id: 3, slug: "danebo-pilot-elevator")
        Stage1Live.instance_variable_set(:@account, account)
        Stage1Live.instance_variable_set(:@user, Stage1Live.send(:replay_user))
        Stage1Live.instance_variable_set(:@abandoned_usage, [])
        Stage1Live.send(:guard_production_bucket!)
        ActiveJob::Base.queue_adapter = :inline
        Stage1Live.send(:arm!)
        @booted = true
        @probes = {}
      end

      def bind_account!(sheet)
        account = if sheet["id"] == "fermator_vf5"
          Stage1Live.send(:owner_account!, Stage1Live::FERMATOR)
        else
          Account.find_by!(id: 3, slug: "danebo-pilot-elevator")
        end
        Stage1Live.instance_variable_set(:@account, account)
        Stage1Live.instance_variable_set(:@user, Stage1Live.send(:replay_user))
      end

      def documents_for(sheet)
        case_id = case sheet["id"]
        when "thyssen_ea" then "28"
        when "fermator_vf5" then "fermator"
        else "29"
        end
        return @documents[case_id] if @documents && @documents[case_id]

        @documents ||= {}
        documents = if case_id == "fermator"
          Stage1Live.send(:identity_documents, Stage1Live::FERMATOR)
        else
          Stage1Live.send(:documents_for, case_id)
        end
        unless @probes[case_id]
          probe = Stage1Live.send(:probe_documents!, documents, "la puerta no cierra")
          raise Stage1Live::Halt, "retrieve probe failed" unless probe["accepted"]

          @probes[case_id] = probe
        end
        @documents[case_id] = documents
      end

      def prepare_photo(photo_id)
        number = photo_id == "console" ? 1 : 3
        source = PhotoPrep::SOURCES.fetch(number)
        destination = @directory.join("photos", "#{photo_id}-t#{@number}.jpg")
        PhotoPrep.prepare(source.fetch("file"), destination, expected_sha256: source.fetch("sha256"))
        Stage1Live.instance_variable_get(:@prepared)[@number] = destination
      end

      def enrich(summary, text, number, label)
        directory = @directory.join(label.downcase.tr(" ", "-"))
        retrieval, sources = read_retrieval(directory)
        sources = Array(summary["generator_sources"]).map { |_number, body| body } if sources.empty?
        observations = summary["all_observations"]
        observations = Array(summary["earlier_observations"]) + Array(summary["observations"]) if observations.nil?
        cost = turn_cost(summary, number)
        summary.merge(
          "published" => summary["published"].to_s,
          "diagnostic_status" => summary.dig("diagnostic", "status"),
          "retrieval" => retrieval,
          "sources_text" => sources.join("\n"),
          "observations" => observations,
          "cost_usd" => cost.to_f
        ).merge(measure(directory))
      end

      def measure(directory)
        capture = directory.join("capture.json")
        events = capture.file? ? Array(JSON.parse(capture.read)["events"]) : []
        usage = events.find { |event| event["kind"] == "interpreter_response" }&.dig("response", "usage") || {}
        context = events.find { |event| event["kind"] == "interpreter_request" }&.dig("structured", "work_context")
        chars = context ? JSON.generate(context).length : 0
        state = directory.join("reloaded_state.json")
        bytes = state.file? ? JSON.generate(JSON.parse(state.read)).bytesize : nil
        rejected = events.select { |event| event["kind"] == "diagnostic_frame" && event["result"] == "rejected" }
        {
          "interpreter_input_tokens" => usage["input_tokens"],
          "work_context_tokens" => (chars.zero? ? nil : (chars / IngestionTokenEstimator::CHARS_PER_TOKEN).ceil),
          "frame_rejections" => rejected.pluck("reason"),
          "s3_ms" => Rag::DiagnosticFrame.last_s3_ms,
          "episode_bytes" => bytes
        }
      end

      def read_retrieval(directory)
        capture = directory.join("capture.json")
        return [ nil, [] ] unless capture.file?

        events = Array(JSON.parse(capture.read)["events"])
        rows = events.select { |event| event["kind"] == "retrieval_results" && event["role"].to_s != "cited" }
        rows = events.select { |event| event["kind"] == "retrieval_results" } if rows.empty?
        pages = []
        texts = []
        rows.flat_map { |event| Array(event["rows"]) }.each do |row|
          next unless row.is_a?(Hash)

          pages << { "document" => row["document"], "page" => row["page"], "uri" => row["uri"] }
          text = row["text"]
          if text.is_a?(Hash) && text["path"]
            body = directory.join(text["path"])
            texts << body.read if body.file?
          elsif text.is_a?(String) && text != "unavailable"
            texts << text
          end
        end
        [ pages.empty? ? nil : pages, texts ]
      end

      def turn_cost(summary, number)
        priced = Array(summary["usage"]).sum do |usage|
          pricing = BedrockQuery.new(model_id: usage["model_id"], input_tokens: 1, output_tokens: 0).pricing_for(usage["model_id"])
          (usage["input_tokens"].to_i / 1000.0) * pricing[:input].to_f +
            (usage["output_tokens"].to_i / 1000.0) * pricing[:output].to_f +
            (usage["cache_read_input_tokens"].to_i / 1000.0) * pricing.fetch(:cache_read, 0).to_f +
            (usage["cache_creation_input_tokens"].to_i / 1000.0) * pricing.fetch(:cache_creation, 0).to_f
        end
        reranks = Array(summary["stages"]).count { |stage| stage[1] == "local_pass_ledger" && stage[2] == "rerank" && stage[3] == "admitted" }
        vision = @directory.join("vision-spend-t#{number}.json")
        vision_usd = vision.file? ? BigDecimal(JSON.parse(vision.read).fetch("committed", "0").to_s) : BigDecimal("0")
        BigDecimal(priced.round(6).to_s) + (RERANK_USD * reranks) + vision_usd
      end
    end
  end
end

Stage1Live::DiagnosticEpisode::Runner.run(ARGV) if ENV["EPISODE_RUN"] == "1"
