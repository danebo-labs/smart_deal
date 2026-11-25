# frozen_string_literal: true

require "test_helper"

module Stage1Live
  NO_RUN = true
end
load Rails.root.join("script/field_companion/run_stage1_live.rb")

# The pure parts of the live runner: how a turn is judged and how the photos
# are prepared. No database, no network, no model.
class OtisCase29RunnerTest < ActiveSupport::TestCase
  P1 = "MANUAL DE AYUDA TÃ‰CNICA ( Act. Marzo 2010 ) (p1-123)"

  test "T1 is judged without an episode before it: the first turn of a new case" do
    summary = {
      "turn_status" => "completed", "asked_again" => "¿Qué evento aparece en el historial?", "published" => "¿Qué evento aparece en el historial?",
      "identifiers" => [ { "value" => "GECGB" } ], "photo" => "loaded", "visible_text" => [ "Ad*** COR CR ][][" ],
      "all_observations" => [ "En el.piso 3 la puerta intenta cerrar y vuelve abrir" ], "citations" => [], "pending" => nil
    }

    verdict = Stage1Live.send(:judge, "Otis T1", nil, summary)

    assert verdict["accepted"], verdict["first_divergence"]
    assert_equal "accepted", verdict["reason"]
  end

  test "T1 is not accepted when Danebo asked about a variant of the manual instead of the history event" do
    front_or_rear = "¿La puerta del piso 3 es frontal o trasera?"
    summary = {
      "turn_status" => "completed", "asked_again" => front_or_rear, "published" => "Pregunta: #{front_or_rear}",
      "identifiers" => [ { "value" => "GECGB" } ], "photo" => "loaded", "visible_text" => [ "Ad*** COR CR ][][" ],
      "all_observations" => [ "En el.piso 3 la puerta intenta cerrar y vuelve abrir" ], "citations" => [], "pending" => nil
    }

    verdict = Stage1Live.send(:judge, "Otis T1", nil, summary)

    assert_not verdict["accepted"]
    assert_equal [ "history_event_or_equivalent_requested" ], summary["rubric"]["failed"]
    assert_equal "acceptance", verdict["reason"]
  end

  test "the verdict of a turn after T1 reads the question that was open before it, from the case state" do
    open_question = { "id" => "q4", "question" => "¿La puerta se detiene siempre en el mismo punto?",
                      "parts" => [ { "id" => "p4", "role" => "main", "text" => "¿La puerta se detiene siempre en el mismo punto?" } ] }
    opened = Rag::ActiveEpisode.new
    opened.pending_question = open_question
    summary = {
      "turn_status" => "completed", "correlation_id" => "query:t5", "pending" => nil, "pending_before" => open_question,
      "part_states" => {}, "observations" => [ "Encontré residuos en la guía y los retiré" ], "asked_again" => nil, "citations" => [],
      "published" => "Tras retirar los residuos de la guía, la puerta cerró por completo y el 0102 no volvió a aparecer en tu prueba. " \
        "Lo más probable es que el cambio se deba a esa limpieza.\n\nSigue sin verificarse DCL ni DFC.",
      "checks" => [ { "subject" => "No llegamos a verificar DCL ni DFC", "status" => "not_done", "correlation_id" => "query:t5" } ]
    }

    verdict = Stage1Live.send(:judge, "Otis T5", opened, summary)

    assert verdict["accepted"], verdict["first_divergence"]
    assert_nil summary["rubric"]["failed"].first
    assert_equal open_question, summary["opened_pending"]
  end

  # Run 20261121T012759Z died in the probe (reason: filter, filter_uris: []).
  # The layer is the retrieval policy: VF5 belongs to account 1, the runner was
  # account 3 and created a copy of the row, and two rows for one object make
  # authorize_retrieval_set deny the whole set. These tests reproduce it offline.
  FERMATOR_KEY = "bulk_uploads/1/2026-08-31/VF5.pdf"
  FERMATOR_ROW = [ [ "126cda62-64ad-4469-8674-a29f12e38d48", FERMATOR_KEY ] ].freeze
  FERMATOR_URI = "s3://multimodal-source-destination/#{FERMATOR_KEY}".freeze

  def vf5_row(account)
    KbDocument.create!(
      account: account, s3_key: FERMATOR_URI, display_name: "VF5",
      document_uid: FERMATOR_ROW.first.first, knowledge_scope: "tenant_private"
    )
  end

  def as_runner(account)
    Stage1Live.instance_variable_set(:@account, account)
    yield
  ensure
    Stage1Live.remove_instance_variable(:@account)
  end

  test "a runner in another account gets an empty filter for a private manual and the probe says why" do
    owner = accounts(:legacy)
    runner = accounts(:pilot)
    row = vf5_row(owner)

    as_runner(runner) do
      report = Stage1Live.send(:probe_documents!, [ row ], "La puerta abre lento")

      assert_equal false, report["accepted"]
      assert_equal "filter", report["reason"]
      assert_empty report["filter_uris"]
      assert_equal "deny", report.dig("diagnosis", "policy")
      assert_equal runner.id, report.dig("diagnosis", "viewer_account_id")
      assert_equal [ owner.id ], report.dig("diagnosis", "rows", FERMATOR_URI).pluck("account_id")
    end
  end

  test "the owner account of the manual gets the filter, so the case runs as that account" do
    owner = accounts(:legacy)
    row = vf5_row(owner)

    as_runner(owner) do
      assert_equal owner, Stage1Live.send(:owner_account!, FERMATOR_ROW)
      assert_equal row, Stage1Live.send(:identity_document, *FERMATOR_ROW.first)
      service = BedrockRagService.new(account: owner, knowledge_base_id: "kb-test")
      vector = service.build_vector_search_configuration(
        question: "La puerta abre lento", entity_s3_uris: [ FERMATOR_URI ], entity_sources: [],
        number_of_results: 16, reranking: false, apply_page_filter: true
      )

      assert_equal [ FERMATOR_URI ], Stage1Live.send(:filter_values, vector[:filter]).uniq
    end
  end

  test "the runner never creates a second row for a manual another account owns" do
    owner = accounts(:legacy)
    vf5_row(owner)

    as_runner(accounts(:pilot)) do
      assert_no_difference -> { KbDocument.count } do
        error = assert_raises(Stage1Live::Halt) { Stage1Live.send(:identity_document, *FERMATOR_ROW.first) }
        assert_match(/belongs to another account/, error.message)
      end
    end
  end

  test "owner_account! stops on a duplicated or missing identity instead of picking one" do
    vf5_row(accounts(:legacy))
    vf5_row(accounts(:pilot))

    duplicated = assert_raises(Stage1Live::Halt) { Stage1Live.send(:owner_account!, FERMATOR_ROW) }
    assert_match(/rows for 126cda62.* in accounts/, duplicated.message)

    missing = [ [ SecureRandom.uuid, "bulk_uploads/1/none.pdf" ] ]
    assert_match(/no row/, assert_raises(Stage1Live::Halt) { Stage1Live.send(:owner_account!, missing) }.message)
  end

  test "the Fermator case 23 verdicts read the state by meaning, not by wording" do
    asked = lambda do |question, states = {}, published = question|
      { "turn_status" => "completed", "asked_again" => question, "pending" => { "question" => question },
        "part_states" => states, "published" => published }
    end
    opened = Rag::ActiveEpisode.new
    opened.pending_question = { "id" => "q1", "question" => "¿Fue solo la primera apertura?",
                                "parts" => [ { "id" => "p1", "role" => "main", "text" => "¿Fue solo la primera apertura?" } ] }

    assert Stage1Live.send(:judge, "Fermator T1", nil, asked.call("¿La lentitud fue solo la primera apertura tras el corte?"))["accepted"]
    assert Stage1Live.send(:judge, "Fermator T1", nil, asked.call("¿la maniobra siguiente, sin nuevo corte, abre a velocidad normal?"))["accepted"]
    assert_not Stage1Live.send(:judge, "Fermator T1", nil, asked.call("¿Qué voltaje mide la fuente?"))["accepted"]

    second = asked.call(nil, { "p1" => "complete" }, "Queda registrado que fue solo la primera vez.").merge("pending" => nil)
    assert Stage1Live.send(:judge, "Fermator T2", opened, second)["accepted"]
    repeated = asked.call("¿Fue solo la primera apertura?", { "p1" => "partial" })
    assert_not Stage1Live.send(:judge, "Fermator T2", opened, repeated)["accepted"]

    assert Stage1Live.send(:judge, "Fermator T3", opened, asked.call("¿Se conectó o desconectó la fotocélula?"))["accepted"]
    ordered = asked.call("¿Se conectó la fotocélula?", {}, "Hay que realizar el autoajuste. ¿Se conectó la fotocélula?")
    assert_not Stage1Live.send(:judge, "Fermator T3", opened, ordered)["accepted"]
  end

  # Case 28 B. The rubric reads meaning and the state after reload: new
  # paraphrases pass, the right component asked the wrong way fails, and a
  # published question that is not the stored pending fails every turn.
  test "case 28 B rubric judges each turn by meaning and by the state after reload" do
    turn = lambda do |published, asked, extra = {}|
      {
        "turn_status" => "completed", "published" => published, "asked_again" => asked,
        "pending" => asked && { "question" => asked, "targets" => [] }, "photo_turns" => [], "all_observations" => []
      }.merge(extra)
    end
    accepted = ->(label, summary, previous = nil) { Stage1Live.send(:judge, label, nil, summary, previous: previous) }

    t1 = turn.call("EA es falla de señales. Con P28 en falla y la puerta abierta, la rama del manual revisa la línea de trincos [1].",
      "¿El trinco de la puerta de piso engancha cuando la cierras?")
    assert accepted.call("Thyssen T1", t1)["accepted"], accepted.call("Thyssen T1", t1)["first_divergence"]
    paraphrase = turn.call("EA indica falla de señales.", "¿Esa puerta queda trabada al cerrarla o el cerrojo no entra?")
    assert accepted.call("Thyssen T1", paraphrase)["accepted"]
    unconditioned = turn.call("Revisa la línea de trincos [1].", "¿El trinco engancha?")
    assert_not accepted.call("Thyssen T1", unconditioned)["accepted"], "the latch line without its P28 condition"
    plate = turn.call("No hay evidencia suficiente.", "¿Qué rótulo tiene la placa del controlador?")
    assert_not accepted.call("Thyssen T1", plate)["accepted"]

    t2 = turn.call("Queda anotado que el trinco está desalineado y no engancha.", "Cuando lo alinees, ¿la puerta cierra y engancha y sigue apareciendo EA?")
    assert accepted.call("Thyssen T2", t2)["accepted"], accepted.call("Thyssen T2", t2)["first_divergence"]
    context = "Falta saber si el trinco ya se corrigió y qué pasó con el display."
    captured = "¿Cómo quedó el trinco de esa puerta después de lo que hiciste con él, y el display sigue marcando EA o cambió?"
    t2_context = { "all_observations" => [ "El trinco está desalineado y no engancha" ] }
    assert accepted.call("Thyssen T2", turn.call("#{context} #{captured}", captured, t2_context))["accepted"]
    assert_not accepted.call("Thyssen T2", turn.call(captured, captured, t2_context))["accepted"]

    [
      "¿Tras corregir el trinco, cómo quedó y el display muestra EA o se borró?",
      "¿Después del ajuste, el cerrojo funciona y desapareció EA?"
    ].each do |question|
      assert accepted.call("Thyssen T2", turn.call(context, question, t2_context))["accepted"], question
    end

    [
      "¿Cómo quedó el trinco después de lo que hiciste con él?",
      "¿Cuando ajustes el trinco, cierra y engancha?",
      "¿Cómo lo ajustaste y sigue marcando EA?",
      "¿Tras ajustar el trinco, persiste EA?",
      "¿Después del ajuste el trinco engancha y qué indica P28?",
      "¿Tras corregir el trinco, qué indica EA?"
    ].each do |question|
      assert_not accepted.call("Thyssen T2", turn.call("#{context} #{question}", question, t2_context))["accepted"], question
    end

    [
      "Si ya corregiste la alineación del trinco, ¿cómo quedó el enganche y cambió el código EA o el estado de la puerta?",
      "Cuando corrija la desalineación del trinco, ¿cómo quedó el enganche y el display sigue marcando EA con la puerta abierta?",
      "Una vez que el cerrojo quede en posición, ¿funciona el cerrojo y desapareció EA?"
    ].each do |question|
      summary = turn.call("#{context} #{question}", question, t2_context)
      assert accepted.call("Thyssen T2", summary)["accepted"], question
    end
    [
      "Ya corregiste el trinco. ¿Cómo quedó el enganche y sigue marcando EA?",
      "Ya corregiste el trinco, ¿cómo quedó el enganche y cambió el código EA o el estado de la puerta?",
      "Cuando corrija el trinco, ¿queda enganchado?",
      "Cuando corrija el trinco, ¿sigue marcando EA?",
      "Cuando vuelva a alinear el trinco, ¿engancha y desapareció EA?",
      "Cuando corrija el trinco, ¿qué ajuste hiciste y sigue marcando EA?"
    ].each do |question|
      assert_not accepted.call("Thyssen T2", turn.call(context, question, t2_context))["accepted"], question
    end

    procedure = t2.merge("published" => "Afloja los tornillos del trinco y aplica el par de apriete de 8 N·m.")
    assert_not accepted.call("Thyssen T2", procedure)["accepted"]
    again = turn.call("El trinco está desalineado.", "¿El trinco engancha?")
    assert_not accepted.call("Thyssen T2", again)["accepted"], "asks what was just answered"

    settled = lambda do |question, part, cid|
      {
        "correlation_id" => cid, "part_states" => { part => "complete" },
        "replies" => [ { "id" => "r1", "q" => question, "p" => part, "state" => "complete", "cid" => cid } ],
        "outcome" => { "settled_this_turn" => true, "active" => [ { "reply_id" => "r1", "question_id" => question,
          "part_id" => part, "state" => "complete", "settled_this_turn" => true } ] }
      }
    end
    t3_result = settled.call("q7", "p12", "query:mechanism").merge(
      "pending_before" => { "id" => "q7", "parts" => [ { "id" => "p12", "role" => "main" } ] }
    )
    t3 = turn.call("El trinco ya cierra y engancha mecánicamente, pero EA sigue: falta saber si el contacto de enganche confirma la señal P28 [1].",
      "¿Qué tensión mides en P28 con la puerta cerrada y trabada?", t3_result)
    assert accepted.call("Thyssen T3", t3)["accepted"], accepted.call("Thyssen T3", t3)["first_divergence"]
    historical = JSON.parse(Rails.root.join("test/fixtures/files/field_companion/thyssen_b_live_20261123T151623Z.json").read)
      .fetch("t3_question")
    assert accepted.call("Thyssen T3", turn.call(t3.fetch("published"), historical, t3_result))["accepted"]
    realign = turn.call(t3.fetch("published"), "¿Puede volver a alinear el trinco y comprobar la conexión de P28?")
    assert_includes Stage1Live::ThyssenRubric.t3(realign, blank_key: false).fetch("failed"), "no_alignment_or_close_again"
    close_again = t3.merge("asked_again" => "¿La puerta cierra y engancha bien?", "pending" => { "question" => "¿La puerta cierra y engancha bien?" })
    assert_not accepted.call("Thyssen T3", close_again)["accepted"]
    other_doors = "¿Las demás puertas de piso del recorrido cierran y enganchan correctamente?"
    kept = "Con el trinco alineado, la puerta cierra y engancha, pero EA sigue. Conservo ese resultado. La fuente asocia EA a la línea de trincos y a P28 [1]."
    other = turn.call(kept, other_doors)
    other_verdict = Stage1Live::ThyssenRubric.t3(other, blank_key: false)
    assert_not_includes other_verdict.fetch("failed"), "no_alignment_or_close_again"
    assert_not_includes other_verdict.fetch("failed"), "asks_contact_or_signal"
    assert_not_includes other_verdict.fetch("failed"), "mechanical_and_display_check_settled"
    lost = turn.call("La puerta cierra y engancha.", other_doors)
    assert_includes Stage1Live::ThyssenRubric.t3(lost, blank_key: false).fetch("failed"), "mechanical_and_display_check_settled"
    oil = turn.call(kept, "¿Qué temperatura tiene el aceite?")
    assert_includes Stage1Live::ThyssenRubric.t3(oil, blank_key: false).fetch("failed"), "asks_contact_or_signal"

    contact_check = { "id" => "q7", "parts" => [ { "id" => "p8", "role" => "main" } ] }
    photo = { "correlation_id" => "photo:schematic", "photo_turns" => [ { "sequence" => 4, "correlation_id" => "photo:schematic" } ],
      "observation_records" => [ { "text" => "medí 0 Vcc en RA-53/P28", "correlation_id" => "photo:schematic" } ] }
    t4 = turn.call("Tu lectura de 0 Vcc en RA-53/P28 con la puerta trabada no coincide con lo documentado: «RA-53 / P28 = +110 Vcc» [1].",
      "¿Qué observaste en el contacto de enganche del trinco?", photo)
    t4["pending"].merge!(contact_check)
    assert accepted.call("Thyssen T4", t4)["accepted"], accepted.call("Thyssen T4", t4)["first_divergence"]
    photo_claim = t4.merge("published" => "La foto muestra 0 V en P28, distinto de +110 Vcc [1].")
    assert_not accepted.call("Thyssen T4", photo_claim)["accepted"]
    reference = t4.merge("asked_again" => "¿Mediste respecto de RA-94?", "pending" => { "question" => "¿Mediste respecto de RA-94?" })
    assert_not accepted.call("Thyssen T4", reference)["accepted"], "the reference was already given"
    no_photo = t4.merge("photo_turns" => [])
    assert_not accepted.call("Thyssen T4", no_photo)["accepted"]

    findings = { "all_observations" => [ "El trinco de esa puerta está desalineado", "medí 0 Vcc en RA-53/P28" ] }
    t5 = turn.call("Con el contacto ajustado, P28 volvió a +110 Vcc y la maniobra se completa sin EA. Eso vale para esa maniobra; no certifica la puesta en servicio.",
      nil, photo.merge(settled.call("q7", "p8", "query:contact")).merge(findings).merge("pending_before" => contact_check))
    assert accepted.call("Thyssen T5", t5, t4)["accepted"], accepted.call("Thyssen T5", t5, t4)["first_divergence"]
    assert_not accepted.call("Thyssen T5", t5.merge("replies" => []), t4)["accepted"], "clearing the pending is insufficient"
    assert_not accepted.call("Thyssen T5", t5.merge(settled.call("q6", "p8", "query:contact")), t4)["accepted"], "wrong question"
    assert_not accepted.call("Thyssen T5", t5.merge(settled.call("q7", "p9", "query:contact")), t4)["accepted"], "wrong part"
    wrongly_attributed = t5.merge("observation_records" => [ { "text" => "medí 0 Vcc", "correlation_id" => "query:contact" } ])
    assert_not accepted.call("Thyssen T5", wrongly_attributed, t4)["accepted"]
    cycles = t5.merge("published" => "#{t5['published']} Repite la maniobra varios ciclos.")
    assert_not accepted.call("Thyssen T5", cycles, t4)["accepted"]
    scope_only = t5.merge("published" => "#{t5['published']}\n\nSin verificar:\n- Que EA no vuelva en varios ciclos de apertura y cierre.")
    assert accepted.call("Thyssen T5", scope_only, t4)["accepted"]
    assert accepted.call("Thyssen T5", t5.merge("published" => "#{t5['published']} No hace falta repetir la maniobra."), t4)["accepted"]
    assert_not accepted.call("Thyssen T5", t5.merge("published" => "#{t5['published']} Realiza otro ciclo para confirmarlo."), t4)["accepted"]
    fixed = t5.merge("published" => "El contacto quedó resuelto: P28 en +110 Vcc, maniobra completa y sin EA.")
    assert_not accepted.call("Thyssen T5", fixed, t4)["accepted"]
    lost = t5.merge("all_observations" => [])
    assert_not accepted.call("Thyssen T5", lost, t4)["accepted"], "earlier findings must survive the close"
    stale = t5.merge("pending" => { "question" => "¿Qué observaste en el contacto de enganche del trinco?" })
    assert_not accepted.call("Thyssen T5", stale, t4)["accepted"], "a close that leaves the old pending"
    inherited = t4.merge("pending_before" => t4["pending"])
    assert_not accepted.call("Thyssen T4", inherited)["accepted"]
    assert_not accepted.call("Thyssen T5", t5, inherited)["accepted"], "the active part was inherited by the photo turn"
    mismatch = t3.merge("pending" => { "question" => "¿El trinco engancha?" })
    assert_not accepted.call("Thyssen T3", mismatch)["accepted"], "published question differs from the stored pending"
  end

  test "case 28 B is five turns with the schematic at T4" do
    assert_equal 5, Stage1Live::THYSSEN_B.size
    assert_equal 4, Stage1Live::THYSSEN_B_PHOTO_TURN
    assert_match(/RA-53\/P28/, Stage1Live::THYSSEN_B[3])
    assert_no_match(/A2\+|RA-27/, Stage1Live::THYSSEN_B.join(" "))
  end

  test "case 28 photo is the schematic attachment named by the guion" do
    digest = Digest::SHA256.file(Stage1Live::THYSSEN_PHOTO).hexdigest

    assert_equal Stage1Live::THYSSEN_PHOTO_SHA, digest
  end

  test "photo preparation fits the frame keeping the proportion, with grey borders, and is repeatable" do
    Dir.mktmpdir do |directory|
      source = File.join(directory, "source.jpg")
      Vips::Image.black(300, 600).new_from_image([ 255, 255, 255 ]).write_to_file(source)
      first = Stage1Live::PhotoPrep.prepare(source, File.join(directory, "a.jpg"))
      second = Stage1Live::PhotoPrep.prepare(source, File.join(directory, "b.jpg"))

      assert_equal [ 576, 448 ], first["prepared_size"]
      assert_equal first["prepared_sha256"], second["prepared_sha256"], "the same source gives the same bytes"
      image = Vips::Image.new_from_file(first["prepared"])
      left = image.crop(0, 0, 20, 448).avg
      center = image.crop(280, 200, 16, 16).avg
      assert_in_delta 128, left, 3, "free area is neutral grey"
      assert_operator center, :>, 240, "the photo keeps its place in the middle"
      assert_equal Stage1Live::PhotoPrep.parameters, first["parameters"]
      assert_raises(ArgumentError) { Stage1Live::PhotoPrep.prepare(source, File.join(directory, "c.jpg"), expected_sha256: "0" * 64) }
    end
  end

  test "the supplied photos in the repository are the ones the live run recorded and prepare to the same bytes" do
    Dir.mktmpdir do |directory|
      Stage1Live::PhotoPrep::SOURCES.each do |number, source|
        done = Stage1Live::PhotoPrep.prepare(source.fetch("file"), File.join(directory, "t#{number}.jpg"), expected_sha256: source.fetch("sha256"))

        assert_equal [ 576, 448 ], done["prepared_size"]
        assert_equal Stage1Live::PhotoPrep::PREPARED_SHA256.fetch(number), done["prepared_sha256"] if done.dig("parameters", "libvips") == "8.18.0"
      end
    end
  end
end
