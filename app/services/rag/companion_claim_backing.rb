# frozen_string_literal: true

module Rag
  # Sentence-level filter for a companion-direct answer, before
  # CompanionTurnPublication. A sentence that cites [n] needs a literal quote
  # of that source, or a translation that keeps the same entities, scope, and
  # conditions. A detached nominal value can be rewritten from one verified
  # table row. Every recovered claim passes the same checks before publication.
  class CompanionClaimBacking
    # A label such as «PasCom 24V» or «+» names a thing; it does not back
    # what the sentence says about it.
    MIN_BACKING_WORDS = 4
    CITATION_PATTERN = CompanionTurnPublication::CITATION_PATTERN
    QUOTE_PATTERN = CompanionTurnPublication::QUOTE_PATTERN
    # Bold is also used for labels, so it only counts when it is literal.
    BOLD_PATTERN = /\*\*([^*]+)\*\*/.freeze
    LIST_PREFIX = /\A(\s*(?:[-*•]|\d+[.)])\s+)/.freeze
    ABBREVIATIONS = %w[p pp pág págs fig sec núm nº n aprox máx mín ej etc approx max min].freeze
    OPENERS = { "«" => "»", "“" => "”", '"' => '"' }.freeze
    # «No sé cómo identificar #21», «no puedo medir», «can't check». Not
    # «no sé si…», which is doubt the technician can still check.
    INABILITY = /(?<![[:alnum:]])(?:no\s+(?:s[ée]|sabr[ií]a|puedo|podr[ií]a|consigo|logro)(?:\s+(?:c[oó]mo|bien))?|can(?:'|no)?t|(?:do\s+not|don't)\s+know\s+how\s+to)\s+(?:identificar|comprobar|verificar|medir|ver|saber|revisar|localizar|ubicar|encontrar|distinguir|identify|check|verify|measure|tell|find|locate)(?![[:alnum:]])[^.!?]*/i.freeze
    ACTION_LEAD = /\A[[:space:]*_]*(?:¿\s*)?(?:(?:puedes|podr[ií]as|necesito\s+que)\s+)?((?:confirm|comprob|comprueb|verific|revis|identific|ubic|localiz|med[ií]r|mid[ae]|chequ|inspeccion|check|verify|measure|inspect|identify|locate)[[:alpha:]]*)(?![[:alpha:]]*:)/i.freeze
    DEPENDENT_LEAD = /\A(?:esto|eso|ello|esta indicaci[oó]n|esa indicaci[oó]n|this|that)\b/i.freeze
    DEPENDENT_ALTERNATIVE = /\A
      (?:(?:por\s+eso|por\s+lo\s+tanto|as[ií]\s+que|therefore|so|for\s+that\s+reason|that(?:['’]s|\s+is)\s+why)\s*,?\s+)?
      (?:
        (?:no\s+)?(?:la|lo|las|los)\s+(?:recomiend\w*|descart\w*) |
        (?:no\s+)?(?:se\s+)?(?:recomiend\w*|descart\w*)\s+(?:eso|(?:esa|esta)\s+(?:opci[oó]n|alternativa)) |
        (?:I\s+)?(?:(?:do\s+not|don['’]t|wouldn['’]t)\s+)?(?:recommend|rule\s+out)\s+(?:it|(?:that|this)\s+(?:option|alternative))
      )\b/ix.freeze
    INLINE_LABEL = /\A\s*\*\*[^*]+:\*\*\s*/.freeze
    REPORTED_FORM = /(?:aste|asteis|aron|ieron|ado|ada|ados|adas|ido|ida|ed)\z/i.freeze
    MAX_CARRY_PASSES = 3
    # «ese mínimo»: points at a limit that an earlier sentence quoted.
    DANGLING_LIMIT = /(?<![[:alnum:]])(?:ese|dicho|este)\s+(?:m[ií]nimo|l[ií]mite)/i.freeze
    STATED_LIMIT = /\bno\s+(?:puedes|puede|sabes|es\s+posible)\b|\bsin\s+poder\b|\bcannot\b|\bcan't\b/i.freeze
    # A reported reading stays when it shares its sentence with an unquoted
    # citation. Only the clause that carries [n] leaves.
    SOURCE_CUE = /\A\s*(?:y\s+)?(?:el\s+|la\s+|los\s+|las\s+)?(?:rango|fuente|manual|paso|criterio|seg[uú]n|documentad)/i.freeze

    Result = Struct.new(:text, :removed, :reattributed, keyword_init: true) do
      def changed?
        removed.any? || reattributed.to_a.any?
      end

      def to_h
        { "removed" => removed, "reattributed" => reattributed.to_a, "changed" => changed? }
      end
    end

    def self.call(...)
      new(...).call
    end

    def initialize(text:, sources:, technician_texts: [], manufacturer: nil, episode: nil, admitted_observation: nil)
      @text = text.to_s
      @sources = Array(sources)
      @technician_texts = Array(technician_texts)
      @manufacturer = manufacturer
      @photo_provenance = PhotoProvenance.new(admitted_observation) if PhotoProvenance.active?(episode)
      @removed = []
      @reattributed = []
      @context = []
      @text = without_internal_claims(@text)
      @internal_removals = @removed.dup
      @list_intros = cited_list_intros(@text)
    end

    def call
      lines = filter_lines
      lines = carry_quotes(lines)
      lines = drop_dangling_limits(lines)
      lines = drop_uncited_list_attributions(lines)
      lines = drop_orphan_labels(lines) if changed?
      body = lines.join("\n").gsub(/\n{3,}/, "\n\n").strip
      Result.new(text: body, removed: @removed, reattributed: @reattributed)
    end

    private

    # A marker is an extraction annotation, even when a retrieved chunk
    # contains it verbatim. Remove the passage and its local elaboration
    # before citation recovery can turn it into documentary backing.
    def without_internal_claims(text)
      removed_topics = []
      text.split(/(\n[ \t]*\n)/).filter_map do |block|
        if block.match?(AnswerSafetyProcessor::INTERNAL_MARKER_PATTERN)
          cleaned, removed_topics = strip_marker_passage(block)
          next cleaned
        end
        next block if block.blank?

        topics = CompanionTurnPublication.claim_tokens(block)
        dependent = topics.any? && (topics - removed_topics).empty? &&
          CompanionTurnPublication.claim_fragments(block).all? { |row| CompanionTurnPublication.question_sentence?(row) }
        removed_topics = []
        if dependent
          @removed << { "sentence" => block, "reason" => "internal_marker_followup" }
          next
        end

        block
      end.join
    end

    def strip_marker_passage(block)
      after_marker = false
      topics = []
      lines = block.split("\n").filter_map do |line|
        prefix = line[LIST_PREFIX, 1].to_s
        kept = sentences(line.delete_prefix(prefix)).reject do |sentence|
          internal = sentence.match?(AnswerSafetyProcessor::INTERNAL_MARKER_PATTERN)
          dependent = after_marker && (sentence.sub(INLINE_LABEL, "").match?(DEPENDENT_LEAD) || dependent_alternative?(sentence))
          after_marker = internal || dependent
          if after_marker
            topics.concat(CompanionTurnPublication.claim_tokens(sentence.gsub(QUOTE_PATTERN, " ")))
            @removed << { "sentence" => sentence, "reason" => "internal_marker" }
          end
          after_marker
        end
        "#{prefix}#{kept.join(' ')}" if kept.any?
      end
      [ lines.join("\n").presence, topics.uniq ]
    end

    def filter_lines
      # Track the original predecessor across line and paragraph breaks.
      # Adjacency in the shortened answer can give a pronoun a new meaning.
      previous_removed = false
      cited = nil
      @text.split("\n", -1).filter_map do |line|
        next line if line.strip.empty?

        prefix = line[LIST_PREFIX, 1].to_s
        previous = nil
        kept = sentences(line.delete_prefix(prefix)).filter_map do |sentence|
          before = @removed.size
          if previous_removed && dependent_alternative?(sentence)
            @removed << { "sentence" => sentence, "reason" => "removed_antecedent" }
            previous = nil
          else
            previous = kept_sentence(sentence, previous: previous, cited: cited)
            cited = row_lead(cited, previous)
          end
          previous_removed = previous.nil? || (@removed.size > before && @removed.last["reason"] == "unbacked_citation") unless label?(sentence)
          previous
        end
        "#{prefix}#{kept.join(' ')}" if kept.any?
      end
    end

    def dependent_alternative?(sentence)
      sentence.sub(INLINE_LABEL, "").delete("*_").match?(DEPENDENT_ALTERNATIVE)
    end

    # A limit quoted on its own keeps its passage condition when a kept
    # sentence quotes that condition, and a comparison keeps the limit a kept
    # sentence quotes. Only quotes that survived the previous pass can carry,
    # so a removed sentence never vouches for another. A quote that survives
    # only thanks to the context can in turn carry the comparison that names
    # it, so the pass repeats while the kept quotes grow. Three passes at most.
    def carry_quotes(lines)
      MAX_CARRY_PASSES.times do
        break unless @removed.any? { |item| %w[unverified_quote uncited_attribution].include?(item["reason"]) }

        kept = if @photo_provenance
          lines.flat_map { |line| sentences(line).reject { |sentence| visual_claim?(sentence) } }
            .join("\n").scan(QUOTE_PATTERN).flatten.compact
        else
          lines.join("\n").scan(QUOTE_PATTERN).flatten.compact
        end
        break if kept.empty? || kept.sort == @context.sort

        @removed = @internal_removals.dup
        @reattributed = []
        @context = kept
        lines = filter_lines
      end
      lines
    end

    def changed?
      @removed.any?
    end

    # «Esa lectura está por debajo de ese mínimo» has no referent once the
    # sentence that quoted the limit left. Without a kept quote of a limit
    # anywhere in the answer, the sentence that points at it leaves too.
    def drop_dangling_limits(lines)
      return lines if lines.join("\n").scan(QUOTE_PATTERN).flatten.compact.any? { |text| text.match?(BoundComparison::LIMIT_WORD) }

      lines.filter_map do |line|
        next line unless line.match?(DANGLING_LIMIT)

        prefix = line[LIST_PREFIX, 1].to_s
        kept = sentences(line.delete_prefix(prefix)).reject do |sentence|
          sentence.match?(DANGLING_LIMIT) && @removed.push("sentence" => sentence, "reason" => "dangling_limit")
        end
        "#{prefix}#{kept.join(' ')}" if kept.any?
      end
    end

    # A heading such as «**Pasos a seguir:**» loses its meaning once the
    # lines it introduced were dropped.
    def drop_orphan_labels(lines)
      lines.each_with_index.reject do |line, index|
        next false unless label?(line)

        following = lines[(index + 1)..].to_a.find { |item| !item.strip.empty? }
        following.nil? || label?(following) || following.strip.start_with?("¿")
      end.map(&:first)
    end

    # An attributed introduction can assert a condition or an instruction.
    # Discard it independently of the following items, each of which already
    # passed its own backing check.
    def drop_uncited_list_attributions(lines)
      lines.each_with_index.reject do |line, index|
        next false unless label?(line) && line.match?(CompanionTurnPublication::CLAIM_VERBS)
        next false if line.match?(CITATION_PATTERN)
        next false if CompanionTurnPublication.introduces_quoted_list?(lines[index..].join("\n"), line, sources: @sources)

        following = lines[(index + 1)..].find(&:present?)
        next false unless following&.match?(LIST_PREFIX) && following.match?(CITATION_PATTERN)

        @removed << { "sentence" => line.strip, "reason" => "uncited_attribution" }
      end.map(&:first)
    end

    def label?(line)
      line.strip.gsub("**", "").end_with?(":")
    end

    def kept_sentence(sentence, previous: nil, cited: nil)
      reason = drop_reason(sentence)
      return sentence if reason.nil?

      moved = reattributed(sentence, cited) if reason == "unverified_quote"
      return moved if moved
      if reason == "unbacked_citation" &&
          (kept = bind_table_quantity(sentence, previous) || row_cell_after_code(sentence, cited) ||
            faithful_prefix(sentence) || split_judgment(sentence) || salvage_report(sentence))
        return kept
      end

      @removed << { "sentence" => sentence, "reason" => reason }
      nil
    end

    NOMINAL_QUANTITY = /\A(?:el valor|la tensi[oó]n|el voltaje|la corriente|la presi[oó]n) nominal es #{CitedParaphrase::QUANTITY}\z/i

    # A detached nominal value inherits no equipment identity. It can be
    # rewritten as a documentary row if the preceding accepted quote and
    # this value identify exactly one row in the same cited table.
    def bind_table_quantity(sentence, previous)
      return unless previous

      markers = sentence.scan(CITATION_PATTERN).flatten
      return unless markers.one? && previous.scan(CITATION_PATTERN).flatten.uniq == markers

      claim = sentence.gsub(CITATION_PATTERN, "").delete("*").strip.delete_suffix(".").strip
      return unless claim.match?(NOMINAL_QUANTITY)

      source = @sources[markers.first.to_i - 1]
      return unless CompanionTurnPublication.citable_source?(source)

      quotes = documentary_quotes(previous, QUOTE_PATTERN).map(&:first).select { |quote| backing?(quote) }
      return if quotes.empty?

      values = CitedParaphrase.quantities(claim)
      rows = table_quantity_rows(source, quotes, values)
      return unless rows.one?

      caption, cell = rows.first
      candidate = "La tabla «#{caption}» documenta «#{cell}» [#{markers.first}]."
      return unless drop_reason(candidate).nil?

      @removed << { "sentence" => sentence, "reason" => "rebound_table_quantity" }
      candidate
    end

    # «E2 indica «…» [1]. La acción es «Cerrar Cerradura» [1].» The last
    # kept cited sentence of the answer names the code and cites the same
    # source, so the short cell is read against that code's row.
    def row_cell_after_code(sentence, cited)
      return unless cited

      markers = sentence.scan(CITATION_PATTERN).flatten.uniq
      return unless markers.one? && cited.scan(CITATION_PATTERN).flatten.uniq == markers

      @row_context = cited.gsub(QUOTE_PATTERN, " ")
      sentence if drop_reason(sentence).nil?
    ensure
      @row_context = nil
    end

    # The sentence that names the code leads its row. The cited sentences
    # after it that quote the same source and name no other label keep that
    # lead, as «La causa que indica el manual es «…» [1].» between the code
    # and a short cell of its row. Another source, or another label, starts
    # a new lead.
    def row_lead(lead, kept)
      return lead unless kept&.match?(CITATION_PATTERN)
      return kept if lead.nil? || kept.scan(CITATION_PATTERN).flatten.uniq != lead.scan(CITATION_PATTERN).flatten.uniq

      names_label?(kept) ? kept : lead
    end

    def names_label?(sentence)
      sentence.gsub(QUOTE_PATTERN, " ").gsub(CITATION_PATTERN, " ").scan(CODE_TOKEN).any? { |token| token.match?(/\d/) }
    end

    def table_quantity_rows(source, quotes, values)
      blocks = CompanionTurnPublication.content_of(source).split(/\n\s*\n/)
      blocks.each_cons(2).flat_map do |caption, table|
        scope = caption.squish.delete_suffix(":")
        next [] unless table.start_with?("|") && scope.present? && scope.length <= 240 && scope.exclude?("[")

        table.lines.filter_map do |row|
          _, cell, description = row.split("|", 4).map(&:strip)
          next unless cell && description && quotes.any? { |quote| description.include?(quote) }
          next unless cell.include?("=") && CitedParaphrase.quantities(cell) == values

          [ scope, cell ]
        end
      end
    end

    # Live 20261121T164531Z. «EA indica falla de señales en las líneas de
    # control, entre ellas P28 y BKF» translates the fault row and then names
    # a scope that row does not. The translation stays, with the same [n].
    # The added scope is what leaves. A sentence that is unbacked from its
    # first clause is unchanged: there is no shorter claim to keep.
    def faithful_prefix(sentence)
      marker = sentence[CITATION_PATTERN]
      return nil unless marker && sentence.scan(CITATION_PATTERN).one?

      body = sentence.gsub(CITATION_PATTERN, " ").gsub(/[[:space:]]+/, " ").strip
      cuts = []
      # Live 20261121T181728Z. The translation sat before a colon and the
      # line list after it. The comma cut never saw it, so the fault name left
      # with the list.
      body.scan(/,\s+|\s+\ben\b\s+|:\s+/i) do
        match = Regexp.last_match
        cuts << [ match.begin(0), match[0].strip == "," ]
      end
      return nil if cuts.empty?

      marker_words = marker_inside_words(sentence, marker)
      cuts.reverse_each do |cut, comma|
        head = body[0...cut].strip
        next if head.blank?

        # A comma may open the main clause instead of an added scope: a tail
        # at least as long as the head is that clause, and so is the one that
        # carries the citation. Otherwise «Para el estado 3 del LED, la fuente
        # describe …» keeps only its opening.
        next if comma && body[cut..].split.size >= head.split.size
        next if marker_words && marker_words >= head.split.size

        stop = sentence[/[.!?]\s*\z/].to_s.strip
        # Bold around the translated words hides a claim the plain words back.
        candidate = [ head, head.delete("*") ].uniq.find do |variant|
          drop_reason("#{variant} #{marker}#{stop}").nil?
        end
        next unless candidate

        discarded = body[cut..].strip.sub(/\s*[.!?]\s*\z/, "")
        @removed << { "sentence" => discarded, "reason" => "unbacked_citation" }
        return "#{candidate} #{marker}#{stop}"
      end
      nil
    end

    # Live replay mixed_matched 2026-12-10. «Sí, es el punto pedido: J7-4
    # (señal) y J7-9 (común), justo antes de que se detenga la compuerta [1]»
    # joins the answer's own judgment to a backed fragment. The fragment keeps
    # [n]. The judgment stays as its own sentence without [n] only if it
    # passes alone.
    def split_judgment(sentence)
      marker = sentence[CITATION_PATTERN]
      return nil unless marker && sentence.scan(CITATION_PATTERN).one?

      head, tail = sentence.split(/:\s+/, 2).map(&:strip)
      return nil if head.blank? || tail.blank? || tail.exclude?(marker)
      # A quoted label after the colon is not a statement (a heading such as
      # «Carga cero»); only a paraphrased fragment of a full claim splits.
      return nil if tail.match?(QUOTE_PATTERN) || !backing?(tail.gsub(CITATION_PATTERN, " "))
      return nil if OPENERS.any? { |open, close| head.count(open) != head.count(close) || (open == close && head.count(open).odd?) }

      cited = "#{tail[0].upcase}#{tail[1..]}"
      return nil unless drop_reason(cited).nil?

      judgment = "#{head.sub(/[.!?]\z/, '')}."
      reason = drop_reason(judgment)
      @removed << { "sentence" => judgment, "reason" => reason } if reason
      @removed << { "sentence" => sentence, "reason" => "split_judgment" }
      reason ? cited : "#{judgment} #{cited}"
    end

    # Words before a [n] that does not close the sentence; nil when it closes it.
    def marker_inside_words(sentence, marker)
      at = sentence.index(marker)
      rest = sentence[(at + marker.length)..].to_s.sub(/[.!?]\s*\z/, "")
      return nil if rest.strip.empty?

      sentence[0...at].gsub(CITATION_PATTERN, " ").split.size
    end

    # «al conectar el sensor, pasó a 7 mA, y el rango pedido es 6-8 [1]»
    # keeps the reported measurement and drops the clause that cites without
    # a literal quote. When the citation sits in that same clause, the marker
    # leaves and the reading stays, unless the remainder names a value the
    # sources and the technician did not. A sentence without that measurement
    # is unchanged.
    def salvage_report(sentence)
      return nil if documentary_quotes(sentence, QUOTE_PATTERN).any? { |quoted, _lead| backing?(quoted) }

      body, cited = split_cited_clause(sentence)
      if body.present? && cited.present? && !body.match?(CITATION_PATTERN) &&
          reported_measurement?(body) && drop_reason(body).nil?
        @removed << { "sentence" => cited, "reason" => "unbacked_citation" }
        return body
      end

      stripped = sentence.gsub(CITATION_PATTERN, "").gsub(/[[:space:]]+/, " ").gsub(/\s+([,.;])/, "\\1").strip
      return nil if stripped.blank? || stripped == sentence.strip || !reported_measurement?(stripped)
      return nil unless drop_reason(stripped).nil?

      pool = @sources.select { |source| CompanionTurnPublication.citable_source?(source) }
      return nil if pool.empty? || foreign_tokens?(stripped, pool)

      @removed << { "sentence" => sentence, "reason" => "unbacked_citation" }
      stripped
    end

    def reported_measurement?(text)
      pairs = CitedParaphrase.quantities(text)
      return false if pairs.empty?

      @reported_measurements ||= @technician_texts.flat_map { |report| CitedParaphrase.quantities(report.to_s) }.uniq
      (pairs - @reported_measurements).empty?
    end

    def split_cited_clause(sentence)
      parts = sentence.split(/,\s+/)
      cited_at = parts.rindex { |part| part.match?(CITATION_PATTERN) || part.match?(SOURCE_CUE) }
      return nil unless cited_at&.positive?

      [ parts[0...cited_at].join(", "), parts[cited_at..].join(", ") ]
    end

    # Only a single [n], and only when one other citable source holds every
    # quote with its condition; several or none keep the rejection.
    def reattributed(sentence, cited = nil)
      numbers = sentence.scan(CITATION_PATTERN).flatten.map(&:to_i).uniq
      return nil unless numbers.one?

      quotes = documentary_quotes(sentence, QUOTE_PATTERN)
      return nil if quotes.empty?

      holders = @sources.each_index.select do |index|
        source = @sources[index]
        index != numbers.first - 1 && CompanionTurnPublication.citable_source?(source) &&
          quotes.all? { |quoted, lead| verified?(quoted, [ source ], lead) }
      end
      return nil unless holders.one?

      target = holders.first + 1
      moved = sentence.gsub("[#{numbers.first}]", "[#{target}]")
      # A short cell moved to the source that holds it is still read against
      # the row the answer is quoting there.
      return nil unless drop_reason(moved).nil? || row_cell_after_code(moved, cited)

      @reattributed << { "sentence" => sentence, "from" => numbers.first, "to" => target }
      moved
    end

    def drop_reason(sentence)
      return "unverified_quote" if visual_claim?(sentence) && @photo_provenance.unverified_quote?(sentence)

      return nil if CompanionTurnPublication.not_loaded_sentence?(sentence)
      return "returns_unverifiable" if returns_unverifiable?(sentence)
      return nil if CompanionTurnPublication.technician_sentence?(sentence)

      numbers = sentence.scan(CITATION_PATTERN).flatten.map(&:to_i).uniq
      return uncited_reason(sentence) if numbers.empty?

      pool = numbers.map { |number| number.positive? ? @sources[number - 1] : nil }
      return "missing_source" if pool.any?(&:nil?)
      return "not_citable" unless pool.all? { |source| CompanionTurnPublication.citable_source?(source) }

      quotes = documentary_quotes(sentence, QUOTE_PATTERN)
      return "unverified_quote" unless quotes.all? { |quoted, lead| verified?(quoted, pool, lead) }

      bold = documentary_quotes(sentence, BOLD_PATTERN).select { |quoted, lead| verified?(quoted, pool, lead) }
      backed = (quotes + bold).any? do |quoted, lead|
        backing?(quoted) || pool.any? { |source|
          CompanionTurnPublication.table_definition(quoted, source, lead) || code_row_cell?(quoted, source, sentence)
        }
      end
      return "unbacked_citation" unless backed || CitedParaphrase.faithful?(sentence, pool) || cited_in_source?(sentence, pool)
      return "unbacked_residue" if foreign_tokens?(sentence, pool)

      nil
    end

    # A citation whose words are one numbered fragment of the cited source is
    # that source's statement. The same comparison applies to any manual.
    def cited_in_source?(sentence, pool)
      claim = citation_claim(sentence)
      return false if claim.blank? || claim.split.size < MIN_BACKING_WORDS
      return false unless pool.any? { |source| numbered_source_fragment?(claim, CompanionTurnPublication.content_of(source)) }

      verdict = CompanionTurnPublication.verified_quote(claim, pool, "")
      verdict && !verdict[:condition_dropped]
    end

    def citation_claim(sentence)
      claim = sentence.to_s.dup
      claim.scan(CITATION_PATTERN).flatten.uniq.each { |number| claim.gsub!("[#{number}]", " ") }
      trimmed = claim.squish
      trimmed = trimmed.chop while trimmed[-1] && TurnSpans::TRAILING_DELIMITER.include?(trimmed[-1])
      trimmed.rstrip
    end

    def numbered_source_fragment?(claim, content)
      return false if content.blank?

      found = TurnPerception.locate(claim, content)
      return false unless found["status"] == "located"

      claim_span = TurnSpans::Span.new("technician", found["fragment"], found["start"], found["end"])
      spans = TurnSpans.new(content)
      spans.to_prompt.any? do |row|
        TurnSpans.same_numbered_fragment?(spans[row.fetch("index")], claim_span, content)
      end
    end

    # What the technician said they cannot identify or check is a limit of
    # the case, not a pending action handed back under another wording.
    def returns_unverifiable?(sentence)
      verb = sentence.sub(INLINE_LABEL, "")[ACTION_LEAD, 1]
      return false if verb.nil? || verb.match?(REPORTED_FORM)
      return false if sentence.match?(STATED_LIMIT)

      text = sentence.downcase.delete("#")
      unverifiable_keys.any? { |key| text.match?(/(?<![[:alnum:]])#{Regexp.escape(key)}(?![[:alnum:]])/) }
    end

    def unverifiable_keys
      @unverifiable_keys ||= @technician_texts.flat_map { |text|
        text.to_s.scan(INABILITY).flat_map { |clause| clause_keys(clause) }
      }.uniq
    end

    # «#21» stays a key; a bare «3» keeps the word before it («nivel 3»).
    def clause_keys(clause)
      clause.scan(CompanionPlanEvidence::LABEL_TOKEN).filter_map do |token|
        key = token.delete_prefix("#").downcase
        next key if key.length >= CompanionPlanEvidence::MIN_LABEL_CHARS

        clause[/([[:alpha:]]+)\s+#?#{Regexp.escape(token.delete_prefix('#'))}(?![[:alnum:]])/, 1]&.downcase&.then { |word| "#{word} #{key}" }
      end
    end

    # A literal quote does not carry an identifier or value written next to it.
    def foreign_tokens?(sentence, pool)
      residue = sentence.gsub(QUOTE_PATTERN, " ").gsub(BOLD_PATTERN, " ").gsub(CITATION_PATTERN, " ")
      bodies = pool.flat_map { |source| [ CompanionTurnPublication.content_of(source), source["document"].to_s ] } +
        @technician_texts.map(&:to_s)
      bodies.map! { |body| CitedParaphrase.normalize_units(body) }
      labels = residue.scan(CompanionPlanEvidence::LABEL_TOKEN).select { |token| token.length >= CompanionPlanEvidence::MIN_LABEL_CHARS }
      tokens = CompanionTurnPublication.claim_tokens(CitedParaphrase.normalize_units(residue))
      folded = bodies.map(&:downcase)
      (tokens + labels).uniq.any? do |token|
        folded.none? { |body| body.include?(token.downcase) } && !joined_labels?(token, bodies) &&
          !shorthand_label?(token, bodies)
      end
    end

    # «77U/N» writes 77U and 77N with one stem: the alternative after the
    # slash takes the place of the stem's last characters. Either expansion
    # is the source's own label.
    def shorthand_label?(token, bodies)
      wanted = token.downcase
      bodies.any? do |body|
        body.split.any? do |word|
          word = word.downcase
          word = word.chop while word[-1] && TurnSpans::TRAILING_DELIMITER.include?(word[-1])
          left, right, extra = word.split("/")
          next false if extra || right.blank? || left.to_s.length <= right.length

          stem = left[0, left.length - right.length]
          stem.count("0-9").positive? && "#{stem}#{right}" == wanted
        end
      end
    end

    # «109-1012» joins a fault and its subcode, which the listing and the
    # technician write apart. A label made only of labels already present is
    # theirs; any part that is not present keeps it foreign.
    def joined_labels?(token, bodies)
      parts = token.tr("-", "/").split("/").compact_blank
      parts.size > 1 && parts.all? { |part| part.count("0-9").positive? && bodies.any? { |body| body.include?(part) } }
    end

    def visual_claim?(sentence)
      @photo_provenance && PhotoProvenance.marked?(sentence) && !sentence.match?(CITATION_PATTERN)
    end

    def uncited_reason(sentence)
      unless visual_claim?(sentence)
        unverified = documentary_quotes(sentence, QUOTE_PATTERN).any? do |quoted, lead|
          !verified?(quoted, @sources, lead)
        end
        return "unverified_quote" if unverified
      end
      return nil unless CompanionTurnPublication.source_attribution?(sentence, @manufacturer)
      return nil if CompanionTurnPublication.source_absence?(sentence)
      return nil if CompanionTurnPublication.missing_reference?(sentence, @technician_texts)
      return nil if CompanionTurnPublication.question_sentence?(sentence)
      return "uncited_attribution" if @list_intros.include?(sentence)
      return nil if sentence.strip.end_with?(":")
      return nil if bound_comparison?(sentence)

      "uncited_attribution"
    end

    # A redundant source introduction is discarded only when the following
    # list already supplies backed excerpts. The list takes its own claims.
    def cited_list_intros(text)
      lines = text.lines.map(&:strip).reject(&:empty?)
      lines.each_with_index.filter_map do |line, index|
        next unless line.end_with?(":") && line.match?(/\bseg[uú]n (?:la fuente|el manual|el plano)\b/i)
        next unless line.match?(/\b(?:es esta|siguiente|as[ií]):\z/i)

        following = lines[index + 1, 2].to_a
        line if following.any? { |item| item.match?(LIST_PREFIX) && item.match?(CITATION_PATTERN) }
      end
    end

    def bound_comparison?(sentence)
      BoundComparison.call(
        sentence: sentence, quotes: @context, technician_texts: @technician_texts,
        sources: @sources.select { |source| CompanionTurnPublication.citable_source?(source) }
      )
    end

    def documentary_quotes(sentence, pattern)
      sentence.to_enum(:scan, pattern).filter_map do
        match = Regexp.last_match
        quoted = match.captures.compact.first.to_s.strip
        next if quoted.empty?
        next if CompanionTurnPublication.technician_text?(quoted, @technician_texts)

        [ quoted, sentence[0...match.begin(0)].to_s ]
      end
    end

    def verified?(quoted, pool, lead)
      match = CompanionTurnPublication.verified_quote(quoted, pool, lead, @context)
      !match.nil? && !match[:condition_dropped]
    end

    def backing?(quoted)
      quoted.split.count { |word| word.match?(/[[:alnum:]]/) } >= MIN_BACKING_WORDS
    end

    CODE_TOKEN = /[[:alnum:]]+(?:[-.][[:alnum:]]+)*/

    # A short quote is still the row's statement when it is literal in the
    # source line keyed by the code this sentence names, after that code, as
    # «Cerrar Cerradura» in «| E2 | … | Cerrar Cerradura |» or «Drive
    # Overcurrent» in «### Fault 102 — Drive Overcurrent». The line's key is
    # its first token with a digit, so a heading word before it, or a common
    # word, never keys a row.
    def code_row_cell?(quoted, source, sentence)
      cell = CompanionDefinitionCatalog.normalize_cell(quoted)
      return false if cell.empty?

      words = "#{@row_context} #{sentence.gsub(QUOTE_PATTERN, ' ')}"
      named = words.scan(CODE_TOKEN).map { |word| CompanionDefinitionCatalog.normalize_cell(word) }
      within = /(?<![[:alnum:]])#{Regexp.escape(cell)}(?![[:alnum:]])/
      CompanionTurnPublication.content_of(source).each_line.any? do |line|
        tokens = CompanionDefinitionCatalog.normalize_cell(line.tr("|", " ")).split(" ")
        key = tokens.index { |token| token.match?(/\d/) }
        key && named.include?(tokens[key]) && tokens.drop(key + 1).join(" ").match?(within)
      end
    end

    # A period inside a quotation, a decimal, or a short abbreviation does not
    # end the sentence. A [n] run right after the end stays with it.
    def sentences(line)
      parts = []
      current = +""
      closer = nil
      index = 0
      while index < line.length
        char = line[index]
        current << char
        index += 1
        if closer
          next unless char == closer

          closer = nil
          next unless current[-2].to_s.match?(/[.!?]/) && boundary?(line, index)
        elsif OPENERS.key?(char)
          closer = OPENERS[char]
          next
        elsif !(char.match?(/[.!?]/) && boundary?(line, index) && !abbreviation?(current))
          next
        end
        run = line[index..].to_s[/\A(?:[[:space:]]*\[\d+\])+/].to_s
        photo_run = PhotoProvenance.trailing_markers(line[index..]) if @photo_provenance
        run = photo_run || run
        if photo_run || !citation_leads_next_sentence?(line, index, run)
          current << run
          index += run.length
        end
        parts << current.strip
        current = +""
      end
      parts << current.strip
      parts.reject(&:empty?)
    end

    # A source marker may be the subject of the next sentence. Do not
    # attach it to the preceding sentence and then cut it during validation.
    def citation_leads_next_sentence?(line, index, markers)
      markers.present? && line[(index + markers.length)..].match?(/\A[ \t]+[[:lower:]][^.!?]*[«“"]/)
    end

    # «S03 Encoder Dir. tiene como causa» continues the sentence: a period
    # followed by a lowercase word ends an abbreviation, not a claim.
    def boundary?(line, index)
      nxt = line[index]
      return true if nxt.nil?
      return false unless nxt.match?(/[[:space:]\[*]/)

      !line[index..].match?(/\A[[:space:]]+[[:lower:]]/)
    end

    def abbreviation?(current)
      return false unless current.end_with?(".")

      word = current[0...-1].to_s[/([[:alpha:]º]+)\z/, 1].to_s.downcase
      ABBREVIATIONS.include?(word)
    end
  end
end
