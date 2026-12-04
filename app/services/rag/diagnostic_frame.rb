# frozen_string_literal: true

module Rag
  # Validates the generator's diagnostic frame. Ruby numbers the chunk lines,
  # checks the copied span, and stores line offsets. No model call.
  class DiagnosticFrame
    MAX_BYTES = 600
    SPAN_MAX = 120
    MAX_CANDIDATES = 3
    EQUIPS = %w[known unknown guidance].freeze
    STAGES = %w[identificacion prueba correccion comprobacion].freeze
    STATUSES = %w[open out in].freeze
    IDENTITY_SLOTS = %w[manufacturer model controller].freeze
    OPEN_TAG = "<marco>"
    CLOSE_TAG = "</marco>"

    def self.coerce(raw)
      return nil unless raw.is_a?(Hash)

      raw = raw.deep_stringify_keys
      frame = {}
      frame["equip"] = raw["equip"] if EQUIPS.include?(raw["equip"])
      frame["stage"] = raw["stage"] if STAGES.include?(raw["stage"])
      cands = Array(raw["cands"]).filter_map { |row| triple(row) }.first(MAX_CANDIDATES)
      entry = triple(raw["entry"])
      if entry
        entry["ref"] = true if raw["entry"].is_a?(Hash) && raw["entry"]["ref"] == true
        frame["entry"] = entry
      else
        frame["cands"] = cands if cands.any?
      end
      branches = Array(raw["branches"]).filter_map { |row| branch_row(row) }
      frame["branches"] = branches if branches.any?
      pack(frame)
    end

    def self.consume!(episode:, text:, chunks:, diagnosis: nil, correlation_id: nil)
      raw = text.to_s
      return raw unless episode.respond_to?(:frame=)

      Thread.current[:diagnostic_frame] = nil
      body, inner = extract_marco(raw)
      return pin_and_body(episode, chunks, body) if inner.nil?

      commands = parse_lines(inner)
      if commands.nil?
        note("row_index")
        return pin_and_body(episode, chunks, body)
      end
      unless commands.any? { |command| %i[cand fijar rama].include?(command[0]) }
        return pin_and_body(episode, chunks, body)
      end

      built = build(episode, commands, chunks, diagnosis, correlation_id)
      if built.nil? || JSON.generate(built).bytesize > MAX_BYTES
        note("frame_budget") if built
        return pin_and_body(episode, chunks, body)
      end

      episode.frame = built
      Thread.current[:diagnostic_frame] = { "episode_id" => episode.episode_id.to_s, "frame" => built }
      pin_and_body(episode, chunks, body)
    end

    def self.pin_and_body(episode, chunks, body)
      pin_cited_entry!(episode, chunks, body)
      body
    end

    def self.pin_cited_entry!(episode, chunks, text)
      frame = coerce(episode.frame)
      updated = frame && cite_entry(frame, episode, chunks, text)
      return if updated.nil?
      return note("frame_budget") if JSON.generate(updated).bytesize > MAX_BYTES

      episode.frame = updated
      Thread.current[:diagnostic_frame] = { "episode_id" => episode.episode_id.to_s, "frame" => updated }
    end

    def self.cite_entry(frame, episode, chunks, text)
      return nil if frame["entry"].is_a?(Hash)

      cands = Array(frame["cands"])
      return nil if cands.empty?

      uris = cited_numbers(text).filter_map { |number|
        chunk = chunk_numbered(chunks, number)
        chunk_uri(chunk).presence if chunk
      }.uniq
      cited = cands.select { |cand| uris.include?(cand["uri"].to_s) }
      return nil if cited.empty?

      if equipment_known?(episode)
        owned = cited.select { |cand|
          chunk = find_uri(chunks, cand["uri"])
          chunk && !reference_only?(chunk) && ReferenceWarning.confirmed_equipment?(episode, chunk)
        }
        return nil unless owned.one?

        install_entry(frame, owned.first, reference: false)
      elsif cands.one?
        install_entry(frame, cands.first, reference: true)
      end
    end

    def self.install_entry(frame, triple, reference:)
      entry = triple.dup
      if reference
        entry["ref"] = true
        frame["equip"] = "unknown"
      else
        entry.delete("ref")
        frame["equip"] = "known" unless frame["equip"] == "guidance"
      end
      frame["entry"] = entry
      frame.delete("cands")
      frame
    end

    def self.cited_numbers(text)
      numbers = []
      rest = text.to_s
      while (open = rest.index("["))
        rest = rest[(open + 1)..]
        close = rest.index("]")
        break unless close

        number = integer(rest[0...close])
        numbers << number if number&.positive?
        rest = rest[(close + 1)..]
      end
      numbers.uniq
    end

    def self.take!(episode_id)
      payload = Thread.current[:diagnostic_frame]
      Thread.current[:diagnostic_frame] = nil

      return nil unless payload.is_a?(Hash) && payload["episode_id"] == episode_id.to_s

      payload["frame"]
    end

    def self.keep!(episode)
      ReferenceWarning.keep!(episode)
      return nil unless episode.respond_to?(:frame=)

      frame = take!(episode.episode_id)
      return nil unless frame

      episode.frame = frame
      frame
    end

    def self.attach_entry(chunks, episode, downloader: nil)
      list = Array(chunks)


      episode = episode.is_a?(ActiveEpisode) ? episode : ActiveEpisode.parse(episode)
      return list if episode.nil? || episode.blank?

      entry = episode.frame.is_a?(Hash) ? episode.frame["entry"] : nil
      return list unless entry.is_a?(Hash) && entry["uri"].present?
      return list if list.any? { |chunk| chunk_uri(chunk) == entry["uri"] }
      return list if episode.instance_variable_get(:@frame_entry_read)

      episode.instance_variable_set(:@frame_entry_read, true)
      key = s3_key(entry["uri"])
      return list if key.blank?

      reader = downloader || method(:read_object)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      body = reader.call(key)
      @last_s3_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      return list if body.nil?

      text = body.to_s.dup
      text.force_encoding(Encoding::UTF_8)
      return list unless text.valid_encoding?

      list + [ {
        content: text,
        location_uri: entry["uri"],
        metadata: { "page_number" => entry["page"], "canonical_name" => File.basename(key) }
      } ]
    end

    def self.read_object(key)
      S3DocumentsService.new.download(key)
    rescue StandardError
      nil
    end

    def self.last_s3_ms
      @last_s3_ms
    end

    def self.prompt_block(episode)
      frame = episode.respond_to?(:frame) ? episode.frame : nil
      return nil if frame.blank?

      "Marco:\n#{JSON.generate(frame)}"
    end

    def self.number_chunk?(episode, chunk)
      frame = episode.respond_to?(:frame) ? episode.frame : nil
      uri = chunk_uri(chunk)
      entry = frame.is_a?(Hash) ? frame["entry"] : nil
      return uri.present? && uri == entry["uri"].to_s if entry.is_a?(Hash)

      cands = frame.is_a?(Hash) ? frame["cands"] : nil
      return cands.any? { |row| row.is_a?(Hash) && row["uri"].to_s == uri } if cands.is_a?(Array) && cands.any?

      true
    end

    def self.with_line_numbers(body)
      lines(body).each_with_index.map { |line, index| "#{index} #{collapse(line)}" }.join("\n")
    end

    def self.reference_notice(episode, chunks)
      return nil unless episode.respond_to?(:frame)

      entry = episode.frame.is_a?(Hash) ? episode.frame["entry"] : nil
      return nil unless entry.is_a?(Hash) && entry["ref"] == true

      chunk = find_chunk(chunks, entry)
      name = chunk && canonical_name(chunk)
      page = entry["page"]
      head = [ name.presence, ("página #{page}" if page) ].compact.join(", ")
      boundary = ReferenceWarning.notice(episode: episode, chunks: chunks)
      return nil if boundary.nil?

      [ head.presence, boundary ].compact.join(". ")
    end

    def self.stored_span(episode, sources, branch)
      return nil unless episode.respond_to?(:frame) && branch.is_a?(Hash)

      entry = episode.frame.is_a?(Hash) ? episode.frame["entry"] : nil
      return nil unless entry.is_a?(Hash)

      chunk = find_chunk(sources, entry)
      return nil unless chunk

      line = lines(chunk_body(chunk))[branch["line"].to_i]
      return nil unless line

      collapsed = collapse(line)
      start = branch["start"].to_i
      length = branch["len"].to_i
      return nil if start.negative? || length <= 0 || (start + length) > collapsed.length

      collapsed[start, length]
    end

    def self.lines(body)
      narrative = DocumentIdentityScope.omit_terminal_evidence_records(body.to_s)
      narrative.lines.map(&:strip).reject(&:empty?)
    end

    def self.collapse(text)
      out = +""
      pending = false
      text.to_s.each_char do |char|
        if space_char?(char)
          pending = true unless out.empty?
        else
          out << " " if pending
          pending = false
          out << char
        end
      end
      out
    end

    def self.equipment_known?(episode)
      return false unless episode.respond_to?(:fact)

      IDENTITY_SLOTS.any? { |key| episode.fact(key)&.dig("status") == "known" }
    end

    def self.rejections
      @rejections ||= Hash.new(0)
    end

    def self.reset_rejections!
      @rejections = Hash.new(0)
      @last_s3_ms = nil
    end

    def self.note(reason)
      rejections[reason] += 1
      return unless defined?(ValidationCapture) && ValidationCapture.active?

      ValidationCapture.record("diagnostic_frame", "result" => "rejected", "reason" => reason)
    end

    def self.extract_marco(text)
      start = text.index(OPEN_TAG)
      return [ strip_unwrapped_commands(text), nil ] unless start

      finish = text.index(CLOSE_TAG, start + OPEN_TAG.length)
      unless finish
        note("row_index")
        return [ strip_unwrapped_commands(delete_token(text, OPEN_TAG)), nil ]
      end

      inner = text[(start + OPEN_TAG.length)...finish]
      rest = text[0...start] + text[(finish + CLOSE_TAG.length)..]
      if rest.include?(OPEN_TAG)
        note("row_index")
        return [ delete_token(delete_token(rest, OPEN_TAG), CLOSE_TAG), nil ]
      end
      [ rest, inner ]
    end

    def self.strip_unwrapped_commands(text)
      text.split("\n\n").reject do |paragraph|
        rows = paragraph.lines.map(&:strip).compact_blank - %w[marco Marco: /marco]
        rows.any? && rows.all? do |row|
          case (words = row.split).first
          when "cand"
            words.size == 3 && words.drop(1).all? { |word| Integer(word, exception: false) }
          when "fijar"
            words.size == 5 && words[1..2].all? { |word| integer(word) } && %w[evidencia obs identidad].include?(words[3])
          when "stage"
            words.size == 2 && STAGES.include?(words.last)
          else
            false
          end
        end
      end.join("\n\n")
    end

    def self.parse_lines(inner)
      rows = inner.to_s.lines.map(&:strip)
      commands = []
      index = 0
      while index < rows.length
        line = rows[index]
        index += 1
        next if line.empty?

        words = collapse(line).split(" ")
        case words[0]
        when "cand"
          return nil unless words.length >= 3

          commands << [ :cand, words[1], words[2] ]
        when "fijar"
          return nil unless words.length >= 5 && %w[evidencia obs identidad].include?(words[3])

          commands << [ :fijar, words[1], words[2], words[3], words[4] ]
        when "rama"
          return nil unless words.length == 5 && STATUSES.include?(words[2]) && %w[evidencia obs].include?(words[3])

          span = rows[index].to_s.strip
          index += 1
          return nil if span.empty?

          commands << [ :rama, words[1], words[2], words[3], words[4], span ]
        when "stage"
          return nil unless words.length == 2 && STAGES.include?(words[1])

          commands << [ :stage, words[1] ]
        else
          next
        end
      end
      commands
    end

    def self.build(episode, commands, chunks, diagnosis, correlation_id)
      frame = coerce(episode.frame) || {}
      known = equipment_known?(episode)
      frame["equip"] = if known
        frame["equip"] == "guidance" ? "guidance" : "known"
      else
        "unknown"
      end
      frame["stage"] ||= "identificacion"
      proposed = []
      fijar = nil
      commands.each do |command|
        case command[0]
        when :cand
          proposed << command
        when :fijar
          fijar = command
        when :stage
          if command[1] == "comprobacion" && !diagnosis&.cleared_in_test?
            note("stage_without_evidence")
          else
            frame["stage"] = command[1]
          end
        end
      end

      if proposed.size > MAX_CANDIDATES
        note("row_index")
        return nil
      end

      cands = proposed.filter_map { |_, source, row| resolve_triple(chunks, source, row) }
      if cands.length != proposed.length
        note("row_index")
        return nil
      end
      if cands.any? && known && cands.all? { |triple| reference_only?(find_uri(chunks, triple["uri"])) }
        frame["equip"] = "guidance"
        frame.delete("cands")
      elsif cands.any? && frame["entry"].nil?
        frame["cands"] = cands
      end

      if fijar
        triple = resolve_triple(chunks, fijar[1], fijar[2])
        unless triple
          note("row_index")
          return nil
        end
        unless backed?(episode, fijar[3], fijar[4], correlation_id)
          note("observation_index")
          return nil
        end
        chunk = find_uri(chunks, triple["uri"])
        pool = cands.presence || Array(frame["cands"])
        pool = [ triple ] if pool.empty?
        if known && reference_only?(chunk)
          note("other_equipment")
          frame["equip"] = "guidance"
          frame.delete("entry")
          frame.delete("cands")
        elsif !known && pool.size > 1
          note("equipment_unknown")
          frame["cands"] = pool
          frame.delete("entry")
        else
          triple["ref"] = true unless known
          frame["entry"] = triple
          frame.delete("cands")
          frame["equip"] = "guidance" if known && frame["equip"] == "guidance"
          frame["equip"] = "unknown" unless known
        end
      end

      pack(frame)
    end

    def self.backed?(episode, kind, raw, correlation_id)
      return equipment_known?(episode) && IDENTITY_SLOTS.include?(raw) && episode.fact(raw)&.dig("status") == "known" if kind == "identidad"

      !resolve_observation(episode, kind, raw, correlation_id).nil?
    end

    def self.resolve_observation(episode, kind, raw, correlation_id)
      number = integer(raw)
      return nil if number.nil?

      if kind == "obs"
        return nil if number.negative?

        return number if episode.observations[number].is_a?(Hash)
        return nil
      end
      return nil unless number.positive?

      listed = NextStep.indexed_evidence(episode, correlation_id)
      text = listed[number - 1]
      if text
        found = episode.observations.index { |row| row["text"] == text }
        return found if found

        return :cited
      end

      nil
    end

    def self.resolve_triple(chunks, source_raw, row_raw)
      source_no = integer(source_raw)
      row_no = integer(row_raw)
      return nil if source_no.nil? || row_no.nil? || source_no <= 0 || row_no.negative?

      chunk = chunk_numbered(chunks, source_no)
      return nil unless chunk

      return nil if lines(chunk_body(chunk))[row_no].nil?

      uri = chunk_uri(chunk)
      page = page_of(chunk)
      return nil if uri.blank? || page.nil?

      { "uri" => uri, "page" => page, "row" => row_no }
    end

    def self.locate_span(line, proposed)
      span = collapse(proposed)
      return nil if span.empty? || span.length > SPAN_MAX

      start = collapse(line).index(span)
      return nil unless start

      { "start" => start, "len" => span.length }
    end

    def self.chunk_numbered(chunks, number)
      Array(chunks).each_with_index do |chunk, index|
        next if CompanionCaseRecord.gap?(chunk)
        return chunk if CompanionCaseRecord.number_of(chunk, index) == number
      end
      nil
    end

    def self.find_chunk(sources, entry)
      uri = entry["uri"].to_s
      found = Array(sources).find { |chunk| chunk_uri(chunk) == uri && uri.present? }
      return found if found

      page = entry["page"].to_s
      matches = Array(sources).select { |chunk| page_of(chunk).to_s == page && page.present? }
      matches.one? ? matches.first : nil
    end

    def self.find_uri(chunks, uri)
      Array(chunks).find { |chunk| chunk_uri(chunk) == uri.to_s }
    end

    def self.reference_only?(chunk)
      return false unless chunk

      DocumentIdentityScope.reference_only_chunk?(chunk) || chunk[:reference_only] == true || chunk["reference_only"] == true
    end

    def self.chunk_uri(chunk)
      return "" unless chunk.is_a?(Hash)

      (chunk[:location_uri] || chunk["location_uri"]).to_s
    end

    def self.chunk_body(chunk)
      return "" unless chunk.is_a?(Hash)

      (chunk[:content] || chunk["content"]).to_s
    end

    def self.page_of(chunk)
      return nil unless chunk.is_a?(Hash)

      meta = metadata(chunk)
      page = meta["page_number"]
      page = chunk["page"] if page.nil?
      page = chunk[:page] if page.nil?
      integer_page(page)
    end

    def self.metadata(chunk)
      raw = chunk[:metadata] || chunk["metadata"] || {}
      raw.respond_to?(:to_h) ? raw.to_h.stringify_keys : {}
    end

    def self.canonical_name(chunk)
      meta = metadata(chunk)
      meta["canonical_name"].presence || meta["original_filename"].presence
    end

    def self.integer_page(value)
      number = integer(value)
      return number if number

      text = value.to_s
      return nil if text.empty?

      whole = text
      dot = whole.index(".")
      whole = whole[0...dot] if dot
      integer(whole)
    end

    def self.integer(value)
      return value if value.is_a?(Integer)
      return nil unless value.is_a?(String) && !value.empty?

      sign = 1
      digits = value
      if digits.start_with?("-")
        sign = -1
        digits = digits[1..]
      end
      return nil if digits.empty? || digits.each_char.any? { |char| char < "0" || char > "9" }

      sign * digits.to_i
    end

    def self.s3_key(uri)
      text = uri.to_s
      prefix = "s3://"
      return nil unless text.start_with?(prefix)

      rest = text[prefix.length..]
      slash = rest.index("/")
      return nil unless slash

      rest[(slash + 1)..]
    end

    def self.triple(raw)
      return nil unless raw.is_a?(Hash)

      uri = raw["uri"].to_s
      page = integer_page(raw["page"])
      row = integer(raw["row"].is_a?(Integer) ? raw["row"].to_s : raw["row"])
      row = raw["row"] if raw["row"].is_a?(Integer)
      return nil if uri.empty? || page.nil? || !row.is_a?(Integer) || row.negative?

      { "uri" => uri, "page" => page, "row" => row }
    end

    def self.branch_row(raw)
      return nil unless raw.is_a?(Hash)

      line = raw["line"]
      start = raw["start"]
      length = raw["len"]
      status = raw["status"].to_s
      obs = raw["obs"]
      return nil unless line.is_a?(Integer) && start.is_a?(Integer) && length.is_a?(Integer)
      return nil if line.negative? || start.negative? || length <= 0 || length > SPAN_MAX
      return nil unless STATUSES.include?(status) && obs.is_a?(Integer) && obs >= 0

      { "line" => line, "start" => start, "len" => length, "status" => status, "obs" => obs }
    end

    def self.pack(frame)
      return nil unless frame.is_a?(Hash)

      out = {}
      out["equip"] = frame["equip"] if EQUIPS.include?(frame["equip"])
      out["stage"] = frame["stage"] if STAGES.include?(frame["stage"])
      if frame["entry"].is_a?(Hash)
        entry = frame["entry"].dup
        entry.delete("ref") unless entry["ref"] == true
        out["entry"] = entry
      elsif frame["cands"].is_a?(Array) && frame["cands"].any?
        out["cands"] = frame["cands"]
      end
      out["branches"] = frame["branches"] if frame["branches"].is_a?(Array) && frame["branches"].any?
      out.presence
    end

    def self.delete_token(text, token)
      out = +""
      rest = text.to_s
      while (at = rest.index(token))
        out << rest[0...at]
        rest = rest[(at + token.length)..]
      end
      out << rest
    end

    def self.space_char?(char)
      char == " " || char == "\n" || char == "\t" || char == "\r" || char == "\f" || char == "\u00A0"
    end
    private_class_method :pin_and_body, :pin_cited_entry!, :cite_entry, :install_entry, :cited_numbers,
      :extract_marco, :strip_unwrapped_commands, :parse_lines, :build, :backed?, :resolve_observation, :resolve_triple,
      :locate_span, :chunk_numbered, :find_uri, :reference_only?, :chunk_uri, :chunk_body, :page_of, :metadata,
      :canonical_name, :integer_page, :integer, :s3_key, :triple, :branch_row, :pack, :delete_token, :space_char?,
      :note
  end
end
