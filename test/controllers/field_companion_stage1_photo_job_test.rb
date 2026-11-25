# frozen_string_literal: true

require "test_helper"
require "support/numbered_interpreter_fixture"
require "ostruct"

module Stage1Live
  NO_RUN = true unless const_defined?(:NO_RUN)
end
load Rails.root.join("script/field_companion/run_stage1_live.rb") unless Stage1Live.respond_to?(:judge, true)

# Stage 1, offline. The photo job runs through vision, retrieval and the
# direct generator with scripted providers. After reload, the pending is the
# one a text turn stores for the same question and the same published answer.
# Call counts are taken from those doubles, with FIELD_CHECK_OUTCOME off and on.
class FieldCompanionStage1PhotoJobTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  MANUAL_KEY = "bulk_uploads/3/2026-08-20/THYSSEN (Manual de Maniobra Universal con MCINV4).pdf"
  MANUAL_NAME = "THYSSEN (Manual de Maniobra Universal con MCINV4)"
  QUESTION = "Estoy con un Thyssen FDN Universal con MCINV4. El ascensor quedó detenido y el display marca EA"
  QUOTE = "Ponto para ligar sinal do contato de engate do trinco, confirmando portas de pavimento fechada"
  ANSWER = "La fuente indica «#{QUOTE}» [p9].\n\n¿El trinco engancha con la puerta cerrada?"
  TOOL = {
    "move" => "report",
    "assertions" => [
      { "span" => "Thyssen", "act" => "assert", "slot_hint" => "manufacturer" },
      { "span" => "FDN Universal", "act" => "assert", "slot_hint" => "model" },
      { "span" => "MCINV4", "act" => "assert", "slot_hint" => "controller" },
      { "span" => "EA", "act" => "assert", "slot_hint" => "fault_code" }
    ],
    "observations" => [ "El ascensor quedó detenido", "el display marca EA" ],
    "pending_resolution" => nil,
    "clarification_target" => nil
  }.freeze
  VISION = {
    "canonical_component" => "Panel", "manufacturer" => "UNKNOWN", "model" => "UNKNOWN",
    "subsystem" => "CONTROLLER_LOGIC", "condition" => "GOOD", "visible_text" => [ "P1" ],
    "summary" => "Se ve el panel.", "relevance_to_goal" => "relevant", "target_visible" => true,
    "aliases" => [], "documented_functions" => [], "anti_hallucination_notes" => ""
  }.freeze

  setup do
    @user = users(:one)
    @previous_account = @user.account
    @account = accounts(:pilot)
    host! "piloto.danebo.ai"
    @user.update!(account: @account)
    sign_in @user
    @env = %w[
      HAIKU_QUERY_ANALYSIS_MODE FIELD_COMPANION_EPISODE_ENABLED FIELD_COMPANION_TURN_ENABLED
      RAG_COMPANION_TURN DOCUMENT_IDENTITY_SCOPE_ENABLED RAG_EPISODE_SCOPE_ENABLED
      BEDROCK_KNOWLEDGE_BASE_ID RAG_COMPANION_GENERATION BEDROCK_INFERENCE ANTHROPIC_API_KEY
      SHOW_RAG_SOURCES FIELD_CHECK_OUTCOME
    ].index_with { |key| ENV[key] }
    %w[
      HAIKU_QUERY_ANALYSIS_MODE FIELD_COMPANION_EPISODE_ENABLED FIELD_COMPANION_TURN_ENABLED
      RAG_COMPANION_TURN DOCUMENT_IDENTITY_SCOPE_ENABLED RAG_EPISODE_SCOPE_ENABLED
      RAG_COMPANION_GENERATION
    ].each { |key| ENV.delete(key) }
    ENV["ANTHROPIC_API_KEY"] = "offline-replay"
    ENV["SHOW_RAG_SOURCES"] = "true"
    ENV["BEDROCK_KNOWLEDGE_BASE_ID"] = "Y7RZWMFJSR"
    ENV["BEDROCK_INFERENCE"] = "blocked"
  end

  teardown do
    @env&.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    @user&.update!(account: @previous_account) if @previous_account
  end

  test "the diagnostic contract follows the original Thyssen B messages through a reloaded photo case" do
    run_diagnostic_thyssen
  end

  test "case 118 photo republishes the contact question and T5 settles that same part" do
    run_diagnostic_thyssen(photo_continuation: true)
  end

  test "case 119 retires the superseded opening check and settles the photo check from current evidence" do
    capture = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/thyssen_b_case119_inputs.json").read)
    run_diagnostic_thyssen(photo_continuation: true, capture: capture, visual: f3_trace.fetch("thyssen-t4"))
  end

  def run_diagnostic_thyssen(photo_continuation: false, capture: nil, visual: nil)
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    chunks = JSON.parse(Rails.root.join("test/fixtures/field_companion/thyssen_ea_t4/chunks.json").read).fetch("rows")
    rows = [ chunks.find { |row| row["page"] == 24 }, chunks.find { |row| row["page"] == 9 } ]
    photo_bytes = Stage1Live::THYSSEN_PHOTO.binread
    assert_equal Stage1Live::THYSSEN_PHOTO_SHA, Digest::SHA256.hexdigest(photo_bytes)
    kase = nil
    previous = nil
    prior_episode = nil
    prior_summary = nil

    Stage1Live::THYSSEN_B.zip(diagnostic_thyssen_steps).each.with_index(1) do |(message, (diagnosis, quote, draft)), number|
      if capture && number == 1
        draft = draft.sub("¿Qué observaste en el trinco de esa puerta?", capture.fetch("t1_question"))
      elsif capture && number == 2
        quote = capture.fetch("t2_interpreter").fetch("part_replies").sole.fetch("quote")
        part = previous.fetch("parts").sole.fetch("id")
        draft = draft.sub(/Una vez corregido.*?\?/, capture.fetch("t2_question"))
        draft = draft.sub('accion="nueva"', %(accion="nueva" aplaza="#{previous.fetch('id')}.#{part}" evidencia="1" motivo="La observación orienta la siguiente comprobación."))
      elsif photo_continuation && number == 3
        draft = draft.sub("¿Qué observaste sobre la confirmación eléctrica del cierre?", "¿El contacto de enganche quedó cerrado o abierto según lo que observaste?")
      elsif photo_continuation && number == 4
        quote = nil
        draft = draft.sub('accion="nueva"', 'accion="repetir"')
      end
      quote = "no cerraba eléctricamente" if capture && number == 5
      tool = if capture && number == 2
        capture.fetch("t2_interpreter")
      else
        diagnostic_thyssen_tool(message, number, diagnosis, quote, previous)
      end
      photo_trace = visual if number == 4
      retrieved_rows = rows
      if photo_trace
        captured_draft = photo_trace.fetch("draft")
        visual_sentence = captured_draft.split("\n\n").second.split(". ").first
        draft = captured_draft.sub("#{visual_sentence}.", "#{visual_sentence} [F].").sub("[4]", "[p9]").sub("[5]", "[p10]")
        retrieved_rows = [ *rows, chunks.find { |row| row["page"] == 10 } ]
      end
      cassette = Cassette.new(retrieved_rows, @account.id, manual.canonical_uri, answer: draft, tool: tool,
        vision: photo_trace ? trace_reading(photo_trace) : VISION)
      result = with_providers(cassette, image: photo_bytes) do
        if number == 4
          run_photo(manual, cassette, question: message, case_id: kase.id, image: photo_bytes)
        else
          run_text(manual, cassette, question: message, case_id: kase&.id)
        end
      end
      assert_equal "completed", result[:status], "T#{number}: #{result.inspect}"
      assert_equal 1, result[:calls].fetch("interpreter"), "T#{number}"
      assert_not cassette.interpreter_inputs.sole.key?("repair")
      assert_equal 1, result[:calls].fetch("generator")
      assert_equal 1536, cassette.interpreter_payload.fetch(:max_tokens)
      assert_includes cassette.interpreter_payload.fetch(:tools).sole.dig(:input_schema, :required), "symptom"
      kase = FieldCase.find(result[:body].fetch("field_case_id"))
      episode = Rag::ActiveEpisode.parse(kase.technical_state)
      turn = kase.field_turns.find_by!(sequence: number)
      published = turn.response.fetch("published_text")
      if photo_trace
        assert_includes published, "#{visual_sentence}."
        assert_includes visual_segments(turn), "#{visual_sentence}."
        assert_includes cassette.generator_prompt, Rag::CompanionDirectAnswer::PHOTO_PROVENANCE_INSTRUCTION
        assert_not_includes turn.response.to_json, "[F]"
        assert_not_includes turn.prompt_reply, "[F]"
      end
      if capture && number == 2
        replies = episode.replies.select { |row| row["cid"] == turn.correlation_id }
        assert_equal %w[partial deferred], replies.pluck("state")
        assert_equal "technician", replies.last.fetch("src")
        assert_equal [ previous["id"] ], replies.pluck("q").uniq
        assert_equal [ replies.first["id"] ], replies.last["of"]
        assert_includes published, capture.fetch("t2_question")
        assert_not_equal previous["id"], episode.pending_question["id"]
      elsif quote
        reply = episode.replies.find { |row| row["cid"] == turn.correlation_id }
        assert reply, "T#{number}: no se asentó #{quote.inspect}"
        assert_equal [ previous["id"], previous.fetch("parts").sole["id"], "complete" ], reply.values_at("q", "p", "state")
        cited = Rag::AnswerContract.reply_slice(reply, message)
        assert_includes cited, quote
        assert_includes message, cited
      end
      if number < 5
        if photo_continuation && number == 4
          assert_equal previous["id"], episode.pending_question["id"]
          assert_equal turn.correlation_id, episode.pending_question["asked_cid"]
        end
        previous = episode.pending_question
        assert_equal "diagnostic", previous&.dig("purpose"), "T#{number}: #{published}"
        assert_equal previous["question"], Rag::PendingQuestion.from_publication(published, locale: :es)&.dig("question")
      else
        assert_nil episode.pending_question
        assert_includes published, "la maniobra se completa"
        assert_includes published, "EA desapareció"
        assert_includes published, "+110 Vcc"
        assert_no_match(/\?/, published)
        assert episode.observations.any? { |row| row["text"].include?("desalineado") }
        photo = kase.field_turns.find_by!(sequence: 4)
        assert_equal Stage1Live::THYSSEN_PHOTO_SHA, photo.attachment.fetch("sha256")
        assert episode.observations.any? { |row| row["correlation_id"] == photo.correlation_id && row["text"].include?("0 Vcc") }
      end
      assert_includes cassette.retrieval_queries.join(" "), diagnosis.fetch("search") if number == 3
      assert_includes published, "0 Vcc" if number == 4
      assert_includes published, "+110 Vcc" if number == 4
      if capture
        Dir.mktmpdir do |directory|
          label = "Thyssen T#{number}"
          summary = Stage1Live.send(:summarize, kase, turn.correlation_id, kase.document_focus, Pathname(directory), label)
          summary["pending_before"] = prior_episode&.pending_question
          verdict = Stage1Live.send(:judge, label, prior_episode, summary, previous: prior_summary)
          assert verdict["accepted"], verdict.inspect
          prior_summary = summary
          prior_episode = episode
        end
      end
    end
  end

  test "a generator copying the offered opening publishes and records a two-turn check" do
    with_check_outcome_flag("true") do
      manual = KbDocument.create!(account: @account, s3_key: "bulk_uploads/3/estado.pdf", display_name: "Estado", aliases: [])
      row = { "page" => 1, "chunk" => "estado", "content" => "AX1 indica el estado del mecanismo." }
      turn_one = "El mecanismo se detiene y AX1 vibra."
      turn_two = "AX1 quedó cerrado."
      tool = { "move" => "report", "assertions" => [], "observations" => [], "pending_resolution" => nil,
        "clarification_target" => nil }
      reply = lambda do |request|
        numbered = NumberedInterpreterFixture.adapt(tool, request)
        part = request.dig("work_context", "open_checks").sole
        assert_equal "p1", part.fetch("part_id")
        numbered.merge("move" => "answer_pending",
          "replies" => [ { "part_id" => "p1", "state" => "complete", "spans" => [ 0 ], "missing" => [] } ])
      end
      cassette = OpeningTagCassette.new(row, @account.id, manual.canonical_uri, tool: [ tool, reply ])
      first = nil
      events = Rag::ValidationCapture.capture do
        first = with_providers(cassette) { run_text(manual, cassette, question: turn_one) }
      end
      assert_equal "completed", first.fetch(:status)
      proposal = events.find { |event| event["kind"] == "companion_followup" && event["action"] }
      assert_equal [ true, nil, "new" ], proposal.values_at("accepted", "reason", "action"), proposal.inspect
      case_id = first.fetch(:body).fetch("field_case_id")
      kase = FieldCase.find(case_id)
      published = kase.field_turns.sole.prompt_reply
      question = "¿Qué estado muestra AX1?"
      assert_equal 1, published.scan(question).size
      assert_equal Rag::PendingQuestion.question_in(published), first.fetch(:pending).fetch("question")
      assert_equal [ "q1", question ], first.fetch(:pending).values_at("id", "question")

      second = with_providers(cassette) { run_text(manual, cassette, question: turn_two, case_id: case_id) }
      assert_equal "completed", second.fetch(:status)
      assert_equal 1, second.fetch(:calls).fetch("interpreter")
      stored = kase.reload.technical_state.fetch("replies").find { |entry| entry["q"] == "q1" && entry["p"] == "p1" }
      assert_equal "complete", stored.fetch("state")
      assert_equal turn_two, Rag::AnswerContract.reply_slice(stored, turn_two)
    end
  end

  test "the capture reports each completed retrieve, rerank and generator duration" do
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    rows = [ photo_manual_row(24), photo_manual_row(9) ]
    cassette = Cassette.new(rows, @account.id, manual.canonical_uri)
    def cassette.rerank(payload)
      super
      results = payload.fetch(:sources).each_index.map do |index|
        OpenStruct.new(index: index, relevance_score: 1.0)
      end
      Struct.new(:results, :next_token).new(results, nil)
    end
    result = nil
    events = Rag::ValidationCapture.capture do
      result = with_providers(cassette) { run_text(manual, cassette) }
    end

    assert_equal "completed", result.fetch(:status)
    retrieves = events.select { |row| row["kind"] == "retrieve_result" }
    reranks = events.select { |row| row["kind"] == "companion_rerank" && row["api_called"] }
    generators = events.select { |row| row["kind"] == "companion_direct" }
    assert_equal result[:calls].fetch("retrieve"), retrieves.size
    assert_equal 1, result[:calls].fetch("rerank")
    assert_equal [ "applied" ], reranks.pluck("result")
    assert_equal 1, generators.size
    (retrieves + reranks + generators).each do |row|
      latency = row.fetch("latency_ms")
      assert_kind_of Integer, latency
      assert_operator latency, :>=, 0
    end
  end

  test "a text follow-up retrieves the interpreter search and the open check, then reranks by the message" do
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    rows = [ photo_manual_row(24), photo_manual_row(9) ]
    opening_message = "El mecanismo se detiene durante el cierre."
    message = "Todavía se detiene al cerrar."
    search = "interrupción del recorrido de cierre"
    opening_tool = TOOL.merge("assertions" => [], "observations" => [ opening_message ])
    tool = opening_tool.merge("move" => "follow_up", "observations" => [ message ],
      "diagnosis" => { "status" => "undetermined", "search" => search })

    [ "true", "false" ].each do |flag|
      with_check_outcome_flag(flag) do
        opening = Cassette.new(rows, @account.id, manual.canonical_uri, tool: opening_tool)
        first = with_providers(opening) { run_text(manual, opening, question: opening_message) }
        assert_equal "completed", first.fetch(:status)
        open_check = first.fetch(:pending).fetch("question")
        kase_id = first.fetch(:body).fetch("field_case_id")

        cassette = Cassette.new(rows, @account.id, manual.canonical_uri, tool: tool)
        result = with_providers(cassette) { run_text(manual, cassette, question: message, case_id: kase_id) }

        assert_equal "completed", result.fetch(:status)
        assert_equal [ message ], cassette.rerank_queries
        assert_equal 1, result.fetch(:calls).fetch("interpreter")
        assert_equal 1, result.fetch(:calls).fetch("generator")
        if flag == "true"
          assert_equal 1, result.fetch(:calls).fetch("retrieve")
          assert_equal [ [ search, open_check ].join("\n") ], cassette.retrieval_queries

          fallback = Cassette.new(rows, @account.id, manual.canonical_uri, tool: tool.except("diagnosis"))
          result = with_providers(fallback) { run_text(manual, fallback, question: message, case_id: kase_id) }
          assert_equal "completed", result.fetch(:status)
          composed, check = fallback.retrieval_queries.sole.split("\n", 2)
          assert_includes composed, message
          assert_equal open_check, check
        else
          assert_equal 2, result.fetch(:calls).fetch("retrieve")
          assert_includes cassette.retrieval_queries.first, opening_message
          assert_equal message, cassette.retrieval_queries.last
        end
      end
    end
  end

  test "a documented text turn that settles its check retrieves by search and reranks by the message" do
    with_check_outcome_flag("true") do
      manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
      rows = [ photo_manual_row(24), photo_manual_row(9) ]
      opening = Cassette.new(rows, @account.id, manual.canonical_uri)
      first = with_providers(opening) { run_text(manual, opening) }
      assert_equal "completed", first.fetch(:status)
      kase = FieldCase.find(first.fetch(:body).fetch("field_case_id"))
      episode = Rag::ActiveEpisode.parse(kase.technical_state)
      episode.write_fact!("manufacturer", status: "known", value: "Thyssen", source: "user",
        correlation_id: kase.field_turns.sole.correlation_id, at: Time.current.iso8601)
      kase.update!(technical_state: kase.technical_state.merge(episode.to_h))
      pending = first.fetch(:pending)
      message = "El trinco engancha, pero la puerta se detiene."
      search = "interrupción del recorrido de cierre"
      tool = TOOL.merge("move" => "answer_pending", "assertions" => [], "observations" => [],
        "diagnosis" => { "status" => "undetermined", "search" => search },
        "part_replies" => [ { "question_id" => pending.fetch("id"), "part_id" => pending.fetch("parts").sole.fetch("id"),
          "state" => "complete", "quote" => "El trinco engancha" } ])
      cassette = Cassette.new(rows, @account.id, manual.canonical_uri, tool: tool)
      result = nil
      events = Rag::ValidationCapture.capture do
        result = with_providers(cassette) { run_text(manual, cassette, question: message, case_id: kase.id) }
      end

      assert_equal "completed", result.fetch(:status)
      assert events.any? { |event| event["kind"] == "retrieval_policy" && event["status"] == "scoped" }
      assert_equal [ search ], cassette.retrieval_queries
      assert_equal [ message ], cassette.rerank_queries
    end
  end

  test "the photo job stores the same pending as the text turn and the flag adds no calls" do
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    row = JSON.parse(Rails.root.join("test/fixtures/field_companion/thyssen_ea_t4/chunks.json").read)
      .fetch("rows").find { |item| item["page"] == 9 }
    counts = {}

    [ "false", "true" ].each do |flag|
      ENV["FIELD_CHECK_OUTCOME"] = flag
      label = flag == "true" ? "on" : "off"
      cassette = Cassette.new(row, @account.id, manual.canonical_uri)
      with_providers(cassette) do
        counts[label] = {
          "text" => run_text(manual, cassette),
          "photo" => run_photo(manual, cassette)
        }
      end
      next unless flag == "true"

      assert_includes cassette.retrieval_queries.last, QUESTION
      assert_includes cassette.generator_prompt, QUOTE
      assert_equal 1, cassette.generator_prompt.scan(/Photo Evidence/).length
      assert_includes cassette.generator_prompt, "Se ve el panel."
      case_id = counts[label]["photo"][:body].fetch("field_case_id")
      photo_turn = FieldCase.find(case_id).field_turns.sole
      assert_includes cassette.generator_prompt, photo_turn.correlation_id
    end

    %w[off on].each do |label|
      text = counts[label].fetch("text")
      photo = counts[label].fetch("photo")
      assert_equal "completed", text[:status], text.inspect
      assert_equal "completed", photo[:status], photo.inspect
      assert_equal({ "interpreter" => 1, "retrieve" => 1, "generator" => 1 }, text[:calls])
      assert_equal 1, photo[:calls].fetch("vision")
      assert_equal 1, photo[:calls].fetch("interpreter")
      assert_equal 1, photo[:calls].fetch("generator")
      assert_equal(label == "on" ? 1 : 2, photo[:calls].fetch("retrieve"), photo[:calls].inspect)
    end
    assert_equal counts["off"]["text"][:calls], counts["on"]["text"][:calls]

    # Flag on: PhotoTurn#publish and the text writer both persist from_publication.
    photo_on = comparable(counts["on"]["photo"][:pending])
    text_on = comparable(counts["on"]["text"][:pending])
    assert_equal text_on, photo_on, "flag on photo=#{counts['on']['photo'][:pending].inspect}"
    assert_equal "¿El trinco engancha con la puerta cerrada?", text_on["question"]
    assert_equal [], text_on["targets"]

    # Flag off stays on the previous writers. capture_pending! invents a target
    # for the text turn. install_published_pending! does not run, so the photo
    # reloads with no pending.
    assert_nil counts["off"]["photo"][:pending]
    assert_equal "¿El trinco engancha con la puerta cerrada?", comparable(counts["off"]["text"][:pending])["question"]
    assert_equal [ "¿El trinco engancha con la puerta cerrada?" ], comparable(counts["off"]["text"][:pending])["targets"].pluck("item")
  end

  test "a photo without a question publishes and retains the open check without generator calls" do
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    cassette = Cassette.new(photo_manual_row, @account.id, manual.canonical_uri)
    text = with_providers(cassette) { run_text(manual, cassette) }
    kase = FieldCase.find(text.fetch(:body).fetch("field_case_id"))
    photo = with_providers(cassette) { run_photo(manual, cassette, question: "", case_id: kase.id) }

    assert_equal "completed", photo[:status]
    assert_equal({ "vision" => 1 }, photo[:calls])
    assert_equal text[:pending].values_at("id", "parts"), photo[:pending].values_at("id", "parts")
    assert_equal Rag::PendingQuestion.question_in(photo[:answer]), photo[:pending].fetch("question")
    turn = kase.field_turns.order(:sequence).last
    assert_equal turn.correlation_id, photo[:pending].fetch("asked_cid")
    assert_empty visual_segments(turn)
  end

  test "captured console and guide keep their own photo evidence across the Otis turns" do
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    fixture = Rails.root.join("test/fixtures/files/field_companion/otis_case29_live_20261120T121417Z.json")
    captures = JSON.parse(fixture.read).fetch("turns")
    readings = photo_readings
    uri = Stage1Live::OTIS.last.last
    source = captures.fetch("t2").fetch("sources").find { |row| row["page"] == 85 }
    manual = KbDocument.create!(account: @account, s3_key: uri, display_name: source.fetch("title"), aliases: [])
    doc = { "content" => source.fetch("text"), "page" => 85, "chunk" => File.basename(source.fetch("uri")) }
    event = "Como referencia, la fila del evento 0102 dice «La puerta no fue capaz de cerrar (perdido DCL,DFC ó DW) dentro del tiempo permitido» [p85]."
    guide = f3_trace.fetch("otis-t3")
    guide_sentence = guide.fetch("draft").split("\n\n").third.split(". ").first
    drafts = [
      "En la foto se lee «COR CR» en la pantalla [F].\n\n¿Qué evento aparece en el historial?",
      "Reportaste el evento 0102. #{event}",
      "#{event}\n\n#{guide_sentence} [F].\n\n¿La hoja llega al cierre o se detiene antes?"
    ]
    kase = nil
    photo_turns = []

    drafts.each.with_index(1) do |draft, number|
      input = captures.fetch("t#{number}")
      tool = input.fetch("tool").except("part_replies")
      reading = number == 3 ? trace_reading(guide) : readings.dig("otis_t#{number}", "reading")
      cassette = Cassette.new(doc, @account.id, manual.canonical_uri, answer: draft, tool: tool, vision: reading, fixture: fixture)
      args = { question: input.fetch("message"), case_id: kase&.id }
      result = with_providers(cassette) do
        if reading
          filename = number == 1 ? "otis-t1-console.jpg" : "otis-t3-guide.jpg"
          image = Rails.root.join("test/fixtures/files/field_companion/otis_case29", filename).binread
          run_photo(manual, cassette, **args, image: image)
        else
          run_text(manual, cassette, **args)
        end
      end
      assert_equal "completed", result[:status]
      kase = FieldCase.find(result[:body].fetch("field_case_id"))
      next unless reading

      turn = kase.field_turns.find_by!(sequence: number)
      photo_turns << turn
      visual = cassette.interpreter_inputs.first.dig("work_context", "active_photo_context")
      assert_equal turn.correlation_id, visual.fetch("correlation_id")
      assert_equal "photo", visual.fetch("source")
      assert_operator visual.fetch("summary").length, :<=, 300
      assert_equal 1, cassette.generator_prompt.scan(/Photo Evidence/).length
      assert_equal 1, result[:calls].fetch("retrieve")
      assert_includes turn.response.dig("render", "visual_summary"), reading.fetch("summary")
      assert_not_empty visual_segments(turn), turn.response.inspect
      assert_includes visual_segments(turn), "#{guide_sentence}." if number == 3
      assert_not_includes turn.response.to_json, "[F]"
      assert_not_includes turn.prompt_reply, "[F]"
    end

    context = FieldCases::TurnContext.build(kase.reload, focus: [])
    console, guide = photo_turns.map { |turn| context.case_photo_context_for(turn.correlation_id) }
    assert console.to_prompt.fetch("visible_text").any? { |line| line.include?("COR CR") }
    assert_includes guide.to_prompt.fetch("summary"), "suciedad acumulada en el fondo"
    assert_equal guide.correlation_id, context.case_photo_context.correlation_id
    episode = Rag::ActiveEpisode.parse(context.active_episode)
    assert_includes Rag::DeclaredUnverified.open_codes(episode), "dcl"
    continuation = Rag::CompanionDirectAnswer.prepare(raw_question: "Se detiene antes", chunks: [], episode:, session: context)
    assert_includes continuation.user, "Turno 4 del técnico"
    assert_not_includes continuation.user, Rag::CompanionDirectAnswer::PHOTO_PROVENANCE_INSTRUCTION
  end

  test "independent Thyssen A photo keeps schematic labels apart from the reported EA" do
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    message = "Estoy revisando un equipo Thyssen Universal con MCINV4. El ascensor quedó detenido y el display marca EA"
    reading = photo_readings.dig("thyssen_schematic", "reading")
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    tool = TOOL.merge("assertions" => TOOL.fetch("assertions").reject { |row| row["span"] == "FDN Universal" })
    cassette = Cassette.new(photo_manual_row(24), @account.id, manual.canonical_uri, tool: tool, vision: reading,
      answer: "Reportaste que el display marca EA. La fuente dice «Falha de sinais» [p24].\n\n" \
              "En la foto se leen los rótulos PV-1 y PV-2 del esquema [F].")
    image = Stage1Live::THYSSEN_PHOTO.binread
    result = nil
    events = Rag::ValidationCapture.capture do
      result = with_providers(cassette, image: image) { run_photo(manual, cassette, question: message, image: image) }
    end

    assert_equal "completed", result[:status]
    kase = FieldCase.find(result[:body].fetch("field_case_id"))
    turn = kase.field_turns.sole
    episode = Rag::ActiveEpisode.parse(kase.technical_state)
    assert_equal [ "EA", "user" ], episode.fact("fault_code").values_at("value", "source")
    assert_includes turn.field_photo.visual_observation.fetch("visible_text"), "PV-1"
    assert_not_includes turn.field_photo.visual_observation.fetch("visible_text"), "EA"
    visual_segments = turn.response.fetch("provenance").select { |row| row["band"] == "VISUAL_OBSERVATION" }
    details = events.select { |event| %w[companion_publication companion_claim_backing companion_reference_filter companion_direct].include?(event["kind"]) }
    assert_equal [ "En la foto se leen los rótulos PV-1 y PV-2 del esquema." ], visual_segments.pluck("text"), [ turn.prompt_reply, details ].inspect
  end

  test "a new photo answers the published part and preserves the cited visual slice on reopen" do
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    question = "¿Qué rótulo aparece junto al indicador?"
    opening = Cassette.new(photo_manual_row, @account.id, manual.canonical_uri,
      tool: TOOL.merge("diagnosis" => { "status" => "undetermined" }),
      answer: "Reportaste que el display marca EA.\n\n<seguimiento accion=\"nueva\" origen=\"terreno\" finalidad=\"diagnostico\">#{question}</seguimiento>")
    first = with_providers(opening) { run_text(manual, opening) }
    kase = FieldCase.find(first[:body].fetch("field_case_id"))
    pending = first.fetch(:pending)
    proposal = TOOL.merge("move" => "answer_pending", "assertions" => [], "observations" => [],
      "diagnosis" => { "status" => "undetermined" },
      "part_replies" => [
        { "question_id" => pending.fetch("id"), "part_id" => pending.fetch("parts").sole.fetch("id"),
          "state" => "complete", "source" => "photo", "quote" => "P1" }
      ])
    reading = VISION.merge("summary" => "Se ve el panel con el indicador encendido.")
    cassette = Cassette.new(photo_manual_row, @account.id, manual.canonical_uri, tool: proposal, vision: reading,
      answer: "En la foto se ve el rótulo P1 en el panel.")
    second = with_providers(cassette) do
      run_photo(manual, cassette, case_id: kase.id, question: "Adjunto la imagen del indicador.")
    end

    assert_equal "completed", second[:status]
    assert_nil second[:pending]
    assert_includes second[:answer], "rótulo P1"
    assert_equal 1, second[:calls].fetch("interpreter")
    assert_equal 1, second[:calls].fetch("generator")
    assert_equal 1, second[:calls].fetch("vision")
    turn = kase.field_turns.find_by!(sequence: 2)
    context = FieldCases::TurnContext.build(kase.reload, focus: [])
    episode = Rag::ActiveEpisode.parse(context.active_episode)
    reply = episode.replies.find { |row| row["cid"] == turn.correlation_id }
    assert_equal [ pending["id"], pending["parts"].sole["id"], "complete", "photo" ], reply.values_at("q", "p", "state", "src")
    assert_equal "P1", Rag::AnswerContract.reconstruct(reply, context)
    assert_empty episode.observations.select { |row| row["text"].include?("P1") }
    outcome = Rag::CheckOutcome.current(episode:, session: context)
    assert_includes outcome.lines.join("\n"), "fotografía #{turn.correlation_id}: «P1»"

    photo_context = context.case_photo_context_for(turn.correlation_id)
    earlier = Rag::ActiveEpisode.parse(kase.field_turns.find_by!(sequence: 1).checkpoint)
    bad_quote = proposal.fetch("part_replies").sole.merge("quote" => "Adjunto la imagen")
    report = Rag::AnswerContract.apply!(earlier, turn: turn.message, correlation_id: turn.correlation_id,
      proposals: [ bad_quote ], contract: true, field: "present", photo_context:)
    assert_equal [ "quote_not_in_photo" ], report.fetch("refused").pluck("reason")
    assert_empty report.fetch("stored")
  end

  test "with sources shown or hidden the photo publishes the decided follow-up once and stores it with its target" do
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    row = JSON.parse(Rails.root.join("test/fixtures/field_companion/thyssen_ea_t4/chunks.json").read)
      .fetch("rows").find { |item| item["page"] == 9 }
    question = "¿El contacto de engate del trinco confirma la puerta de piso cerrada cuando usted la traba?"
    measurement = "¿Qué tensión mide entre RA-53/P28 y RA-94/A- con la puerta trabada?"
    body = "La fuente indica «#{QUOTE}» [p9]."
    ENV["FIELD_CHECK_OUTCOME"] = "true"

    %w[true false].each do |visible|
      ENV["SHOW_RAG_SOURCES"] = visible
      kept = Cassette.new(row, @account.id, manual.canonical_uri,
        answer: "#{body}\n\n<seguimiento accion=\"nueva\" origen=\"manual\" fuente=\"p9\">#{question}</seguimiento>")
      photo = with_providers(kept) { run_photo(manual, kept) }

      assert_equal "completed", photo[:status], photo.inspect
      assert_equal question, photo[:pending]["question"], visible
      assert_equal [ MANUAL_NAME ], photo[:pending]["targets"].pluck("item"), visible
      assert_equal 1, photo[:answer].scan(question).size, photo[:answer]
      assert_equal visible == "true", photo[:answer].match?(/\[\d+\]/), photo[:answer]

      dropped = Cassette.new(row, @account.id, manual.canonical_uri,
        answer: "#{body}\n\n<seguimiento accion=\"nueva\" origen=\"manual\" fuente=\"p9\">#{measurement}</seguimiento>")
      refused = with_providers(dropped) { run_photo(manual, dropped) }

      assert_equal "completed", refused[:status], refused.inspect
      assert_not_includes refused[:answer], measurement
      assert_not_equal measurement, refused[:pending]&.dig("question")
    end
  end

  test "the photo job retains the admitted reading on max_tokens and T5 closes that photo question" do
    ENV["FIELD_CHECK_OUTCOME"] = "true"
    data = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T151623Z.json").read)
    manual = KbDocument.create!(account: @account, s3_key: MANUAL_KEY, display_name: MANUAL_NAME, aliases: [])
    row = JSON.parse(Rails.root.join("test/fixtures/field_companion/thyssen_ea_t4/chunks.json").read)
      .fetch("rows").find { |item| item["page"] == 9 }
    replay = ->(**opts) { Cassette.new(row, @account.id, manual.canonical_uri, **opts) }
    opening = replay.call
    first = with_providers(opening) { run_text(manual, opening) }
    kase = FieldCase.find(first.fetch(:body).fetch("field_case_id"))
    previous = first.fetch(:pending)
    cutoff = data.fetch("t4_truncated_tool").deep_dup
    # Even a plausible complete reply from a truncated payload is unusable.
    cutoff.fetch("part_replies").sole.merge!("question_id" => previous["id"],
      "part_id" => previous.fetch("parts").sole.fetch("id"), "state" => "complete")
    cutoff.fetch("observations") << "Lectura inventada de 99 Vcc"
    contact = data.fetch("t4_question")
    photo_provider = replay.call(tool: cutoff, tool_stop: "max_tokens",
      answer: "El técnico midió 0 Vcc. La fuente indica «#{QUOTE}» [p9].\n\n" \
        "<seguimiento accion=\"nueva\" origen=\"terreno\" aplaza=\"#{previous['id']}.#{previous['parts'].sole['id']}\" " \
        "motivo=\"La lectura dirige la revisión a la señal del contacto [p9].\">#{contact}</seguimiento>")
    photo = with_providers(photo_provider) { run_photo(manual, photo_provider, question: data.fetch("t4_message"), case_id: kase.id) }

    assert_equal "completed", photo[:status], photo.inspect
    assert_equal 2, photo[:calls].fetch("interpreter")
    assert_equal 1, photo[:calls].fetch("generator")
    first_request, repair_request = photo_provider.interpreter_inputs
    assert_not first_request.key?("repair")
    assert_equal [ { "field" => "tool", "reason" => "max_tokens" } ], repair_request.dig("repair", "errors")
    assert_equal contact, photo[:pending].fetch("question")
    assert_equal 1, photo[:answer].scan(contact).size
    state = kase.reload.technical_state
    photo_turn = kase.field_turns.order(:sequence).last
    reading = { "text" => "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-",
                "correlation_id" => photo_turn.correlation_id }
    assert_includes state.fetch("observations"), reading
    assert_equal [ "deferred" ], state.fetch("replies").pluck("state")
    assert_not_includes state.to_json, "99 Vcc"
    assert_not_includes state.fetch("identifiers", []).pluck("value"), "RA-53/P28"

    part = photo.fetch(:pending).fetch("parts").sole.fetch("id")
    closing_tool = data.fetch("t5_tool")
    closing_tool.fetch("part_replies").sole.merge!("question_id" => photo[:pending]["id"], "part_id" => part, "quote" => "no cerraba eléctricamente")
    closing_tool["diagnosis"] = { "status" => "cleared_in_test", "symptom" => "EA desapareció", "test" => "la maniobra se completa" }
    closing = replay.call(tool: closing_tool,
      answer: "El contacto no cerraba eléctricamente y lo ajustó. P28 volvió a +110 Vcc, se completó la maniobra y desapareció EA. La fuente indica «#{QUOTE}» [p9].")
    fifth = with_providers(closing) { run_text(manual, closing, question: data.fetch("t5_message"), case_id: kase.id) }

    assert_equal "completed", fifth[:status]
    assert_nil fifth[:pending]
    after = kase.reload.technical_state
    assert_includes after.fetch("observations"), reading
    assert_equal "complete", after.fetch("replies").find { |reply| reply["p"] == part }.fetch("state")
  end

  private

  def diagnostic_thyssen_steps
    [
      [ { "status" => "undetermined", "objective" => "estado del enganche del trinco" }, nil,
        "Para puerta abierta, la fuente dice «Quando falha de P28 - porta aberta - revisar linha dos trincos» [p24].\n\n<seguimiento accion=\"nueva\" origen=\"terreno\" finalidad=\"diagnostico\">¿Qué observaste en el trinco de esa puerta?</seguimiento>" ],
      [ { "status" => "undetermined", "objective" => "enganche y estado del display después de intervenir" }, "está desalineado y no engancha",
        "Reportaste que el trinco está desalineado y no engancha.\n\n<seguimiento accion=\"nueva\" origen=\"terreno\" finalidad=\"diagnostico\">Una vez corregido el trinco según el procedimiento autorizado de la empresa, ¿cómo quedó el enganche y qué pasó con el EA y la puerta abierta?</seguimiento>" ],
      [ { "status" => "persists", "symptom" => "el display sigue marcando EA", "objective" => "confirmación eléctrica del cierre",
          "search" => "función de la señal eléctrica de enganche" }, "ahora la puerta cierra y engancha, pero el display sigue marcando EA",
        "La puerta ya cierra y engancha, pero EA sigue. P28 figura como «#{QUOTE}» [p9].\n\n<seguimiento accion=\"nueva\" origen=\"terreno\" finalidad=\"diagnostico\">¿Qué observaste sobre la confirmación eléctrica del cierre?</seguimiento>" ],
      [ { "status" => "undetermined", "objective" => "estado eléctrico del contacto cuando la puerta está cerrada y trabada" },
        "Con la puerta cerrada y trabada medí 0 Vcc en RA-53/P28 respecto de RA-94/A-",
        "Tu lectura fue 0 Vcc en RA-53/P28 respecto de RA-94/A-. La fuente documenta RA-53/P28 con +110 Vcc para «#{QUOTE}» [p9].\n\n<seguimiento accion=\"nueva\" origen=\"terreno\" finalidad=\"diagnostico\">¿Qué observaste en el contacto de enganche con la puerta cerrada y trabada?</seguimiento>" ],
      [ { "status" => "cleared_in_test", "symptom" => "EA desapareció", "test" => "la maniobra se completa" }, "no cerraba eléctricamente, lo ajusté",
        "El contacto no cerraba eléctricamente. Lo ajustaste y P28 volvió a +110 Vcc. Es compatible con lo que observaste en el contacto.\n\n<seguimiento accion=\"cerrar\"></seguimiento>" ]
    ]
  end

  def diagnostic_thyssen_tool(message, number, diagnosis, quote, pending)
    tool = TOOL.merge("move" => "answer_pending", "pending_resolution" => nil, "assertions" => [], "diagnosis" => diagnosis,
      "observations" => [ quote || "El ascensor quedó detenido, el display marca EA y la puerta de piso quedó abierta" ])
    if number == 1
      return tool.merge("move" => "report", "assertions" => TOOL["assertions"].reject { |row| row["span"] == "FDN Universal" })
    end

    if quote.nil?
      return tool.merge("move" => "follow_up", "observations" => [ message.split(". Te adjunto").first ])
    end
    tool["part_replies"] = [ { "question_id" => pending["id"], "part_id" => pending.fetch("parts").sole["id"], "state" => "complete", "quote" => quote } ]
    if number == 5
      tool["observations"] += [ "Con la puerta cerrada y trabada P28 volvió a +110 Vcc", "la maniobra se completa", "EA desapareció" ]
    end
    assert_includes message, quote
    tool
  end

  def visual_segments(turn)
    turn.response.fetch("provenance").select { |row| row["band"] == "VISUAL_OBSERVATION" }.pluck("text")
  end

  def f3_trace
    JSON.parse(Rails.root.join("test/fixtures/files/field_companion/f3_publication_trace.json").read)
  end

  def trace_reading(trace)
    observation = trace.fetch("observation")
    VISION.merge(observation).merge("summary" => observation.fetch("observed_summary"))
  end

  def photo_readings
    JSON.parse(Rails.root.join("test/fixtures/files/field_companion/f3_photo_readings.json").read)
  end

  def photo_manual_row(page = 9)
    JSON.parse(Rails.root.join("test/fixtures/field_companion/thyssen_ea_t4/chunks.json").read)
      .fetch("rows").find { |row| row["page"] == page }
  end

  def case_params(manual, case_id)
    return { field_case_id: case_id } if case_id

    { creation_key: SecureRandom.uuid, kb_document_ids: [ manual.id.to_s ] }
  end

  def run_text(manual, cassette, question: QUESTION, case_id: nil)
    cassette.mark
    post rag_ask_path, params: {
      **case_params(manual, case_id), client_submission_id: SecureRandom.uuid, question: question
    }, as: :json
    body = response.parsed_body
    kase = FieldCase.find(body.fetch("field_case_id"))
    turn = kase.field_turns.order(:sequence).last
    { status: turn.reload.status, pending: kase.reload.technical_state["pending_question"], calls: cassette.since, body: body }
  end

  def run_photo(manual, cassette, question: QUESTION, case_id: nil, image: "offline image")
    cassette.mark
    post rag_ask_path, params: {
      **case_params(manual, case_id), client_submission_id: SecureRandom.uuid, question: question,
      image: { data: Base64.strict_encode64(image), media_type: "image/jpeg", filename: "placa.jpg" }
    }, as: :json
    body = response.parsed_body
    perform_enqueued_jobs(only: FieldPhotoAnalysisJob)
    kase = FieldCase.find(body.fetch("field_case_id"))
    turn = kase.field_turns.order(:sequence).last
    { status: turn.reload.status, pending: kase.reload.technical_state["pending_question"], calls: cassette.since, body: body,
      answer: turn.prompt_reply }
  end

  def comparable(pending)
    return nil unless pending.is_a?(Hash)

    {
      "type" => pending["type"],
      "question" => pending["question"],
      "targets" => pending["targets"],
      "parts" => Array(pending["parts"]).map { |part| part.slice("role", "text") }
    }
  end

  def with_providers(cassette, image: "offline image")
    originals = {
      Anthropic::Client => Anthropic::Client.method(:new),
      Aws::BedrockAgentRuntime::Client => Aws::BedrockAgentRuntime::Client.method(:new),
      S3DocumentsService => S3DocumentsService.method(:new),
      ImageCompressionService => ImageCompressionService.method(:compress_with_thumbnail)
    }
    storage = Object.new
    storage.define_singleton_method(:upload_binary) { |key, data, _type| key }
    storage.define_singleton_method(:download) { |_key| image }
    storage.define_singleton_method(:list_keys) { |*| [] }
    Anthropic::Client.define_singleton_method(:new) { |*, **| cassette }
    Aws::BedrockAgentRuntime::Client.define_singleton_method(:new) { |*, **| cassette }
    S3DocumentsService.define_singleton_method(:new) { |*| storage }
    ImageCompressionService.define_singleton_method(:compress_with_thumbnail) { |*, **| { binary: image, media_type: "image/jpeg" } }
    yield
  ensure
    originals&.each do |klass, method|
      klass.define_singleton_method(method.name) { |*args, **kwargs| method.call(*args, **kwargs) }
    end
  end

  class Cassette
    attr_reader :interpreter_payload, :retrieval_queries, :rerank_queries, :generator_prompt, :interpreter_inputs

    def initialize(row, viewer_id, focus_uri, answer: ANSWER, tool: TOOL, tool_stop: "tool_use", vision: VISION, fixture: nil)
      @fixture = fixture
      @rows = row.is_a?(Array) ? row : [ row ]
      @viewer_id = viewer_id
      @focus_uri = focus_uri
      @answer = answer
      @tool = tool
      @tool_stop = tool_stop
      @vision = vision
      @interpreter_inputs = []
      @ops = []
      @marks = [ 0 ]
      @retrieval_queries = []
      @rerank_queries = []
    end

    def messages
      self
    end

    def mark
      @marks << @ops.size
    end

    def since
      @ops.drop(@marks.last).tally
    end

    def create(**payload)
      tools = payload[:tools] || payload["tools"] || payload[:tool_choice] || payload["tool_choice"]
      @ops << (tools ? "interpreter" : "generator")
      if tools
        @interpreter_payload = payload if payload.dig(:tools, 0, :input_schema, :required).include?("symptom")
        return tool_reply(payload)
      end

      prompt = Array(payload[:messages]).flat_map { |message| Array(message[:content]).map { |block| block[:text].to_s } }.join
      @generator_prompt = prompt
      answer = @answer
      if answer == ANSWER && Rag::CheckOutcomeFlag.enabled?
        answer = answer.sub(/¿[^?]+\?\z/) { |question| %(<seguimiento accion="nueva" origen="terreno">#{question}</seguimiento>) }
      end
      text_reply(answer.gsub(/(?<=\[)p(\d+)(?=\])|(?<=fuente=")p(\d+)(?=")/) do
        page = Regexp.last_match(1) || Regexp.last_match(2)
        prompt[/^\[(\d+)\] [^\n]+, página #{page}(?:\D|$)/, 1] || "1"
      end)
    end

    def stream(**)
      @ops << "vision"
      text = Struct.new(:type, :text).new(:text, JSON.generate(@vision))
      usage = OpenStruct.new(input_tokens: 12, output_tokens: 8)
      message = Struct.new(:content, :usage, :model, :stop_reason).new([ text ], usage, "claude-sonnet-5-5", "end_turn")
      Struct.new(:accumulated_message).new(message)
    end

    def retrieve(params)
      @ops << "retrieve"
      @retrieval_queries << params.dig(:retrieval_query, :text)
      Aws::BedrockAgentRuntime::Types::RetrieveResponse.new(
        retrieval_results: @rows.map { |row| Retrieved.new(row, @viewer_id, @focus_uri) }
      )
    end

    def rerank(payload)
      @ops << "rerank"
      @rerank_queries << payload.dig(:queries, 0, :text_query, :text)
      Struct.new(:results, :next_token).new([], nil)
    end

    private

    def tool_reply(payload)
      input = @tool.is_a?(Array) ? @tool.shift : @tool
      request = JSON.parse(payload.fetch(:messages).first.fetch(:content).first.fetch(:text))
      @interpreter_inputs << request
      input = input.call(request) if input.respond_to?(:call)
      input = NumberedInterpreterFixture.adapt(input, request, fixture: @fixture)
      content = [ { type: :tool_use, id: "tool-1", name: "turn_perception", input: input } ]
      message(@tool_stop, content)
    end

    def text_reply(text)
      message("end_turn", [ { type: :text, text: text } ])
    end

    def message(stop_reason, content)
      Anthropic::Models::Message.new(
        id: "msg-replay", type: :message, role: :assistant, model: "claude-haiku-5-5",
        stop_reason: stop_reason.to_sym, stop_sequence: nil, content: content,
        usage: { input_tokens: 32, output_tokens: 16 }
      )
    end
  end

  class OpeningTagCassette < Cassette
    def create(**payload)
      return super if payload[:tools] || payload[:tool_choice]

      @ops << "generator"
      user = payload.fetch(:messages).reverse.find { |message| message[:role].to_s == "user" }
      current = user.fetch(:content).filter_map { |block| block[:text] }.join
      system = payload.fetch(:system)
      system = system.filter_map { |block| block[:text] }.join if system.is_a?(Array)
      opening = current[/<seguimiento\s[^>]+>/] || system[/<seguimiento\s[^>]+>/]
      return text_reply("El mecanismo cambió de estado.") unless opening

      opening = opening.gsub(/(=")([^"]+)(")/) do
        _match, prefix, value, suffix = Regexp.last_match.to_a
        first = value.split("|").first
        replacement = { "n" => "1", "qN.pN" => "q1.p1", "…" => "Distingue el estado de AX1." }.fetch(first, first)
        "#{prefix}#{replacement}#{suffix}"
      end
      text_reply("El mecanismo cambió de estado.\n\n#{opening}¿Qué estado muestra AX1?</seguimiento>")
    end
  end

  class Retrieved
    attr_reader :content, :score, :location, :metadata

    def initialize(row, viewer_id, focus_uri)
      @content = Aws::BedrockAgentRuntime::Types::RetrievalResultContent.new(text: row["content"].to_s)
      @score = 0.5
      bucket, = KbDocument.canonical_source(focus_uri)
      uri = "s3://#{bucket}/bulk_chunks/3/stage1/#{row['chunk']}"
      @location = Aws::BedrockAgentRuntime::Types::RetrievalResultLocation.new(
        type: "S3", s3_location: Aws::BedrockAgentRuntime::Types::RetrievalResultS3Location.new(uri: uri)
      )
      @metadata = {
        "account_id" => viewer_id.to_s, "original_source_uri" => focus_uri, "x-amz-bedrock-kb-source-uri" => uri,
        "page_number" => row["page"].to_f, "canonical_name" => MANUAL_NAME,
        "original_filename" => File.basename(focus_uri)
      }
    end
  end
end
