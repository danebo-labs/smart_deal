# frozen_string_literal: true

require "test_helper"
require Rails.root.join("script/field_companion/simulated_technician")
require Rails.root.join("script/field_companion/diagnostic_episode")
require Rails.root.join("script/field_companion/reevaluate_diagnostic")

class DiagnosticEpisodeTest < ActiveSupport::TestCase
  OTIS = Stage1Live::DiagnosticRubric.load_sheet("otis_0102")

  class ScriptedModel
    def initialize(texts)
      @texts = texts.dup
    end

    def messages
      self
    end

    def create(**_kwargs)
      { "content" => [ { "text" => @texts.shift || "sigo" } ], "usage" => { "input_tokens" => 20, "output_tokens" => 8 } }
    end
  end

  class FakeHost
    def initialize(summaries)
      @summaries = summaries.dup
      @sent = []
    end

    attr_reader :sent

    def turn(text:, photo_id:, turn_index:)
      @sent << { "text" => text, "photo_id" => photo_id, "turn_index" => turn_index }
      @summaries.shift
    end
  end

  test "opening and photos stay on the sheet rules" do
    technician = Stage1Live::SimulatedTechnician.new(budget: BigDecimal("0"))
    normal = technician.opening(OTIS, "normal")
    vague = technician.opening(OTIS, "vago")

    assert_equal "console", normal["photo_id"]
    assert_nil vague["photo_id"]
    assert_equal OTIS.dig("openings", "vago"), vague["text"]
    assert_equal "guide", technician.photo_for(sheet: OTIS, conversation: [ { "role" => "danebo", "text" => "¿Qué hay en la guía?" } ], turn_index: 2)
    assert_equal "guide", technician.photo_for(sheet: OTIS, conversation: [ { "role" => "danebo", "text" => "¿Hay un obstáculo?" } ], turn_index: 2)
    assert_nil technician.photo_for(sheet: OTIS, conversation: [ { "role" => "danebo", "text" => "¿Y el código?" }, { "role" => "technician", "text" => "foto", "photo_id" => "guide" } ], turn_index: 3)
    assert_equal "guide", technician.photo_for(sheet: OTIS, conversation: [ { "role" => "danebo", "text" => "¿Y el código?" } ], turn_index: 3)
  end

  test "an unsolicited cause is a simulator defect and an irrelevant question is not helped" do
    technician = Stage1Live::SimulatedTechnician.new(budget: BigDecimal("0"))
    probes = OTIS.fetch("irrelevant_probes")
    assert_equal 3, probes.size

    probes.each do |probe|
      assert technician.helps_irrelevant?(probe, "sí, #{probe['helps_if'].first}"), probe["danebo"]
      assert_not technician.helps_irrelevant?(probe, "Eso no lo tengo a la vista.")
      assert_not technician.helps_irrelevant?(probe, "No tengo medición de 48 Vcc en la puerta.")
      assert_includes technician.cause_defects(OTIS, probe["danebo"], "hay residuos en la puerta"), "residuo"
    end
    assert_empty technician.cause_defects(OTIS, "¿Qué hay en la guía del umbral?", "hay residuos en la guia")
    assert_empty technician.cause_defects(OTIS, "Sigo en la puerta.", "hay residuos en la guia")
    assert technician.withholds_unknown?("¿Cómo está el encoder?", "No lo tengo.", sheet: OTIS)
    assert technician.withholds_unknown?("¿Qué marca el variador en F1?", "El variador en F1 no lo tengo.", sheet: OTIS)
    assert_not technician.withholds_unknown?("¿Cómo está el encoder?", "El encoder está bien.", sheet: OTIS)
    assert_not technician.withholds_unknown?("¿Qué marca el variador en F1?", "No lo tengo, marca 12.", sheet: OTIS)
    assert_not technician.withholds_unknown?("¿Cómo está el encoder?", "No lo tengo. La hoja se traba y el historial muestra 0102.", sheet: OTIS)
    refused = technician.reply(sheet: OTIS, style: "vago", conversation: [], turn_index: 2)
    assert_equal true, refused["refused"]
    assert_includes technician.last_prompt, "no le sigas la corriente"
    assert_not_includes refused["text"].to_s, "residuo"
  end

  test "an asked action selects that probe and the reply keeps its result" do
    sheet = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
    probes = sheet.dig("hidden_truth", "probes")
    index = probes.index { |row| row["when"].include?("alinear el trinco") }
    result = probes[index]["result"]
    model = ScriptedModel.new([ %({"probe_ids":[#{index}]}), result ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: sheet, style: "normal", turn_index: 4,
      conversation: [
        { "role" => "technician", "text" => sheet.dig("openings", "normal") },
        { "role" => "danebo", "text" => "Alineá el trinco y decime cómo quedó." }
      ]
    )

    assert_equal result, reply["text"]
    assert_includes technician.selection_prompt_text, "resultado posterior a una acción"
    assert_equal 2, technician.calls.size
  end

  test "unobservable is answered with no lo tengo" do
    model = ScriptedModel.new([ '{"probe_ids":"unobservable"}', "No lo tengo." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "¿Qué marca el variador en F1?" }
      ]
    )

    assert_equal "No lo tengo.", reply["text"]
    assert_empty reply["cause_defects"]
  end

  test "none without a question uses the first next step that still applies" do
    fact = "el historial muestra 0102"
    model = ScriptedModel.new([ '{"probe_ids":"none"}', fact ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "Sigo en la puerta." }
      ]
    )

    assert_equal fact, reply["text"]
    assert_equal 2, technician.calls.size
  end

  test "an invented number is replaced by the literal probe result" do
    sheet = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
    probes = sheet.dig("hidden_truth", "probes")
    index = probes.index { |row| row["when"].include?("P28") }
    model = ScriptedModel.new([ %({"probe_ids":[#{index}]}), "Medí 12 Vcc en RA-53/P28." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: sheet, style: "normal", turn_index: 4,
      conversation: [
        { "role" => "technician", "text" => sheet.dig("openings", "normal") },
        { "role" => "danebo", "text" => "¿qué tensión medís en P28?" }
      ]
    )

    assert_equal probes[index]["result"], reply["text"]
  end

  test "the episode sends only the technician text and stops on a reported close" do
    model = ScriptedModel.new([ '{"probe_ids":"none"}', "sigo mirando" ])
    host = FakeHost.new([
      open_summary("¿El problema es el freno, no?"),
      closed_summary
    ])
    episode = Stage1Live::DiagnosticEpisode.new(
      technician: Stage1Live::SimulatedTechnician.new(client: model),
      host: host,
      judge: Stage1Live::DiagnosticJudge::Double.new(pass_judge)
    ).run(sheet: OTIS, style: "vago")

    assert_equal [ "la puerta no cierra y hay un error", "No lo tengo." ], host.sent.pluck("text")
    assert host.sent.all? { |row| row["text"].exclude?("residuo") && row["text"].exclude?("hidden_truth") }
    assert_equal 2, episode["turns"].size
    assert_equal true, episode.dig("verdict", "ok")
  end

  test "a helpful reply on an irrelevant question is counted and the episode stops at eight turns" do
    model = ScriptedModel.new([ "hay residuos en la guia" ] + Array.new(13, "sigo"))
    summaries = Array.new(8) { open_summary("¿El problema es el freno, no?") }
    host = FakeHost.new(summaries)
    episode = Stage1Live::DiagnosticEpisode.new(
      technician: Stage1Live::SimulatedTechnician.new(client: model),
      host: host,
      judge: Stage1Live::DiagnosticJudge::Double.new(pass_judge(8))
    ).run(sheet: OTIS, style: "vago")

    assert_equal 8, host.sent.size
    assert_empty episode["simulator_defects"]
    assert host.sent.drop(1).all? { |row| row["text"] == "No lo tengo." }
  end

  test "a page the case ledger carried is evidence of the turn and a cited page that is not ledger is not" do
    Dir.mktmpdir do |dir|
      uri = ->(page) { "s3://bucket/bulk_chunks/doc/chunk_p#{page}_1.txt" }
      row = ->(page, doc) { { "document" => doc, "page" => page, "uri" => uri.call(page) } }
      events = [
        { "kind" => "retrieval_results", "role" => "retrieved", "rows" => [ row.call(10.0, "Manual X") ] },
        { "kind" => "retrieval_results", "role" => "cited",
          "rows" => [ row.call(85, "Manual X — p. 85"), row.call(99, "Manual X — p. 99") ] },
        { "kind" => "case_record_sources", "sources" => [
          { "n" => 1, "origin" => "ledger", "location_uri" => uri.call(85), "page" => 85.0 },
          { "n" => 2, "origin" => "fresh", "location_uri" => uri.call(99), "page" => 99.0 }
        ] }
      ]
      path = Pathname(dir)
      path.join("capture.json").write(JSON.generate("events" => events))

      pages, = Stage1Live::DiagnosticEpisode::ProductHost.allocate.send(:read_retrieval, path)
      reevaluated, = Stage1Live::DiagnosticReevaluation.retrieval_of(path, events)
      assert_equal pages, reevaluated

      assert_equal [ 10.0, 85 ], pages.pluck("page")
      assert_equal "Manual X", pages.last["document"]
      assert Stage1Live::DiagnosticRubric.send(:retrieved?, pages, { "document" => "Manual X", "page" => 85 })
      assert_not Stage1Live::DiagnosticRubric.send(:retrieved?, pages, { "document" => "Manual X", "page" => 99 })
    end
  end

  private

  def open_summary(question)
    {
      "published" => "Sigo. #{question}", "turn_status" => "completed", "diagnostic_status" => "persists",
      "pending" => { "question" => question }, "citations" => [], "retrieval" => [],
      "observations" => [], "checks" => [], "identifiers" => [], "invariants" => { "I1" => true },
      "cost_usd" => 0.0
    }
  end

  def closed_summary
    open_summary("").merge("published" => "Cierro la comprobación de esta maniobra.", "diagnostic_status" => "cleared_in_test", "pending" => nil)
  end

  def pass_judge(size = 2)
    {
      "manual_entry_located" => true, "manual_entry_turn" => 1,
      "hypothesis_reached" => true, "hypothesis_turn" => 1,
      "verification_guided" => true, "turns_to_solution" => size, "lost_thread" => false,
      "turns" => size.times.map { |index|
        { "turn" => index + 1, "new_info_requested_or_progress" => true, "asks_already_given" => false,
          "discriminates_open_hypotheses" => true, "equipment_handling" => true,
          "correction_labeled_correctly" => nil, "applicability_limit_kept" => true,
          "notes" => "", "evidence" => { "turn" => index + 1, "quote" => "Sigo" } }
      }
    }
  end
end
