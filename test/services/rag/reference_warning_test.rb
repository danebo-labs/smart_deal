# frozen_string_literal: true

require "test_helper"

class Rag::ReferenceWarningTest < ActiveSupport::TestCase
  test "only a document whose designator and brand match the reported equipment is its own" do
    episode = named_episode
    own = chunk("manuals/zx9.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-own", "manuals/zx9.pdf", "Nadir", [ "ZX9" ]),
      row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert Rag::ReferenceWarning.confirmed_equipment?(episode, own)
      assert_not Rag::ReferenceWarning.confirmed_equipment?(episode, foreign)
      assert_equal [ "Nadir" ], Rag::ReferenceWarning.own_document_names(episode, [ own, foreign ])
    end
  end

  # Field pilot 2026-12-11: «Monarch Nice3000New» arrived as one identifier.
  # The word that carries the digits is the model the catalog lists.
  test "a reported name with the brand in front still matches the designator" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "Monarch Nice3000New" } ]
    doc = chunk("manuals/nice.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-nice", "manuals/nice.pdf", "Monarch", [ "NICE3000new" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert Rag::ReferenceWarning.confirmed_equipment?(episode, doc)
    end
  end

  # Field pilot 2026-12-11, afternoon: «Nice 3000 New» typed with spaces made
  # the equipment's own manual read as another variant's reference.
  test "a designator split by spaces is the same designator" do
    doc = chunk("manuals/nice.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-nice", "manuals/nice.pdf", "Monarch", [ "NICE3000new" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      [ "Nice 3000 New", "Monarch Nice 3000 New" ].each do |value|
        episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
        episode.identifiers = [ { "value" => value } ]
        assert Rag::ReferenceWarning.confirmed_equipment?(episode, doc), value
      end
      other = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
      other.identifiers = [ { "value" => "Nice 5000" } ]
      assert_not Rag::ReferenceWarning.confirmed_equipment?(other, doc)
    end
  end

  # The pilot's BL6 code list has no brand, and the technician named only
  # the controller (2026-12-10).
  test "a document naming the reported designator matches without a manufacturer" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "BL6" } ]
    own = chunk("manuals/bl6.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert Rag::ReferenceWarning.confirmed_equipment?(episode, own)
      assert_equal [ "Codes" ], Rag::ReferenceWarning.own_document_names(episode, [ own ])
    end
  end

  test "a reported manufacturer matches the document brand by alias and a different one does not" do
    doc = chunk("manuals/mcp7.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [ row("doc-mcp7", "manuals/mcp7.pdf", "Thyssen", [ "MCP7" ]) ] })

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert Rag::ReferenceWarning.confirmed_equipment?(designated("TKE", "MCP7"), doc)
      assert_not Rag::ReferenceWarning.confirmed_equipment?(designated("Schindler", "MCP7"), doc)
    end
  end

  test "the reference context tells the generator which documents are the reported equipment's own" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "BL6" } ]
    own = chunk("manuals/bl6.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]), row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    context = lambda do |chunks|
      BedrockRagService.allocate.send(:reference_context_text, nil, episode, documented_question: nil,
        raw_question: "Estoy viendo un BL6. El Er2", correlation_id: "turn:1", chunks: chunks)
    end

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert_includes context.call([ own, foreign ]), "La documentación «Codes» es el manual del equipo que informó el técnico."
      assert_not_includes context.call([ foreign ]), "es el manual del equipo que informó el técnico"
    end
  end

  # NICE3000New read as a model, not a controller (live replay 2026-12-11):
  # the reference route still treats its own manual as confirmed, so the
  # unconfirmed-reference filter keeps the guidance and the follow-up.
  test "the reference route confirms a turn whose documents are all the reported equipment's own" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.write_fact!("model", status: "known", value: "BL6", source: "user", correlation_id: "turn:1", at: Time.current.iso8601)
    own = chunk("manuals/bl6.pdf")
    foreign = chunk("manuals/other.pdf")
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]), row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    service = BedrockRagService.allocate

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert service.send(:reference_own_equipment?, episode, [ own ])
      assert_not service.send(:reference_own_equipment?, episode, [ own, foreign ])
      assert_not service.send(:reference_own_equipment?, episode, [])
    end
  end

  # Retrieval brings other manuals along; what decides applicability is what
  # the answer cites (field pilot 2026-12-11, Monarch Err48).
  test "an answer that cites only the reported equipment's manual rests on it" do
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: Time.current)
    episode.identifiers = [ { "value" => "BL6" } ]
    chunks = [ chunk("manuals/other.pdf"), chunk("manuals/bl6.pdf") ]
    catalog = Rag::DocumentIdentityCatalog.new({ "documents" => [
      row("doc-bl6", "manuals/bl6.pdf", nil, [ "BL6" ]), row("doc-other", "manuals/other.pdf", "Pylon", [ "QQ1" ])
    ] })
    service = BedrockRagService.allocate

    Rag::DocumentIdentityCatalog.with_catalog(catalog) do
      assert service.send(:rests_on_own_equipment?, episode, "El manual recomienda «revisar» [2].", chunks)
      assert_not service.send(:rests_on_own_equipment?, episode, "Según [1] y [2].", chunks)
      assert_not service.send(:rests_on_own_equipment?, episode, "Sin cita.", chunks)
    end
  end

  private

  def designated(manufacturer, designator)
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: now)
    episode.write_fact!("manufacturer", status: "known", value: manufacturer, source: "user", correlation_id: "turn:1", at: now.iso8601)
    episode.identifiers = [ { "value" => designator } ]
    episode
  end

  def named_episode
    now = Time.current
    episode = Rag::ActiveEpisode.open(correlation_id: "turn:1", now: now)
    episode.write_fact!(
      "manufacturer", status: "known", value: "Nadir", source: "user",
      correlation_id: "turn:1", at: now.iso8601
    )
    episode.identifiers = [ { "value" => "ZX9" } ]
    episode
  end

  def chunk(key)
    uri = "s3://bucket/#{key}"
    { content: "texto", location_uri: uri, metadata: { "original_source_uri" => uri } }
  end

  def row(document_id, key, brand, designators)
    {
      "account_id" => "1",
      "document_id" => document_id,
      "s3_key" => key,
      "display_name" => brand || "Codes",
      "brands" => [ brand ].compact,
      "designators" => designators,
      "confirmed" => true,
      "evidence_page" => 1,
      "evidence_text" => "texto de la placa",
      "role" => "equipment"
    }
  end
end
