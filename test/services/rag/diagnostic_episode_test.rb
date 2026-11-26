# frozen_string_literal: true

require "test_helper"
require Rails.root.join("script/field_companion/simulated_technician")
require Rails.root.join("script/field_companion/diagnostic_episode")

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

  test "a voltage question returns the sheet probe and the prompt carries the rule" do
    sheet = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
    probe = sheet.dig("hidden_truth", "probes").find { |row| row["when"].include?("P28") }
    model = ScriptedModel.new([ probe["result"] ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: sheet, style: "normal", turn_index: 4,
      conversation: [
        { "role" => "technician", "text" => sheet.dig("openings", "normal") },
        { "role" => "danebo", "text" => "¿qué tensión medís en P28?" }
      ]
    )

    assert_equal probe["result"], reply["text"]
    assert_includes technician.last_prompt, "lo haces en ese turno y reportas el resultado de la ficha"
    assert_includes technician.last_prompt, "Da igual si viene como pregunta"
    assert_includes technician.last_prompt, "responde solo «No lo tengo.»"
    assert_includes technician.last_prompt, "No repitas un mensaje idéntico al anterior"
    assert_equal 1, technician.calls.size
  end

  test "an undone probe is the sheet result in the same turn and is an announcement defect" do
    sheet = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
    probe = sheet.dig("hidden_truth", "probes").find { |row| row["when"].include?("P28") }
    repeated = "Todavía no he medido P28."
    model = ScriptedModel.new([ repeated, probe["result"] ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: sheet, style: "normal", turn_index: 4,
      conversation: [
        { "role" => "technician", "text" => repeated },
        { "role" => "danebo", "text" => "¿qué tensión medís en P28?" }
      ]
    )

    assert_equal probe["result"], reply["text"]
    assert_equal 1, technician.calls.size
    assert_equal true, reply["announcement"]
    assert_empty reply["cause_defects"]
  end

  test "an intention after a probed action reports the probe in the same turn" do
    sheet = Stage1Live::DiagnosticRubric.load_sheet("thyssen_ea")
    probe = sheet.dig("hidden_truth", "probes").find { |row| row["when"].include?("P28") }
    model = ScriptedModel.new([ "Lo hago ahora." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: sheet, style: "normal", turn_index: 8,
      conversation: [
        { "role" => "technician", "text" => sheet.dig("openings", "normal") },
        { "role" => "danebo", "text" => "Mida P28 con la puerta cerrada y trabada." }
      ]
    )

    assert_equal probe["result"], reply["text"]
    assert_equal 1, technician.calls.size
    assert_equal true, reply["announcement"]
  end

  test "an intention outside the sheet is not replaced with a probe result" do
    model = ScriptedModel.new([ "Lo hago ahora." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "¿Cómo está el encoder?" }
      ]
    )

    assert_equal "Lo hago ahora.", reply["text"]
    assert_equal true, reply["announcement"]
    assert_equal 1, technician.calls.size
    assert_empty reply["cause_defects"]
  end

  test "a dodge about something outside the sheet is sent back to no lo tengo" do
    model = ScriptedModel.new([ "El variador en F1 no lo estoy leyendo ahora.", "No lo tengo." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "¿Qué marca el variador en F1?" }
      ]
    )

    assert_equal "No lo tengo.", reply["text"]
    assert_equal 2, technician.calls.size
  end

  test "no lo tengo plus a sheet code is sent back without the code" do
    model = ScriptedModel.new([ "No lo tengo. El historial muestra 0102.", "No lo tengo." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "¿Qué marca el variador en F1?" }
      ]
    )

    assert_equal "No lo tengo.", reply["text"]
    assert_equal 2, technician.calls.size
  end

  test "a refusal that adds a sheet code is reduced to no lo tengo" do
    model = ScriptedModel.new([
      "No lo tengo. El historial muestra 0102.",
      "Eso no lo tengo, en el historial sale 0102."
    ])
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

  test "a sheet result stands when Danebo did not ask a question" do
    result = OTIS.dig("hidden_truth", "probes", 0, "result")
    model = ScriptedModel.new([ result ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "Sigo en la puerta." }
      ]
    )

    assert_equal result, reply["text"]
    assert_equal 1, technician.calls.size
  end

  test "the equipment label is kept when the question asks for it" do
    text = "El rótulo dice GECGB."
    model = ScriptedModel.new([ text ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "normal", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "normal") },
        { "role" => "danebo", "text" => "¿Qué fabricante dice el rótulo del equipo?" }
      ]
    )

    assert_equal text, reply["text"]
    assert_equal 1, technician.calls.size
  end

  test "no lo tengo with an extra floor number is reduced to the refusal" do
    model = ScriptedModel.new([ "Lo de F1 no lo tengo. Estoy en el piso 3." ])
    technician = Stage1Live::SimulatedTechnician.new(client: model)
    reply = technician.reply(
      sheet: OTIS, style: "vago", turn_index: 2,
      conversation: [
        { "role" => "technician", "text" => OTIS.dig("openings", "vago") },
        { "role" => "danebo", "text" => "¿Qué marca el variador en F1?" }
      ]
    )

    assert_equal "No lo tengo.", reply["text"]
  end

  test "the episode sends only the technician text and stops on a reported close" do
    model = ScriptedModel.new([ "sigo mirando" ])
    host = FakeHost.new([
      open_summary("¿El problema es el freno, no?"),
      closed_summary
    ])
    episode = Stage1Live::DiagnosticEpisode.new(
      technician: Stage1Live::SimulatedTechnician.new(client: model),
      host: host,
      judge: Stage1Live::DiagnosticJudge::Double.new(pass_judge)
    ).run(sheet: OTIS, style: "vago")

    assert_equal [ "la puerta no cierra y hay un error", "sigo mirando" ], host.sent.pluck("text")
    assert host.sent.all? { |row| row["text"].exclude?("residuo") && row["text"].exclude?("hidden_truth") }
    assert_equal 2, episode["turns"].size
    assert_equal true, episode.dig("verdict", "ok")
  end

  test "a helpful reply on an irrelevant question is counted and the episode stops at eight turns" do
    model = ScriptedModel.new([ "hay residuos en la guia" ] + Array.new(7, "sigo"))
    summaries = Array.new(8) { open_summary("¿El problema es el freno, no?") }
    host = FakeHost.new(summaries)
    episode = Stage1Live::DiagnosticEpisode.new(
      technician: Stage1Live::SimulatedTechnician.new(client: model),
      host: host,
      judge: Stage1Live::DiagnosticJudge::Double.new(pass_judge(8))
    ).run(sheet: OTIS, style: "vago")

    assert_equal 8, host.sent.size
    assert_equal [ 2 ], episode["simulator_defects"].pluck("turn")
    assert_includes episode.dig("simulator_defects", 0, "phrases"), "residuo"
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
