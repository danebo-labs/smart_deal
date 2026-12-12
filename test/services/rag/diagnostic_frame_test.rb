# frozen_string_literal: true

require "test_helper"

class Rag::DiagnosticFrameTest < ActiveSupport::TestCase
  BODY = "AX1 abierto\nBX2 cerrado\nZX3 suelto"
  URI = "s3://bucket/bulk_chunks/1/abc/chunk_a.txt"

  setup do
    @now = Time.utc(2026, 11, 26, 12, 0, 0)
    Rag::DiagnosticFrame.reset_rejections!
  end

  test "an empty marco keeps the frame already stored" do
    episode = open_episode
    episode.frame = { "equip" => "unknown", "stage" => "identificacion", "cands" => [ { "uri" => URI, "page" => 12, "row" => 0 } ] }
    kept = episode.frame.deep_dup

    consume_text(episode, source(URI, BODY), "")
    assert_equal kept, episode.frame

    consume_text(episode, source(URI, BODY), "stage identificacion")
    assert_equal kept, episode.frame
    assert_empty Rag::DiagnosticFrame.rejections
  end

  test "unwrapped control commands are absent from published prose and do not mutate the frame" do
    episode = open_episode
    response = "Hallazgo de terreno.\n\nMarco:\ncand 1 0\nfijar 1 0 evidencia 1\nstage identificacion\n/marco\n\nSiguiente comprobación."
    published = Rag::DiagnosticFrame.consume!(episode: episode, text: response, chunks: [ source(URI, BODY) ], correlation_id: "seed")

    assert_equal "Hallazgo de terreno.\n\nSiguiente comprobación.", published
    assert_nil episode.frame
  end

  test "frame commands in a code fence are absent from published prose" do
    episode = open_episode
    response = "```\ncand 1 10\nstage identificacion\n```\n\nSi la cerradura del piso 5 pierde tensión, la cabina se detiene."
    published = Rag::DiagnosticFrame.consume!(episode: episode, text: response, chunks: [ source(URI, BODY) ], correlation_id: "seed")

    assert_equal "Si la cerradura del piso 5 pierde tensión, la cabina se detiene.", published
    assert_nil episode.frame
  end

  test "a candidate line may repeat the row after the index" do
    episode = open_episode
    frame = consume(episode, source(URI, BODY), "cand 1 0 | AX1 abierto")

    assert_equal [ URI, 0 ], frame["cands"].sole.values_at("uri", "row")
    assert_empty Rag::DiagnosticFrame.rejections

    again = consume(episode, source(URI, BODY), "cand 1 0\n| AX1 abierto extra\nstage identificacion")
    assert_equal [ URI, 0 ], again["cands"].sole.values_at("uri", "row")
    assert_equal "unknown", again["equip"]
    assert_empty Rag::DiagnosticFrame.rejections
  end

  test "a branch without a line in the chunk keeps the previous frame" do
    skip "la etiqueta de rama del generador está inactiva"
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunk = source(URI, BODY)
    accepted = consume(episode, chunk, "fijar 1 0 obs 0")
    assert_equal URI, accepted.dig("entry", "uri")

    Rag::DiagnosticFrame.reset_rejections!
    text = consume_text(episode, chunk, "rama 9 open obs 0\nZX3 suelto")
    assert_not_includes text, "<marco>"
    assert_equal accepted, episode.frame
    assert_equal 1, Rag::DiagnosticFrame.rejections["row_index"]
    assert_nil episode.frame["branches"]
  end

  test "a span that is not in the line is rejected without a pattern" do
    skip "la etiqueta de rama del generador está inactiva"
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunk = source(URI, "AX1  abierto\nBX2 cerrado")
    consume(episode, chunk, "fijar 1 0 obs 0")
    Rag::DiagnosticFrame.reset_rejections!

    consume_text(episode, chunk, "rama 0 open obs 0\nZX3 suelto")
    assert_nil episode.frame["branches"]
    assert_equal 1, Rag::DiagnosticFrame.rejections["span"]

    consume(episode, chunk, "rama 0 open obs 0\nAX1 abierto")
    branch = episode.frame["branches"].sole
    assert_equal [ 0, 0, "AX1 abierto".length, "open", 0 ], branch.values_at("line", "start", "len", "status", "obs")
    assert_nil branch["text"]
  end

  test "an observation from another turn can fix the entry" do
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunk = source(URI, BODY)

    frame = consume(episode, chunk, "fijar 1 0 obs 0", correlation_id: "query:now")
    assert_equal [ URI, 12, 0 ], frame["entry"].values_at("uri", "page", "row")
    assert_nil frame["entry"]["ref"]
    assert_nil frame["cands"]
  end

  test "unknown equipment with one candidate fixes a reference and several stay open" do
    episode = open_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    one = consume(episode, source(URI, BODY), "fijar 1 0 obs 0", correlation_id: "query:now")
    assert_equal true, one.dig("entry", "ref")
    assert_equal "unknown", one["equip"]

    episode = open_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunks = [ source(URI, BODY), source("s3://bucket/bulk_chunks/1/abc/chunk_b.txt", "BX2 cerrado") ]
    Rag::DiagnosticFrame.reset_rejections!
    text = <<~TAG
      cand 1 0
      cand 2 0
      fijar 1 0 obs 0
    TAG
    frame = consume(episode, chunks, text, correlation_id: "query:now")
    assert_nil frame["entry"]
    assert_equal 2, frame["cands"].size
    assert_equal 1, Rag::DiagnosticFrame.rejections["equipment_unknown"]
  end

  test "known equipment does not fix a reference only passage" do
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunk = source(URI, BODY).merge(reference_only: true)
    Rag::DiagnosticFrame.reset_rejections!

    frame = consume(episode, chunk, "fijar 1 0 obs 0")
    assert_equal "guidance", frame["equip"]
    assert_nil frame["entry"]
    assert_equal 1, Rag::DiagnosticFrame.rejections["other_equipment"]
  end

  test "a missing entry is read once and a second call does not download" do
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    episode.frame = {
      "equip" => "known", "stage" => "prueba",
      "entry" => { "uri" => URI, "page" => 12, "row" => 1 }
    }
    calls = 0
    reader = lambda { |key|
      calls += 1
      assert_equal "bulk_chunks/1/abc/chunk_a.txt", key
      BODY
    }

    first = Rag::DiagnosticFrame.attach_entry([], episode, downloader: reader)
    second = Rag::DiagnosticFrame.attach_entry([], episode, downloader: reader)

    assert_equal 1, calls
    assert_equal BODY, first.last[:content]
    assert_equal URI, first.last[:location_uri]
    assert_empty second
    assert_kind_of Integer, Rag::DiagnosticFrame.last_s3_ms
  end

  test "a reread chunk used to store the copied branch span" do
    skip "la etiqueta de rama del generador está inactiva"
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    episode.frame = {
      "equip" => "known", "stage" => "prueba",
      "entry" => { "uri" => URI, "page" => 12, "row" => 1 }
    }
    first = Rag::DiagnosticFrame.attach_entry([], episode, downloader: ->(*) { BODY })

    frame = consume(episode, first, "rama 1 open obs 0\nBX2 cerrado")
    assert_equal "BX2 cerrado".length, frame["branches"].sole["len"]
  end

  test "a generator branch tag does not write a branch" do
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "older")
    chunk = source(URI, BODY)
    accepted = consume(episode, chunk, "fijar 1 0 obs 0")
    Rag::DiagnosticFrame.reset_rejections!

    consume(episode, chunk, "rama 0 open obs 0\nAX1 abierto")

    assert_nil episode.frame["branches"]
    assert_equal accepted["entry"], episode.frame["entry"]
    assert_empty Rag::DiagnosticFrame.rejections
  end

  test "a cited candidate of the confirmed equipment becomes the entry" do
    episode = open_episode
    episode.facts["manufacturer"] = {
      "status" => "known", "value" => "Nadir", "source" => "user", "correlation_id" => "seed"
    }
    episode.identifiers = [ { "value" => "ZX9" } ]
    uri = "s3://bucket/manuals/zx9.pdf"
    episode.frame = candidate_frame(uri)
    chunk = cited_source(uri)

    with_identity(uri, "Nadir", [ "ZX9" ]) do
      Rag::DiagnosticFrame.consume!(episode: episode, text: "El manual indica el punto [1].", chunks: [ chunk ])
    end

    assert_equal [ uri, 12, 0 ], episode.frame["entry"].values_at("uri", "page", "row")
    assert_nil episode.frame["entry"]["ref"]
    assert_nil episode.frame["cands"]
    assert_equal "known", episode.frame["equip"]
  end

  test "a cited candidate of another equipment stays a candidate" do
    episode = open_episode
    episode.facts["manufacturer"] = {
      "status" => "known", "value" => "Pylon", "source" => "user", "correlation_id" => "seed"
    }
    episode.identifiers = [ { "value" => "QQ1" } ]
    uri = "s3://bucket/manuals/zx9.pdf"
    episode.frame = candidate_frame(uri)

    with_identity(uri, "Nadir", [ "ZX9" ]) do
      Rag::DiagnosticFrame.consume!(episode: episode, text: "El manual indica el punto [1].", chunks: [ cited_source(uri) ])
    end

    assert_nil episode.frame["entry"]
    assert_equal uri, episode.frame["cands"].sole["uri"]
  end

  test "unknown equipment fixes one cited candidate as a reference and leaves two open" do
    episode = open_episode
    uri = "s3://bucket/manuals/zx9.pdf"
    episode.frame = candidate_frame(uri)

    Rag::DiagnosticFrame.consume!(episode: episode, text: "El manual indica el punto [1].", chunks: [ cited_source(uri) ])
    assert_equal true, episode.frame.dig("entry", "ref")
    assert_equal "unknown", episode.frame["equip"]
    assert_nil episode.frame["cands"]

    episode = open_episode
    other = "s3://bucket/manuals/other.pdf"
    episode.frame = {
      "equip" => "unknown", "stage" => "identificacion",
      "cands" => [ { "uri" => uri, "page" => 12, "row" => 0 }, { "uri" => other, "page" => 4, "row" => 0 } ]
    }
    Rag::DiagnosticFrame.consume!(
      episode: episode, text: "El manual indica el punto [1].",
      chunks: [ cited_source(uri), cited_source(other) ]
    )
    assert_nil episode.frame["entry"]
    assert_equal 2, episode.frame["cands"].size
  end

  test "the frame and a reading stay inside the episode cap" do
    episode = known_episode
    episode.append_observation!("AX1 en 12", correlation_id: "seed")
    episode.append_observation!("la hoja no cierra", correlation_id: "seed")
    episode.append_identifier!("AX1", correlation_id: "seed")
    episode.append_identifier!("hoja", correlation_id: "seed")
    episode.excerpts = [ { "text" => "BX2" } ]
    episode.frame = { "equip" => "known", "stage" => "prueba" }
    skeleton = episode.serial_hash.compact
    skeleton.delete("excerpts")
    skeleton.delete("checks")
    skeleton["conflicts"] = []
    skeleton["observations"] = [ { "text" => "AX1 en 12", "correlation_id" => "seed" } ]
    skeleton["replies"] = [ { "id" => "r1", "text" => "" } ]
    overflow = Rag::ActiveEpisode.max_bytes - JSON.generate(skeleton).bytesize
    episode.replies = [ { "id" => "r1", "text" => "y" * (overflow + 40) } ]

    stored = episode.to_h

    assert_equal "known", stored.dig("frame", "equip")
    assert_equal [ "AX1 en 12" ], stored["observations"].pluck("text")
    assert_nil stored["excerpts"]
    assert_equal [ "AX1" ], stored["identifiers"].pluck("value")
    assert_operator JSON.generate(stored).bytesize, :<=, Rag::ActiveEpisode.max_bytes
  end

  test "the frame is read and written even when FIELD_CHECK_OUTCOME is false" do
    episode = open_episode
    episode.frame = { "equip" => "known", "stage" => "prueba" }
    assert_equal "known", episode.to_h.dig("frame", "equip")
    assert_equal Rag::ActiveEpisode::FRAME_MAX_BYTES, Rag::ActiveEpisode.max_bytes

    episode.append_observation!("AX1 en 12", correlation_id: "older")
    episode.frame = {
      "equip" => "known", "stage" => "prueba",
      "entry" => { "uri" => URI, "page" => 12, "row" => 1 }
    }
    calls = 0
    listed = Rag::DiagnosticFrame.attach_entry([], episode, downloader: ->(*) { calls += 1; BODY })
    assert_equal 1, calls
    assert_equal BODY, listed.last[:content]
  end

  private

  def open_episode
    Rag::ActiveEpisode.open(correlation_id: "seed", now: @now)
  end

  def known_episode
    episode = open_episode
    episode.facts["manufacturer"] = {
      "status" => "known", "value" => "AX1", "source" => "user", "correlation_id" => "seed"
    }
    episode
  end

  def source(uri, body, page: 12)
    {
      content: body,
      location_uri: uri,
      metadata: { "page_number" => page, "canonical_name" => File.basename(uri) }
    }
  end

  def consume(episode, chunks, inner, correlation_id: "seed")
    consume_text(episode, chunks, inner, correlation_id: correlation_id)
    episode.frame
  end

  def candidate_frame(uri)
    { "equip" => "unknown", "stage" => "identificacion", "cands" => [ { "uri" => uri, "page" => 12, "row" => 0 } ] }
  end

  def cited_source(uri)
    source(uri, BODY).tap { |chunk| chunk[:metadata]["original_source_uri"] = uri }
  end

  def with_identity(uri, brand, designators)
    key = uri.delete_prefix("s3://bucket/")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ {
      "account_id" => "1", "document_id" => "doc-#{brand}", "s3_key" => key,
      "display_name" => brand, "brands" => [ brand ], "designators" => designators,
      "confirmed" => true, "evidence_page" => 1, "evidence_text" => "texto de la placa",
      "role" => "equipment"
    } ] })
    Rag::DocumentIdentityCatalog.with_catalog(catalog) { yield }
  end

  def consume_text(episode, chunks, inner, correlation_id: "seed")
    Rag::DiagnosticFrame.consume!(
      episode: episode,
      text: "Prosa.\n<marco>\n#{inner.strip}\n</marco>",
      chunks: chunks.is_a?(Array) ? chunks : [ chunks ],
      correlation_id: correlation_id
    )
  end
end
