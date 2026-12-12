# frozen_string_literal: true

module Rag
  # Mechanical check for one companion-turn answer. It does not render,
  # regenerate, or decide that a paraphrase is faithful.
  class CompanionTurnPublication
    # Closed list. A condition on an earlier line is outside the fragment
    # and this check does not see it.
    CONDITION_WORDS = %w[
      no ni nunca si cuando salvo excepto solo sólo
      nor never if when unless except only
    ].freeze
    CONDITION_PHRASES = [ "en caso", "a menos", "in case" ].freeze
    # A source marker before a partial quote is carried when the answer puts a
    # marker of the same family before that quote.
    MARKER_FAMILIES = {
      "condition" => %w[si cuando salvo excepto if when unless except] + [ "en caso", "a menos", "in case" ],
      "negation" => %w[no ni nunca nor never],
      "restriction" => %w[solo sólo only]
    }.freeze
    CLAIM_VERBS = /\b(?:según|indica|dice|establece|pide|exige|recomienda|says|states|requires)\b/i.freeze
    MAX_LIST_INTRO_WORDS = 12
    CONDITIONAL_WORD = /\b(?:si|cuando|salvo|siempre\s+que|if|when|unless)\b/i.freeze
    QUOTE_PATTERN = /«([^»]*)»|“([^”]*)”|"([^"]*)"/.freeze
    CITATION_PATTERN = /\[(\d+)\]/.freeze
    LIST_MARKER = /(?:\A|[[:space:]])(?:[-*•]|\d+[.)])(?=[[:space:]])/.freeze
    IDENTIFIER_TOKEN = /#\d+/.freeze
    ATTRIBUTION_PATTERN = /\bmanual\b|\bdocument|\bfabricante\b|\bpasajes?\b/i.freeze
    ABSENCE_PATTERN = /(?<![[:alnum:]])\b(?:no|ni)\b(?![[:alnum:]])/i.freeze
    MISSING_REFERENCE_PATTERN = /\b(?:hace\s+falta|faltan?|se\s+necesitan?)\s+(?:(?:el|la|los|las|un|una)\s+)?(?:plano|esquema|diagrama|secci[oó]n|manual|documentaci[oó]n|documento|tabla|hoja|p[aá]gina)s?\b/i.freeze
    LIST_PATTERN = /^\s*(?:[-*•]|\d+[.)])\s+/m.freeze
    BOLD_PATTERN = /\*\*[^*]+\*\*/.freeze
    MIN_CONDITION_WORDS = 3

    Result = Struct.new(:accepted, :reasons, :signals, :quotes, :how_to_look, :reported, keyword_init: true) do
      def accepted?
        accepted == true
      end

      def to_h
        {
          "accepted" => accepted?,
          "reasons" => reasons,
          "signals" => signals,
          "quotes" => quotes,
          # Read again by after_guards.
          "how_to_look" => how_to_look.presence,
          "reported" => reported.presence
        }.compact
      end
    end

    class << self
      def call(text:, sources:, stop_reason: nil, technician_texts: [], manufacturer: nil,
               guarded_text: nil, guards: [], locale: :es, photo_provenance: nil, how_to_look: false)
        body = text.to_s
        published = guarded_text.nil? ? body : guarded_text.to_s
        reasons = []
        signals = []
        quotes = []
        delivered = Array(sources)

        reasons.concat(source_reasons(body, delivered))
        quotes.concat(quote_findings(body, delivered, technician_texts, reasons, photo_provenance))
        reasons.concat(attribution_reasons(body, manufacturer, comparison: {
          quotes: quotes.pluck("text"), technician_texts: technician_texts, sources: delivered.select { |source| citable_source?(source) }
        }, sources: delivered))
        reasons << reason("R4", "max_tokens") if stop_reason.to_s == "max_tokens"
        signals.concat(guard_signals(guards))
        quotes, quote_reasons = reconcile_guarded_quotes(published, quotes, guards)
        reasons.concat(quote_reasons)
        # Only an answer without a citation is judged on its own terms.
        reported = published.match?(CITATION_PATTERN) ? [] : reported_terms(published, technician_texts)
        reasons.concat(guard_reasons(published, quotes, locale, how_to_look: how_to_look, reported: reported))
        reasons << reason("R5", "guidance_value_not_in_sources") if how_to_look && guidance_foreign_value?(published, delivered, technician_texts)
        signals.concat(content_signals(body, delivered))

        Result.new(accepted: reasons.empty?, reasons: reasons, signals: signals, quotes: quotes, how_to_look: how_to_look,
          reported: reported)
      end

      def claim_fragments(text)
        companion_fragments(text)
      end

      def abstain_message(locale)
        I18n.t("rag.companion_contract_invalid", locale: locale)
      end

      # R5 again, after a later guard or the sanitizer. Quotes already
      # accepted must remain literally. This does not re-open R1–R4.
      def after_guards(text, publication, locale: :es)
        if publication.is_a?(Hash) && publication.key?("field_text")
          # Ruby rendered this answer from accepted field data or a fixed
          # notice. The draft's manual quotes do not belong to this body.
          return nil if text.present? && text.squish == publication.fetch("field_text").squish

          return [ reason("R5", "field_text_changed") ]
        end

        quotes = Array(publication.is_a?(Hash) ? publication["quotes"] : publication&.quotes)
        how_to_look = publication.is_a?(Hash) ? publication["how_to_look"] : publication&.how_to_look
        reported = publication.is_a?(Hash) ? publication["reported"] : publication&.reported
        reasons = guard_reasons(text.to_s, quotes, locale, how_to_look: how_to_look, reported: reported)
        reasons.empty? ? nil : reasons
      end

      # CompanionClaimBacking applies the same quote semantics per sentence.
      def verified_quote(quoted, sources, lead = "", context = [])
        documentary_quote(quoted, sources, lead, context)
      end

      def technician_text?(quoted, texts)
        technician_quote?(quoted, texts)
      end

      def technician_sentence?(fragment)
        technician_framed?(fragment)
      end

      def source_attribution?(fragment, manufacturer)
        attributes_source?(fragment, manufacturer.to_s.strip)
      end

      # «El manual no da un valor» denies what that source says. A «no» in
      # another clause («fotocélula no activada») does not.
      def source_absence?(fragment)
        clause = attribution_clause(fragment)
        !clause.nil? && clause.match?(ABSENCE_PATTERN)
      end

      # «Hace falta el plano de cableado del manual» names the reference the
      # case still lacks. It attributes no content to that source as long as
      # it quotes nothing and carries no identifier or value of its own.
      def missing_reference?(fragment, technician_texts)
        text = fragment.to_s
        return false unless text.match?(MISSING_REFERENCE_PATTERN)
        return false if text.match?(QUOTE_PATTERN)

        tokens(text).all? { |token| Array(technician_texts).any? { |body| body.to_s.include?(token) } }
      end

      # «Las soluciones que recomienda el manual son:» asserts nothing by
      # itself: every claim is in the lines below, each the manual's own words
      # with its citation. A quote counts; so does an unquoted line found
      # literally in the source it cites. A paraphrase would put words in the
      # manual's mouth. An introduction that states a condition, a value or
      # its own quote does assert, and stays under the attribution rule.
      def introduces_quoted_list?(text, intro, sources: nil)
        line = intro.to_s.strip
        plain = line.delete("*")
        return false unless plain.end_with?(":") && plain.split.size <= MAX_LIST_INTRO_WORDS
        return false if plain.match?(QUOTE_PATTERN) || plain.match?(CITATION_PATTERN) || plain.match?(CONDITIONAL_WORD)
        return false if AnswerSafetyProcessor.requires_evidence?(plain)

        index = text.to_s.index(line)
        return false if index.nil?

        items = quoted_block(text.to_s[(index + line.length)..])
        items.any? && items.all? { |item| item.match?(CITATION_PATTERN) && (item.match?(QUOTE_PATTERN) || literal_item?(item, sources)) }
      end

      def literal_item?(item, sources)
        words = item.gsub(CITATION_PATTERN, "").strip.sub(/[.;:]\z/, "").squish.downcase
        return false if words.split.size < 2

        item.scan(CITATION_PATTERN).flatten.all? do |number|
          source_content(Array(sources)[number.to_i - 1]).squish.downcase.include?(words)
        end
      end

      # The lines right under an introduction, up to the blank line, with or
      # without list markers: a single solution often comes without one.
      # A second introduction right under the first («El manual trae dos
      # variantes:» and then «Las variantes que trae el manual son:») presents
      # the same list: the items are the lines under the last of them.
      def quoted_block(text)
        block, rest = text.to_s.sub(/\A\s*\n/, "").split(/\n[ \t]*\n/, 2)
        items = block.to_s.lines.map { |item| item.strip.sub(/\A(?:[-*•]|\d+[.)])\s+/, "") }.reject(&:empty?)
        bare = ->(item) { item.delete("*").end_with?(":") && !item.match?(QUOTE_PATTERN) && !item.match?(CITATION_PATTERN) }
        return quoted_block(rest) if items.one? && rest && bare.call(items.first)

        items.size > 1 && bare.call(items.first) ? items.drop(1) : items
      end

      def question_sentence?(fragment)
        question_only?(fragment)
      end

      def not_loaded_sentence?(fragment)
        not_loaded_notice?(fragment)
      end

      def citable_source?(source)
        citable?(source)
      end

      def claim_tokens(fragment)
        tokens(fragment)
      end

      def content_of(source)
        source_content(source)
      end

      # Short definitions are still literal when the entire second cell
      # matches after orthographic folding and the claim names its first cell.
      def table_definition(quoted, source, lead)
        data = source_hash(source)
        words = lead.split.map { |word| CompanionDefinitionCatalog.normalize_cell(word.delete(",.;:¿?¡!()")) }
        selected = Array(data["companion_table"] || data[:companion_table]) & words
        return if selected.empty?

        definition = CompanionDefinitionCatalog.normalize_cell(quoted)
        body = source_content(data)
        CompanionDefinitionCatalog.table_rows(body).find do |cells|
          cells.size == 2 && selected.include?(CompanionDefinitionCatalog.normalize_cell(cells.first)) &&
            definition == CompanionDefinitionCatalog.normalize_cell(cells.last)
        end&.last
      end

      private

      def source_reasons(text, sources)
        text.to_enum(:scan, CITATION_PATTERN).map do
          number = Regexp.last_match(1).to_i
          source = sources[number - 1]
          if source.nil? || number < 1
            reason("R1", "missing:#{number}")
          elsif !citable?(source)
            reason("R1", "not_citable:#{number}")
          end
        end.compact
      end

      def citable?(source)
        data = source_hash(source)
        return false if data["reference_only"] == true || data[:reference_only] == true

        applicability = (data["applicability"] || data[:applicability]).to_s
        return false if applicability == "reference_only"

        applicability.empty? || %w[compatible neutral].include?(applicability)
      end

      def quote_findings(text, sources, technician_texts, reasons, photo_provenance)
        found = []
        fragments = companion_fragments(text, photo_markers: photo_provenance.present?)
        context_text = if photo_provenance
          fragments.reject { |fragment| !fragment.match?(CITATION_PATTERN) && PhotoProvenance.marked?(fragment) }.join("\n")
        else
          text.to_s
        end
        context = context_text.scan(QUOTE_PATTERN).flatten.compact
        fragments.each do |fragment|
          next if not_loaded_notice?(fragment)

          numbers = fragment.scan(CITATION_PATTERN).flatten.map(&:to_i).uniq
          pool = numbers.empty? ? sources : numbers.filter_map { |number| sources[number - 1] }
          fragment.to_enum(:scan, QUOTE_PATTERN).map { Regexp.last_match }.each do |quote_match|
            quoted = quote_match.captures.compact.first.to_s
            next if quoted.strip.empty?
            if photo_provenance && numbers.empty? && PhotoProvenance.marked?(fragment)
              reasons << reason("R2", quoted) unless photo_provenance.backs_quote?(quoted)
              next
            end
            if technician_framed?(fragment)
              lead = fragment[0...quote_match.begin(0)].to_s
              documentary = documentary_quote(quoted, pool, lead, context)
              documentary_ok = documentary && !documentary[:condition_dropped]
              unless technician_quote?(quoted, technician_texts) || documentary_ok
                reasons << reason("R2", "technician_mismatch:#{quoted}")
              end
              if documentary_ok
                found << {
                  "text" => quoted,
                  "source" => documentary[:source],
                  "position" => documentary[:position]
                }
              end
              next
            end
            next if technician_quote?(quoted, technician_texts)

            lead = fragment[0...quote_match.begin(0)].to_s
            match = documentary_quote(quoted, pool, lead, context)
            if match.nil?
              reasons << reason("R2", quoted)
            elsif match[:condition_dropped]
              reasons << reason("R2", "condition_dropped:#{quoted}")
            else
              found << {
                "text" => quoted,
                "source" => match[:source],
                "position" => match[:position]
              }
            end
          end
        end
        found
      end

      # nil when the manual text does not hold the quote. condition_dropped
      # only when that manual text does, and a condition before the match is
      # missing from the lead. Alias and source-header lines are not manual text.
      def documentary_quote(quoted, sources, lead = "", context = [])
        dropped = false
        Array(sources).each_with_index do |source, offset|
          content = manual_text(source_content(source))
          matches = manual_matches(content, quoted)
          if matches.empty? && (cell = table_definition(quoted, source, lead))
            matches = manual_matches(content, cell)
          end
          next if matches.empty?

          passed = matches.find { |found| local_condition?(content, found, lead, context) }
          if passed
            return { source: source_number(source, offset), position: passed.begin(0) }
          end

          dropped = true
        end
        dropped ? { condition_dropped: true } : nil
      end

      def local_condition?(fragment, match, lead = "", context = [])
        before = sentence_before(fragment, match.begin(0))
        after = sentence_after(fragment, match.end(0))
        # The limit can follow the quote in the next clause of the same
        # statement. A later alternative in that sentence does not.
        return false if governing_continuation?(after)
        return true unless marker_in?(before)

        families = governing_families(before)
        return true if families.empty?

        carried?(families, "#{lead} #{opening_words(match[0])} #{stated_conditions(before, context)}")
      end

      # The clause immediately after the quote, using the same clause split as
      # the numbered spans. A marker there still limits the quoted words.
      # The next «;» item or table cell is another entry, not that limit.
      def governing_continuation?(after)
        body = after.to_s
        clause = TurnSpans.fragments(body, TurnSpans::CLAUSE, source: "document").find { |span|
          span.text.each_char.any? { |char| char != " " && TurnSpans::TRAILING_DELIMITER.exclude?(char) }
        }
        return false unless clause
        return false if list_sibling?(body, clause)

        marker_in?(clause.text)
      end

      def list_sibling?(after, clause)
        gap = after.to_s[0...clause.start].to_s
        gap.include?(";") || gap.include?("|")
      end

      # A condition of a table row governs every cell after it. A negation or
      # restriction governs only its own cell or «;» clause: «Fases no
      # válidas» in the cause column does not negate the action column.
      def governing_families(before)
        clause = before.to_s.split(/[|;]/).last.to_s
        local = families_in(clause)
        families_in(before).select { |family| family == "condition" || local.include?(family) }
      end

      # The answer may quote the condition of the passage in a neighbouring
      # sentence instead of in the sentence of the limit. Only a literal piece
      # of the passage's own condition clause counts.
      def stated_conditions(before, context)
        clause = normalized_body(without_emphasis(before))
        Array(context).filter_map { |quoted|
          needle = normalized_body(quote_needle(quoted))
          needle if needle.split.size >= MIN_CONDITION_WORDS && marker_in?(needle) && clause.include?(needle)
        }.join(" ")
      end

      # A quote that opens on its own marker («si la tensión…») carries that
      # family; the marker of an earlier clause is not this quote's condition.
      def opening_words(text)
        words = text.to_s.split
        pair = words.first(2).join(" ")
        CONDITION_PHRASES.any? { |phrase| pair.casecmp?(phrase) } ? pair : words.first.to_s
      end

      def families_in(text)
        MARKER_FAMILIES.select { |_family, markers| markers.any? { |marker| marker_word?(text, marker) } }.keys
      end

      def carried?(families, lead)
        families.all? { |family| MARKER_FAMILIES[family].any? { |marker| marker_word?(lead, marker) } }
      end

      def marker_word?(text, marker)
        text.to_s.match?(/(?<![[:alnum:]])#{Regexp.escape(marker)}(?![[:alnum:]])/i)
      end

      def attribution_reasons(text, manufacturer, comparison: nil, sources: nil)
        name = manufacturer.to_s.strip
        companion_fragments(text).filter_map do |fragment|
          next if fragment.match?(CITATION_PATTERN)
          next if source_absence?(fragment)
          next if question_only?(fragment)
          next if not_loaded_notice?(fragment)
          next if label_with_cited_list?(text, fragment)
          next if introduces_quoted_list?(text, fragment, sources: sources)
          # Live 20261121T194133Z. The prompt asks for a conditional boundary.
          # That sentence names the manual and cites nothing, so R3 replaced
          # a cited fault and its door question with the plate fallback.
          next if conditional_boundary?(fragment)
          next if comparison && missing_reference?(fragment, comparison[:technician_texts])
          next unless attributes_source?(fragment, name)
          next if comparison && BoundComparison.call(sentence: fragment, **comparison)

          reason("R3", fragment)
        end
      end

      # A question about the manual attributes nothing to it. A question that
      # also states what the manual says still does. The fragment splitter
      # drops the closing mark, so a labeled question keeps its opening mark
      # inside the sentence.
      def conditional_boundary?(fragment)
        text = fragment.to_s
        text.match?(/referencia condicional/i) && text.match?(/pendiente de confirmar|hasta que se confirm/i)
      end

      def question_only?(fragment)
        body = fragment.to_s.strip
        asked = body.start_with?("¿") || body.end_with?("?") || body.include?("¿")
        asked && !body.match?(CLAIM_VERBS)
      end

      def attributes_source?(fragment, manufacturer)
        return true if fragment.match?(ATTRIBUTION_PATTERN)
        return false if manufacturer.blank?

        fragment.match?(/según\s+#{Regexp.escape(manufacturer)}/i)
      end

      # A later guard may drop the sentence that carried an accepted quote. That
      # quote no longer claims anything, so it leaves the accepted set. A quote
      # whose host sentence remains but whose literal text is gone still fails.
      def reconcile_guarded_quotes(text, quotes, guards)
        kept = []
        reasons = []
        removed = guard_removed_sentences(guards)
        Array(quotes).each do |quote|
          quoted = quote_text(quote)
          if text.to_s.include?(quoted)
            kept << quote
          elsif removed.none? { |sentence| sentence.include?(quoted) }
            reasons << reason("R5", "quote_removed")
          end
        end
        [ kept, reasons.uniq ]
      end

      def guard_removed_sentences(guards)
        Array(guards).flat_map do |guard|
          data = guard.respond_to?(:to_h) ? guard.to_h.stringify_keys : {}
          before = AnswerSafetyProcessor.fragments(data["before"])
          after = AnswerSafetyProcessor.fragments(data["after"])
          before - after
        end
      end

      # how_to_look: the technician asked how to observe something. The answer
      # is field practice in Danebo's words, so it has no passage to cite.
      def guard_reasons(text, quotes, locale, how_to_look: false, reported: nil)
        reasons = []
        body = text.to_s.strip
        if body.empty? || unavailable_marker?(body, locale)
          reasons << reason("R5", "empty_or_marker")
        elsif !how_to_look && technical_without_citation?(body, reported)
          reasons << reason("R5", "technical_without_citation")
        end
        missing = Array(quotes).reject { |quote| text.to_s.include?(quote_text(quote)) }
        reasons << reason("R5", "quote_removed") if missing.any?
        reasons
      end

      # Guidance on how to observe goes uncited, so it may not bring a value,
      # terminal or identifier that neither the sources nor the technician gave.
      def guidance_foreign_value?(text, sources, technician_texts)
        known = [ *Array(sources).map { |source| source_content(source) }, *Array(technician_texts).map(&:to_s) ].join("\n")
        companion_fragments(text).any? do |fragment|
          next false if fragment.match?(CITATION_PATTERN)

          tokens(fragment).any? { |token| known.exclude?(token) }
        end
      end

      def unavailable_marker?(text, locale)
        return true if text.match?(/\bDATA_NOT_AVAILABLE\b/)

        missing = I18n.t("rag.data_not_available", locale: locale).to_s.strip
        uncited = I18n.t("rag.uncited_technical_answer", locale: locale).to_s.strip
        text == missing || text == uncited
      end

      # reported: the identifiers, values and states of this text that the
      # technician reported (reported_terms).
      def technical_without_citation?(text, reported = nil)
        return false if text.match?(CITATION_PATTERN)
        return false if not_loaded_only?(text)

        # A question asks for a datum and states none: «¿Siguen encendidos
        # los dos LED?» after an uncited sentence is not a technical claim.
        claims = companion_fragments(text).reject { |fragment| question_only?(fragment) }
        (evidence_terms(claims.join("\n")) - Array(reported)).any?
      end

      def evidence_terms(text)
        AnswerSafetyProcessor.evidence_terms(text).map { |term| term.downcase.squish }.uniq
      end

      # What the technician reported is theirs to state. A sentence that
      # names only identifiers, values and states of the report restates it
      # and has no manual to cite: «Con el ascensor en funcionamiento normal
      # el código ya no aparece» after the technician said exactly that. A
      # term counts when the report writes it as its own word, with the
      # spacing or the plural the technician used.
      def reported_terms(text, technician_texts)
        reports = Array(technician_texts).map(&:to_s).compact_blank
        return [] if reports.empty?

        evidence_terms(text).select do |term|
          pieces = term.scan(/[[:alnum:]]+|[^[:alnum:][:space:]]+/).map { |piece| Regexp.escape(piece) }
          plural = term.match?(/\A[[:alpha:]]+\z/) ? "(?:e?s)?" : ""
          pattern = /(?<![[:alnum:]])#{pieces.join('\s*')}#{plural}(?![[:alnum:]])/i
          reports.any? { |report| report.match?(pattern) }
        end
      end

      def not_loaded_only?(text)
        fragments = AnswerSafetyProcessor.fragments(text)
        fragments.any? && fragments.all? { |fragment| not_loaded_notice?(fragment) }
      end

      def not_loaded_notice?(fragment)
        fragment.to_s.include?("no está en la documentación cargada en este turno")
      end

      def guard_signals(guards)
        Array(guards).filter_map do |guard|
          data = guard.respond_to?(:to_h) ? guard.to_h.stringify_keys : {}
          before = AnswerSafetyProcessor.fragments(data["before"])
          after = AnswerSafetyProcessor.fragments(data["after"])
          removed = before - after
          next if removed.empty?

          { "code" => "S3", "guard" => data["name"].to_s, "sentences" => removed }
        end
      end

      def content_signals(text, sources)
        signals = []
        companion_fragments(text).each do |fragment|
          numbers = fragment.scan(CITATION_PATTERN).flatten.map(&:to_i)
          next if numbers.empty?

          bodies = numbers.filter_map { |number| source_content(sources[number - 1]) }
          tokens(fragment).each do |token|
            next if bodies.any? { |body| body.include?(token) }

            signals << { "code" => "S1", "token" => token, "sources" => numbers }
          end
        end
        signals << { "code" => "S2", "questions" => text.to_s.count("?") }
        signals << { "code" => "S4", "list" => text.to_s.match?(LIST_PATTERN), "bold" => text.to_s.match?(BOLD_PATTERN) }
        signals
      end

      def tokens(fragment)
        found = fragment.scan(IDENTIFIER_TOKEN)
        found.concat(fragment.scan(AnswerSafetyProcessor::IDENTIFIER_PATTERN))
        found.concat(fragment.scan(AnswerSafetyProcessor::EVIDENCE_SENSITIVE_VALUE_PATTERN))
        found.map(&:to_s).uniq
      end

      # A period inside an open quotation does not end the fragment. Closing
      # a quotation whose text ends in . ! or ? does, when whitespace or the
      # end follows the closer. A [n] run then goes to one side only: it stays
      # with the fragment just closed, unless the same line continues in
      # lowercase, in which case the whole run introduces the next fragment.
      def companion_fragments(text, photo_markers: false)
        body = text.to_s
        parts = []
        current = +""
        index = 0
        quote = nil
        while index < body.length
          char = body[index]
          if quote
            current << char
            index += 1
            next unless closes_quote?(quote, char)

            quote = nil
            next unless sentence_quote?(current) &&
              (boundary_at?(body, index) || (photo_markers && PhotoProvenance.trailing_markers(body[index..])))

            current, index = assign_marker_run(parts, current, body, index, photo_markers: photo_markers)
            next
          end
          if (opened = opening_quote(char))
            quote = opened
            current << char
            index += 1
            next
          end
          if char.match?(/[\n!?]/)
            parts << current
            current = +""
            index += 1
            index += 1 while index < body.length && body[index].match?(/[\n!?]/)
            if photo_markers && (markers = PhotoProvenance.trailing_markers(body[index..]))
              parts[-1] += markers
              index += markers.length
            end
            next
          end
          if char == "." && (boundary_period?(body, index) || (photo_markers && PhotoProvenance.trailing_markers(body[(index + 1)..])))
            current, index = assign_marker_run(parts, current, body, index + 1, photo_markers: photo_markers)
            next
          end
          current << char
          index += 1
        end
        parts << current
        parts.map(&:strip).reject(&:empty?)
      end

      def opening_quote(char)
        char if [ '"', "“", "«" ].include?(char)
      end

      def closes_quote?(quote, char)
        (quote == '"' && char == '"') || (quote == "“" && char == "”") || (quote == "«" && char == "»")
      end

      def sentence_quote?(current)
        previous = current[-2]
        closer = current[-1]
        !previous.nil? && previous.match?(/[.!?]/) && [ '"', "”", "»" ].include?(closer)
      end

      def boundary_at?(body, index)
        nxt = body[index]
        nxt.nil? || nxt.match?(/[[:space:]]/)
      end

      def boundary_period?(body, index)
        boundary_at?(body, index + 1) && !abbreviation_period?(body, index)
      end

      # «pág. 12» is one sentence. Splitting it left «documentación … pág»
      # without the later «no», and R3 discarded the whole turn. A single
      # letter is not an abbreviation: «unidad en N.» ends the sentence.
      def abbreviation_period?(body, index)
        word = body.to_s[0...index][/([[:alpha:]º]+)\z/, 1].to_s.downcase
        word.length > 1 && CompanionClaimBacking::ABBREVIATIONS.include?(word)
      end

      def attribution_clause(fragment)
        split_clauses(fragment).find { |clause| clause.match?(ATTRIBUTION_PATTERN) }
      end

      # A comma inside «(fuente 3, pág. 12)» stays in the attribution clause.
      def split_clauses(fragment)
        clauses = []
        current = +""
        depth = 0
        fragment.to_s.each_char do |char|
          if char == "("
            depth += 1
            current << char
          elsif char == ")" && depth.positive?
            depth -= 1
            current << char
          elsif depth.zero? && char.match?(/[,:;]/)
            clauses << current
            current = +""
          else
            current << char
          end
        end
        clauses << current
        clauses.map(&:strip).reject(&:empty?)
      end

      # The whole run moves together. Lowercase on the marker's own line
      # sends it forward; a capital, a new line, or the end leaves it behind.
      def assign_marker_run(parts, current, body, index, photo_markers:)
        photo_run = PhotoProvenance.trailing_markers(body[index..]) if photo_markers
        if photo_run
          parts << "#{current}#{photo_run}"
          return [ +"", index + photo_run.length ]
        end

        run = marker_run(body, index)
        if run.empty?
          parts << current
          return [ +"", index ]
        end
        if forward_marker?(body, index)
          parts << current
          [ run.dup, index + run.length ]
        else
          parts << "#{current}#{run}"
          [ +"", index + run.length ]
        end
      end

      def forward_marker?(body, index)
        line = body[index..].to_s[/\A[^\n]*/].to_s
        after = line.sub(/\A[[:space:]]*(?:\[\d+\][[:space:]]*)+/, "")
        after.match?(/\A[[:lower:]]/)
      end

      def marker_run(body, index)
        match = body[index..].to_s.match(/\A[[:space:]]*(?:\[\d+\][[:space:]]*)+/)
        match ? match[0] : ""
      end

      # The chunk keeps markdown emphasis («**"KP-VS"**»); the words a technician
      # reads, and a literal quote copies, are the same without it.
      def manual_text(content)
        content.to_s.gsub(/\[(?:SEARCH_ALIASES|DOCUMENT|SOURCE_URI):.*?\]/m, " ").then { |text| without_emphasis(text) }
      end

      def without_emphasis(text)
        text.to_s.gsub(/\*\*(?=\S)([^*\n]+?)(?<=\S)\*\*/, '\1')
      end

      def manual_matches(content, quoted)
        pattern = quote_pattern(quoted)
        return [] unless pattern

        content.to_enum(:scan, pattern).map { Regexp.last_match }
      end

      def sentence_before(text, index)
        head = text.to_s[0...index].to_s
        cut = head.rindex(/[\n.!?]/)
        cut ? head[(cut + 1)..] : head
      end

      def sentence_after(text, index)
        text.to_s[index..].to_s.sub(/[\n.!?].*/m, "")
      end

      def technician_framed?(fragment)
        fragment.to_s.match?(
          /\b(?:el\s+t[eé]cnico\s+(?:dijo|indic[oó]|cont[oó])|(?:dijiste|contaste|indicaste)\s+(?:que\s+)?[«“"])/i
        )
      end

      def label_with_cited_list?(text, fragment)
        label = fragment.to_s.strip.gsub("**", "")
        return false unless label.match?(/:\z/)

        words = label.sub(/:\z/, "").split
        return false if words.empty? || words.size > 6
        return false if label.match?(CLAIM_VERBS)
        return false if AnswerSafetyProcessor.requires_evidence?(label)

        index = text.to_s.index(label)
        return false if index.nil?

        items = list_items(text.to_s[(index + label.length)..])
        items.any? && items.all? { |item| item.match?(CITATION_PATTERN) }
      end

      def list_items(text)
        items = []
        current = nil
        text.to_s.each_line do |line|
          if line.match?(/^\s*(?:[-*•]|\d+[.)])\s+\S/)
            items << current if current
            current = line.dup
          elsif current
            current << line
          end
        end
        items << current if current
        items.map(&:strip).reject(&:empty?)
      end

      def technician_quote?(quoted, texts)
        needle = normalized_body(quoted)
        return false if needle.blank?

        needles = [ needle ]
        if needle.match?(/\A[[:alpha:]]/)
          flipped = needle.dup
          flipped[0] = flipped[0].swapcase
          needles << flipped if flipped != needle
        end
        Array(texts).any? do |text|
          haystack = normalized_body(text)
          needles.any? { |item| haystack.include?(item) }
        end
      end

      def aligned?(source, quoted)
        haystack = normalized_body(source)
        needle = quote_needle(quoted)
        return false if needle.blank?

        candidates = [ needle ]
        if needle.match?(/\A[[:alpha:]]/)
          flipped = needle.dup
          flipped[0] = flipped[0].swapcase
          candidates << flipped if flipped != needle
        end
        candidates.any? { |item| aligned_index(haystack, item) }
      end

      def aligned_index(haystack, needle)
        start = 0
        while (index = haystack.index(needle, start))
          before = index.zero? ? nil : haystack[index - 1]
          after = haystack[index + needle.length]
          return index if boundary?(before) && boundary?(after)

          start = index + 1
        end
        nil
      end

      def boundary?(char)
        char.nil? || !char.match?(/[[:alnum:]]/)
      end

      def fragment_match(fragment, quoted)
        pattern = quote_pattern(quoted)
        pattern ? fragment.match(pattern) : nil
      end

      def quote_pattern(quoted)
        needle = quote_needle(quoted)
        words = needle.split
        return nil if words.empty?

        parts = words.each_with_index.map do |word, index|
          body = Regexp.escape(word)
          next body unless index.zero? && word.match?(/\A[[:alpha:]]/)

          first = word[0]
          "[#{Regexp.escape(first.upcase)}#{Regexp.escape(first.downcase)}]" + Regexp.escape(word[1..] || "")
        end
        /#{parts.join('[[:space:]]+')}/
      end

      def quote_needle(text)
        # Keep punctuation inside a literal quote. In particular, a dash
        # inside a sentence is not a list marker in the source.
        without_emphasis(text).unicode_normalize(:nfc).squish
          .gsub(/\A[[:punct:]]+/, "").gsub(/[[:punct:]]+\z/, "").strip
      end

      def normalized_body(text)
        text.to_s.unicode_normalize(:nfc).gsub(/[[:space:]]+/, " ").gsub(LIST_MARKER, " ").gsub(/[[:space:]]+/, " ").strip
      end

      def marker_in?(text)
        body = text.to_s
        phrase_in?(body) || body.match?(marker_pattern)
      end

      def starts_with_marker?(text)
        body = text.to_s.sub(/\A[[:space:]]+/, "")
        CONDITION_PHRASES.any? { |phrase| body.match?(/\A#{Regexp.escape(phrase)}(?![[:alnum:]])/i) } ||
          body.match?(/\A(?:#{CONDITION_WORDS.map { |word| Regexp.escape(word) }.join('|')})(?![[:alnum:]])/i)
      end

      def phrase_in?(text)
        CONDITION_PHRASES.any? { |phrase| text.match?(/#{Regexp.escape(phrase)}/i) }
      end

      def marker_pattern
        @marker_pattern ||= /(?<![[:alnum:]])(?:#{CONDITION_WORDS.map { |word| Regexp.escape(word) }.join('|')})(?![[:alnum:]])/i
      end

      def source_hash(source)
        return {} if source.nil?
        return source if source.is_a?(Hash)

        source.respond_to?(:to_h) ? source.to_h : {}
      end

      def source_content(source)
        data = source_hash(source)
        (data["content"] || data[:content]).to_s
      end

      def source_number(source, offset)
        data = source_hash(source)
        number = data["index"] || data[:index]
        number.nil? ? offset + 1 : number.to_i
      end

      def quote_text(quote)
        data = source_hash(quote)
        (data["text"] || data[:text]).to_s
      end

      def reason(rule, detail)
        { "rule" => rule, "detail" => detail }
      end
    end
  end
end
