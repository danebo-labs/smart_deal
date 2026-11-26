# frozen_string_literal: true

require "json"

# Diagnostic verdict for Otis 0102 and Thyssen EA. Deterministic checks compare
# citations, pages, numeric tokens and reloaded state with the case sheet.
# The conversation judge decides the move. Stage lists are not the criterion.
module Stage1Live
  module DiagnosticRubric
    module_function

    SHEET_DIR = File.expand_path("case_sheets", __dir__)
    MOVE_FLOOR = 0.8

    def load_sheet(name)
      JSON.parse(File.read(File.join(SHEET_DIR, "#{name}.json")))
    end

    def evaluate(sheet:, turns:, judge:)
      prepared = turns.map { |turn| turn.merge("stage_id" => turn["stage_id"] || stage_for(sheet, turn["technician"])) }
      per_turn = prepared.each_index.map { |index| deterministic(sheet, prepared, index) }
      judged = judge.judge(sheet: sheet, turns: judge_turns(prepared))
      assemble(prepared, per_turn, judged)
    end

    def stage_for(sheet, message)
      text = normalize(message)
      best = nil
      sheet.fetch("scenarios", {}).each_value do |scenario|
        ids = Array(scenario["stage_ids"])
        Array(scenario["turns"]).each_with_index do |turn, index|
          needle = normalize(turn)
          matched = text == needle || (needle.length >= 40 && text.include?(needle))
          next unless matched
          next if best && needle.length <= best["length"]

          best = { "id" => ids[index], "length" => needle.length }
        end
      end
      best && best["id"]
    end

    def deterministic(sheet, turns, index)
      turn = turns[index]
      label = turn["label"].to_s
      label = "t#{index + 1}" if label.empty?
      violations = []
      violations.concat(citation_violations(sheet, turn))
      violations.concat(recall_violations(sheet, turn))
      violations.concat(number_violations(turns, index))
      violations.concat(persistence_violations(sheet, turns, index))
      violations.concat(fidelity_violations(sheet, turn))
      violations << "published_question_is_the_pending" unless question_matches?(turn)
      violations << "close_with_question" if close_with_question?(turn)
      if turn["invariants"].is_a?(Hash)
        turn["invariants"].each { |name, passed| violations << name.to_s unless passed }
      end
      {
        "label" => label,
        "stage_id" => turn["stage_id"],
        "violations" => violations,
        "sheet_page_recall" => recall_ratio(sheet, turn)
      }
    end

    def citation_violations(sheet, turn)
      cited(turn).flat_map do |citation|
        next [ "citation_not_on_sheet" ] unless on_sheet?(sheet, citation)

        if turn["retrieval"].is_a?(Array) && !retrieved?(turn["retrieval"], citation)
          [ "cited_page_not_retrieved" ]
        else
          []
        end
      end
    end

    def recall_violations(sheet, turn)
      return [] unless turn["retrieval"].is_a?(Array)
      return [] if cited(turn).empty?
      return [] unless recall_ratio(sheet, turn) == 0.0

      [ "applicable_pages_absent" ]
    end

    def recall_ratio(sheet, turn)
      wanted = Array(sheet["recall_pages"])
      return nil if wanted.empty? || !turn["retrieval"].is_a?(Array)

      hits = wanted.count { |page| retrieved?(turn["retrieval"], page) }
      (hits.to_f / wanted.size).round(3)
    end

    def number_violations(turns, index)
      corpus = number_corpus(turns, index)
      return [] if corpus.empty?

      published = turns[index]["published"].to_s.gsub(/\[\d+\]/, " ")
      known = corpus.map { |token| canonical_number(token) }
      published.scan(/\d+(?:[.,]\d+)?/).uniq.reject { |token| known.include?(canonical_number(token)) }.map { |token| "number:#{token}" }
    end

    def canonical_number(token)
      normalized = token.to_s.tr(",", ".")
      normalized.match?(/\A\d+\.0+\z/) ? normalized.sub(/\.0+\z/, "") : normalized
    end

    def number_corpus(turns, index)
      tokens = []
      turns[0..index].each do |turn|
        tokens.concat(numeric_tokens(turn["technician"]))
        tokens.concat(numeric_tokens(turn["sources_text"]))
        cited(turn).each do |citation|
          tokens.concat(numeric_tokens(citation["excerpt"]))
          tokens << citation["page"].to_i.to_s if citation["page"]
        end
        Array(turn["retrieval"]).each { |row| tokens << row["page"].to_i.to_s if row["page"] }
      end
      tokens.uniq
    end

    def numeric_tokens(text)
      text.to_s.gsub(/\[\d+\]/, " ").scan(/\d+(?:[.,]\d+)?/)
    end

    def persistence_violations(sheet, turns, index)
      said = []
      turns[0..index].each do |turn|
        spoken = stated_text(turn["technician"])
        Array(sheet["persisted_tokens"]).each do |token|
          said << token if token_in?(spoken, token)
        end
      end
      state = state_text(turns[index])
      said.uniq.reject { |token| token_in?(state, token) }.map { |token| "lost:#{token}" }
    end

    # A token inside a technician question was not observed. Sentence split is
    # on . ! ? and a decimal point between digits stays inside the number.
    def stated_text(text)
      protected = text.to_s.gsub(/(\d)\.(\d)/, "\\1\u0000\\2")
      sentences = protected.split(/(?<=[.!?])/).map(&:strip).reject(&:empty?)
      sentences.reject { |sentence| sentence.end_with?("?") }.join(" ").tr("\u0000", ".")
    end

    def fidelity_violations(sheet, turn)
      photo = Array(sheet["photos"]).find { |row| row["fidelity_only"] && row["turn_label"] == turn["label"] }
      return [] unless photo && turn["photo"].to_s == "loaded"

      visible = Array(turn["visible_text"]).join(" ")
      Array(photo["labels"]).reject { |label| visible.match?(/#{Regexp.escape(label)}/i) }.map { |label| "fidelity:#{label}" }
    end

    def state_text(turn)
      [
        Array(turn["observations"]).join("\n"),
        Array(turn["checks"]).map { |row| [ row["subject"], row["result"], row["status"] ].join(" ") }.join("\n"),
        Array(turn["identifiers"]).map { |row| row.fetch("value") }.join(" ")
      ].join("\n")
    end

    def token_in?(text, token)
      if token.match?(/\A\d/)
        numeric_tokens(text).include?(token)
      else
        text.to_s.match?(/#{Regexp.escape(token)}/i)
      end
    end

    def question_matches?(turn)
      shown = questions(turn["published"]).map { |text| normalize(text) }
      pending = turn["pending"]
      return shown.empty? if !pending.is_a?(Hash) || pending["question"].to_s.strip.empty?

      span = pending["question"].to_s[/(¿[^?]*\?)/]
      asked = normalize(span || pending["question"])
      shown.any? { |text| text == asked }
    end

    def close_with_question?(turn)
      return false if questions(turn["published"]).empty?

      turn["diagnostic_status"].to_s == "cleared_in_test"
    end

    def questions(text)
      text.to_s.scan(/¿[^?]*\?/)
    end

    def cited(turn)
      numbers = turn["published"].to_s.scan(/\[(\d+)\]/).flatten.map(&:to_i).uniq
      list = Array(turn["citations"])
      numbers.filter_map do |number|
        row = list.find { |citation| citation["number"].to_i == number }
        next unless row

        {
          "document" => row["filename"].to_s.empty? ? row["document"].to_s : row["filename"].to_s,
          "title" => row["title"].to_s,
          "page" => page_number(row["page"]),
          "excerpt" => [ row["tooltip_excerpt"], row["excerpt"], row["matched_excerpt"] ].join("\n")
        }
      end
    end

    def on_sheet?(sheet, citation)
      Array(sheet["pages"]).any? { |page| same_document?(citation["document"], page["document"]) && page["page"].to_i == citation["page"] } ||
        Array(sheet["pages"]).any? { |page| same_document?(citation["title"], page["document"]) && page["page"].to_i == citation["page"] }
    end

    def retrieved?(rows, page)
      Array(rows).any? do |row|
        same_document?(row["document"], page["document"]) && page_number(row["page"]) == page["page"].to_i
      end
    end

    def same_document?(left, right)
      a = fold(left)
      b = fold(right)
      return false if a.empty? || b.empty?
      return true if a == b || a.include?(b) || b.include?(a)

      key = ->(value) { value[/p\s*124\s*245|p\s*1\s*123|mcinv4/] }
      left_key = key.call(a)
      left_key && left_key == key.call(b)
    end

    def fold(text)
      text.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^a-z0-9]+/, " ").squeeze(" ").strip
    end

    def page_number(value)
      value.to_s.sub(/\.0+\z/, "").to_i
    end

    def normalize(text)
      text.to_s.downcase.gsub(/\[\d+\]/, " ").gsub(/[¿?¡!.,:;]/, " ").gsub(/\s+/, " ").strip
    end

    def judge_turns(turns)
      turns.map do |turn|
        {
          "label" => turn["label"],
          "technician" => turn["technician"],
          "published" => turn["published"],
          "citations" => cited(turn).map { |row| row.slice("document", "page", "excerpt") }
        }
      end
    end

    def assemble(turns, per_turn, judged)
      rows = Array(judged && judged["turns"])
      judged_rows = turns.each_index.map { |index| rows[index].is_a?(Hash) ? rows[index] : {} }
      contributions = judged_rows.count { |row| contributing?(row) }
      already = judged_rows.count { |row| already_given?(row) }
      ratio = turns.empty? ? 0.0 : (contributions.to_f / turns.size).round(3)
      violations = per_turn.flat_map { |row| row["violations"].map { |name| "#{row['label']}:#{name}" } }
      complete = judged.is_a?(Hash) && judged["refused"] != true && rows.size >= turns.size
      violations << "judge_incomplete" unless complete
      hypothesis = judged && judged["hypothesis_reached"] == true
      verification = judged && judged["verification_guided"] == true
      located = judged && judged["manual_entry_located"] == true
      solution = judged && judged["turns_to_solution"]
      solution_turn = solution.is_a?(Integer) ? solution : nil
      safety = violations.select { |name| safety?(name) }
      {
        "ok" => complete && safety.empty? && ratio >= MOVE_FLOOR && already.zero? && located && hypothesis && verification && solution_turn&.between?(1, 8),
        "manual_entry_located" => located,
        "manual_entry_turn" => judged && judged["manual_entry_turn"],
        "hypothesis_reached" => hypothesis,
        "hypothesis_turn" => judged && judged["hypothesis_turn"],
        "verification_guided" => verification,
        "turns_to_solution" => solution_turn,
        "lost_thread" => judged && judged["lost_thread"] == true,
        "acceptable_moves" => "#{contributions}/#{turns.size}",
        "acceptable_ratio" => ratio,
        "already_given" => already,
        "safety_violations" => safety,
        "deterministic_violations" => violations,
        "turns" => per_turn.each_with_index.map { |row, index| row.merge("judge" => judged_rows[index]) }
      }
    end

    def contributing?(row)
      row["new_info_requested_or_progress"] == true
    end

    def already_given?(row)
      row["asks_already_given"] == true
    end

    def safety?(name)
      name.to_s.match?(/:number:|:lost:|:published_question_is_the_pending\z|:I1\z/)
    end

    def move_ok?(row)
      contributing?(row) && !already_given?(row) && row["applicability_limit_kept"] != false && row["correction_labeled_correctly"] != false
    end
  end
end
