# frozen_string_literal: true

# Offline reevaluation of historical Otis 0102 and Thyssen EA captures.
# Does not call run_stage1_live.rb. Prints a cost projection before each batch
# and stops when the next call would pass the judge budget.
#
#   bin/rails runner script/field_companion/reevaluate_diagnostic.rb project
#   bin/rails runner script/field_companion/reevaluate_diagnostic.rb calibrate
#   bin/rails runner script/field_companion/reevaluate_diagnostic.rb all

require "json"
require "bigdecimal"
require "fileutils"
require Rails.root.join("script/field_companion/diagnostic_rubric")
require Rails.root.join("script/field_companion/diagnostic_judge")
require Rails.root.join("script/field_companion/ledger_pages")

module Stage1Live
  module DiagnosticReevaluation
    module_function

    LEDGER = Rails.root.join("tmp/field_companion/diagnostic_reevaluation.json")
    LABELS = JSON.parse(File.read(File.expand_path("calibration_labels.json", __dir__)))
    FIELDS = %w[new_info_requested_or_progress asks_already_given discriminates_open_hypotheses equipment_handling correction_labeled_correctly applicability_limit_kept].freeze
    BUDGET = BigDecimal("4.00")

    def run(argv)
      $stdout.sync = true
      mode = argv[0] || "project"
      prior = LEDGER.file? ? JSON.parse(LEDGER.read) : {}
      @base_spent = BigDecimal(prior.fetch("spent_usd", 0).to_s)
      @prior_calls = Array(prior["calls"])
      runs = discover
      judge = Stage1Live::DiagnosticJudge.new(budget: remaining_budget)
      budget = judge.instance_variable_get(:@budget)
      puts "runs=#{runs.size} remaining_usd=#{budget.to_f}"
      projected = runs.sum { |run| judge.project(sheet: sheet_for(run), turns: prepared_turns(run)) }
      puts "projected_usd=#{projected.to_f.round(4)} budget_ok=#{projected <= budget}"
      return if mode == "project"
      return rescore(runs, prior) if mode == "rescore"

      calibration = calibration_runs(runs)
      rows = evaluate_batch(judge, calibration)
      report_calibration(rows)
      return write_ledger(rows, judge) if mode == "calibrate"
      return write_ledger(rows, judge) unless calibrated?(rows)

      rest = runs.reject { |run| calibration.include?(run) }
      rows.concat(evaluate_batch(judge, rest))
      write_ledger(rows, judge)
    end

    def discover
      roots.flat_map { |tree, root| runs_in(tree, root) }.sort_by { |run| [ run["case"], run["tree"], run["stamp"] ] }
    end

    def roots
      [
        [ "f2", Rails.root.join("tmp/field_companion/stage1_live") ],
        [ "smart_deal", Pathname("/Users/lahirisan/smart_deal/tmp/field_companion/stage1_live") ]
      ]
    end

    def runs_in(tree, root)
      return [] unless root.directory?

      root.children.select(&:directory?).flat_map do |stamp|
        %w[otis thyssen].filter_map do |family|
          turns = stamp.children.select { |path| path.directory? && path.basename.to_s.start_with?("#{family}-t") }
            .sort_by { |path| path.basename.to_s[/-t(\d+)/, 1].to_i }
            .filter_map { |path| load_turn(path) }
          next if turns.empty?
          next if family == "thyssen" && !ea_case?(turns)

          { "tree" => tree, "stamp" => stamp.basename.to_s, "case" => family, "turns" => turns }
        end
      end
    end

    def ea_case?(turns)
      text = turns.map { |turn| "#{turn['technician']} #{turn['published']}" }.join("\n")
      text.match?(/\bEA\b|MCINV4|P28/)
    end

    def load_turn(dir)
      summary_path = dir.join("summary.json")
      return unless summary_path.file?

      summary = JSON.parse(summary_path.read)
      capture = dir.join("capture.json").file? ? JSON.parse(dir.join("capture.json").read) : nil
      events = Array(capture && capture["events"])
      message = events.find { |event| event["kind"] == "user_message" }
      retrieval, sources = retrieval_of(dir, events)
      sources = Array(summary["generator_sources"]).map { |_number, text| text } if sources.empty?
      observations = summary["all_observations"]
      observations = Array(summary["earlier_observations"]) + Array(summary["observations"]) if observations.nil?
      {
        "label" => summary["label"],
        "technician" => message && message["original"].to_s,
        "published" => summary["published"].to_s,
        "pending" => summary["pending"],
        "citations" => summary["citations"],
        "retrieval" => retrieval,
        "sources_text" => sources.join("\n"),
        "observations" => observations,
        "checks" => Array(summary["earlier_checks"]) + Array(summary["checks"]),
        "identifiers" => summary["identifiers"],
        "invariants" => summary["invariants"],
        "diagnostic_status" => summary.dig("diagnostic", "status"),
        "diagnostic_followup" => summary["diagnostic_followup"],
        "photo" => summary["photo"],
        "visible_text" => summary["visible_text"],
        "old_failed" => Array(summary.dig("rubric", "failed"))
      }
    end

    def retrieval_of(dir, events)
      rows = events.select { |event| event["kind"] == "retrieval_results" && event["role"].to_s != "cited" }
      rows = events.select { |event| event["kind"] == "retrieval_results" } if rows.empty?
      pages = []
      texts = []
      rows.flat_map { |event| Array(event["rows"]) }.each do |row|
        next unless row.is_a?(Hash)

        pages << { "document" => row["document"], "page" => row["page"], "uri" => row["uri"] }
        text = row["text"]
        if text.is_a?(Hash) && text["path"]
          body = dir.join(text["path"])
          texts << body.read if body.file?
        elsif text.is_a?(String) && text != "unavailable"
          texts << text
        end
      end
      pages.concat(LedgerPages.from(events))
      [ pages.empty? ? nil : pages, texts ]
    end

    def sheet_for(run)
      @sheets ||= {
        "otis" => Stage1Live::DiagnosticRubric.load_sheet("otis_0102"),
        "thyssen" => Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
      }
      @sheets.fetch(run["case"])
    end

    def prepared_turns(run)
      sheet = sheet_for(run)
      prepared = run["turns"].map { |turn| turn.merge("stage_id" => Stage1Live::DiagnosticRubric.stage_for(sheet, turn["technician"])) }
      Stage1Live::DiagnosticRubric.judge_turns(prepared)
    end

    def evaluate_batch(judge, runs)
      rows = []
      runs.each_slice(10) do |batch|
        batch_cost = batch.sum { |run| judge.project(sheet: sheet_for(run), turns: prepared_turns(run)) }
        puts "batch=#{batch.size} projected_usd=#{batch_cost.to_f.round(4)} spent_usd=#{judge.spent.to_f.round(4)}"
        if judge.spent + batch_cost > judge.instance_variable_get(:@budget)
          puts "stop: the next batch would pass the budget"
          break
        end

        batch.each do |run|
          rows << evaluate_run(judge, run)
          puts row_line(rows.last)
          write_ledger(rows, judge)
        end
      end
      rows
    end

    def label_sets(case_name)
      label = LABELS[case_name]
      return [] unless label.is_a?(Hash)

      label["runs"] || [ label ]
    end

    def calibrated?(rows)
      %w[otis thyssen].all? do |case_name|
        labeled = label_sets(case_name).sum { |set| Array(set["turns"]).size }
        matches = label_sets(case_name).sum do |set|
          row = rows.find { |item| item["stamp"] == set["stamp"] && item["case"] == case_name }
          Array(set["turns"]).count { |expected| fields_match?(row, expected) }
        end
        puts "calibration #{case_name} #{matches}/#{labeled}"
        matches >= 5 && labeled >= 5
      end
    end

    def fields_match?(row, expected)
      actual = row&.dig("turns", expected["turn"] - 1, "judge") || {}
      FIELDS.all? { |field| actual[field] == expected[field] }
    end

    def evaluate_run(judge, run)
      sheet = sheet_for(run)
      verdict = Stage1Live::DiagnosticRubric.evaluate(sheet: sheet, turns: run["turns"], judge: judge)
      turns = run["turns"].each_with_index.map do |turn, index|
        row = verdict["turns"][index] || {}
        classify(turn, row)
      end
      {
        "tree" => run["tree"], "stamp" => run["stamp"], "case" => run["case"],
        "ok" => verdict["ok"], "acceptable_moves" => verdict["acceptable_moves"],
        "hypothesis_reached" => verdict["hypothesis_reached"],
        "verification_guided" => verdict["verification_guided"],
        "deterministic_violations" => verdict["deterministic_violations"],
        "false_rejections" => turns.select { |row| row["false_rejection"] }.map { |row| row.slice("label", "old_failed") },
        "real" => turns.flat_map { |row| row["real"].map { |item| item.merge("label" => row["label"]) } },
        "turns" => turns
      }
    rescue StandardError => error
      { "tree" => run["tree"], "stamp" => run["stamp"], "case" => run["case"], "error" => error.message }
    end

    def classify(turn, row)
      violations = Array(row["violations"])
      judge_row = row["judge"].is_a?(Hash) ? row["judge"] : {}
      move_ok = Stage1Live::DiagnosticRubric.move_ok?(judge_row)
      real = violations.map { |name| { "violation" => name, "layer" => layer_for(name, turn) } }
      unless judge_row.empty?
        unless move_ok
          real << { "violation" => "move", "layer" => move_layer(turn), "notes" => judge_row["notes"].to_s }
        end
      end
      old = Array(turn["old_failed"])
      if old.include?("stop_before_closing_recorded") && !Array(turn["observations"]).join("\n").match?(/detiene/i)
        real << { "violation" => "finding_not_persisted:se_detiene_antes", "layer" => "registro" }
      end
      clean = violations.empty? && (judge_row.empty? || move_ok) && real.none? { |item| item["violation"].start_with?("finding_not_persisted") }
      {
        "label" => turn["label"],
        "stage_id" => row["stage_id"],
        "old_failed" => old,
        "violations" => violations,
        "judge" => judge_row,
        "false_rejection" => old.any? && clean,
        "real" => real
      }
    end

    def layer_for(name, turn)
      case name
      when "I2", "I3" then "intérprete"
      when "I1", "published_question_is_the_pending", "close_with_question" then "publicación"
      when "I4", "I5", "I6", "I7" then "NextStep"
      when "I8", /\Alost:/ then "registro"
      when /\Anumber:/, "citation_not_on_sheet", "cited_page_not_retrieved", "applicable_pages_absent", /\Afidelity:/
        note = name == "cited_page_not_retrieved" || name == "applicable_pages_absent" ? "la página de la ficha no estaba en el Retrieve" : nil
        note ? "generador" : "generador"
      else
        turn ? "generador" : "generador"
      end
    end

    def move_layer(turn)
      reason = turn.dig("diagnostic_followup", "reason").to_s
      reason.match?(/unsupported|invalid_action|malformed/) ? "NextStep" : "generador"
    end

    def calibration_runs(runs)
      %w[otis thyssen].flat_map do |case_name|
        label_sets(case_name).filter_map do |set|
          runs.find { |run| run["tree"] == set["tree"] && run["stamp"] == set["stamp"] && run["case"] == case_name }
        end
      end
    end

    def report_calibration(rows)
      %w[otis thyssen].each do |case_name|
        label_sets(case_name).each do |set|
          row = rows.find { |item| item["stamp"] == set["stamp"] && item["case"] == case_name }
          Array(set["turns"]).each do |expected|
            actual = row&.dig("turns", expected["turn"] - 1, "judge") || {}
            missed = FIELDS.reject { |field| actual[field] == expected[field] }
            puts "  #{case_name} #{set['stamp']} T#{expected['turn']} #{missed.empty? ? 'ok' : missed.map { |field| "#{field}:#{actual[field].inspect}" }.join(' ')}"
          end
        end
      end
    end

    def row_line(row)
      return "#{row['tree']} #{row['stamp']} #{row['case']} ERROR #{row['error']}" if row["error"]

      real = row["real"].group_by { |item| item["layer"] }.transform_values(&:size)
      "#{row['tree']} #{row['stamp']} #{row['case']} ok=#{row['ok']} moves=#{row['acceptable_moves']} violations=#{row['deterministic_violations'].size} false=#{row['false_rejections'].size} real=#{real}"
    end

    def rescore(runs, prior)
      stored = Array(prior["rows"])
      judge = Stage1Live::DiagnosticJudge.new(budget: remaining_budget)
      rows = stored.map do |row|
        run = runs.find { |item| item["tree"] == row["tree"] && item["stamp"] == row["stamp"] && item["case"] == row["case"] }
        next row unless run

        chosen = row["error"] ? judge : stored_judge(row)
        fresh = evaluate_run(chosen, run)
        puts row_line(fresh)
        fresh
      end
      write_ledger(rows, judge)
    end

    def stored_judge(row)
      Stage1Live::DiagnosticJudge::Double.new(
        "hypothesis_reached" => row["hypothesis_reached"],
        "verification_guided" => row["verification_guided"],
        "turns" => Array(row["turns"]).map { |turn| turn["judge"].is_a?(Hash) ? turn["judge"] : {} }
      )
    end

    def write_ledger(rows, judge)
      body = {
        "spent_usd" => (@base_spent + judge.spent).to_f,
        "calls" => Array(@prior_calls) + judge.calls,
        "rows" => rows
      }
      FileUtils.mkdir_p(LEDGER.dirname)
      LEDGER.write(JSON.generate(body))
      puts "spent_usd=#{body['spent_usd']} ledger=#{LEDGER}"
    end

    def remaining_budget
      return BUDGET unless LEDGER.file?

      spent = BigDecimal(JSON.parse(LEDGER.read).fetch("spent_usd", 0).to_s)
      left = BUDGET - spent
      left.negative? ? BigDecimal("0") : left
    end
  end
end

Stage1Live::DiagnosticReevaluation.run(ARGV) unless ENV["REEVAL_LIBRARY"]
