# frozen_string_literal: true

require "test_helper"

# A fault-code turn: the located row pages go first in the evidence, pass the
# same identity scope as the retrieved chunks, and replace a retrieved copy.
class BedrockRagServiceFaultCodePagesTest < ActiveSupport::TestCase
  Located = Struct.new(:chunks) do
    def call(**)
      Rag::FaultCodePageLocator::Result.new(chunks: chunks, trace: { "result" => "located" })
    end
  end

  setup do
    @account = accounts(:legacy)
    @service = BedrockRagService.new(account: @account)
    @service.instance_variable_set(:@companion_code_search,
      Rag::FaultCodeRetrieval::Result.new(query: "MONARCH error 42", trigger: "code_reported_this_turn", code: "error 42",
        equipment: [ "MONARCH" ], observations: []))
    @episode = { "v" => 1, "episode_id" => "ep-m42", "updated_at" => Time.current.iso8601, "facts" => {
      "manufacturer" => { "status" => "known", "source" => "user", "value" => "MONARCH", "correlation_id" => "query:t1" }
    } }
  end

  test "the row page goes first and a retrieved copy is not repeated" do
    row = passage("Monarch nice 3000 fallas-1", 16, "Err42 Desconexión de cerradura de puerta")
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06"), row.merge(score: 0.4) ]

    result = with_located([ row.merge(score: 1.0) ]) { pages(retrieved) }

    assert_equal [ 16, 7 ], result.map { |chunk| chunk[:metadata]["page_number"] }
    assert_equal "compatible", result.first[:identity_applicability]
  end

  test "a located page of another maker's manual stays out" do
    foreign = passage("Otis GEN2 fault codes", 3, "Err42 en otro equipo")
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06") ]

    result = with_located([ foreign ]) { pages(retrieved) }

    assert_equal [ 7 ], result.map { |chunk| chunk[:metadata]["page_number"] }
  end

  test "without located pages the evidence is unchanged" do
    retrieved = [ passage("Monarch nice 3000 fallas-1", 7, "Err05 Err06") ]

    assert_equal retrieved, with_located([]) { pages(retrieved) }
  end

  # Pilot case 107 (2026-12-12): a job that names only its drive takes the
  # reference route. The row is read from the drive's own listing, not from
  # the other equipment's manuals the search returned.
  test "a job that names only its drive reads the row from the listing the catalog proves" do
    key = "bulk_uploads/3/2026-08-24/codigos de falla v3f.pdf"
    uid = SecureRandom.uuid
    document = KbDocument.create!(account: @account, s3_key: key, display_name: "codigos de falla v3f", document_uid: uid, aliases: [])
    entry = { "account_id" => @account.id.to_s, "document_id" => uid, "s3_key" => key, "display_name" => "codigos de falla v3f",
      "brands" => [ "KONE" ], "designators" => [ "V3F16L" ], "confirmed" => true, "role" => "component",
      "evidence_page" => 1, "evidence_text" => "KONE V3F16L Drive FAULT CODES" }
    episode = { "v" => 1, "episode_id" => "ep-v3f", "updated_at" => Time.current.iso8601, "facts" => {
      "controller" => { "status" => "known", "source" => "user", "value" => "V3F16L", "correlation_id" => "query:t1" }
    } }
    source = "s3://#{KbDocument::KB_BUCKET}/#{key}"
    row = { content: "Fault 118 — Shaft Setup", score: 1.0,
      location_uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/3/abc/chunk_p2_1.txt",
      metadata: { "account_id" => @account.id.to_s, "canonical_name" => "codigos de falla v3f",
        "original_filename" => "codigos de falla v3f.pdf", "original_source_uri" => source, "page_number" => 2 } }
    foreign = passage("Monarch nice 3000 fallas-1", 9, "Err18")
    retrieved = [ foreign ]
    offered = nil
    locator = Object.new
    locator.define_singleton_method(:call) do |**arguments|
      offered = arguments
      Rag::FaultCodePageLocator::Result.new(chunks: [ row, foreign.merge(score: 1.0) ], trace: { "result" => "located" })
    end
    @service.define_singleton_method(:fault_code_page_locator) { |*| locator }

    result = Rag::DocumentIdentityCatalog.with_catalog(Rag::DocumentIdentityCatalog.new({ "documents" => [ entry ] })) do
      @service.send(:with_proven_fault_code_pages, retrieved, episode: episode, correlation_id: "query:t1",
        attribution: { account_id: @account.id })
    end

    assert_equal [ document ], offered.fetch(:catalog_documents)
    assert_empty offered.fetch(:chunks)
    assert_equal [ 2, 9 ], result.map { |chunk| chunk[:metadata]["page_number"] }
  end

  test "a job whose labels the catalog does not prove keeps the retrieved evidence and reads no listing" do
    retrieved = [ passage("Monarch nice 3000 fallas-1", 9, "Err18") ]
    episode = { "v" => 1, "episode_id" => "ep-x", "updated_at" => Time.current.iso8601, "facts" => {
      "controller" => { "status" => "known", "source" => "user", "value" => "ZX900", "correlation_id" => "query:t1" }
    } }
    @service.define_singleton_method(:fault_code_page_locator) { |*| raise "the locator must not run" }

    result = @service.send(:with_proven_fault_code_pages, retrieved, episode: episode, correlation_id: "query:t1",
      attribution: { account_id: @account.id })

    assert_equal retrieved, result
  end

  private

  def pages(chunks)
    identity = Rag::EquipmentIdentity.from_episode(@episode)
    @service.send(:with_fault_code_pages, chunks, identity: identity, episode: @episode, correlation_id: "query:t1",
      attribution: { account_id: @account.id })
  end

  def with_located(chunks)
    locator = Located.new(chunks)
    @service.define_singleton_method(:fault_code_page_locator) { |*| locator }
    yield
  end

  def passage(name, page, text)
    source = "s3://#{KbDocument::KB_BUCKET}/bulk_uploads/1/#{name}.pdf"
    { content: text, score: 0.5, location_uri: "s3://#{KbDocument::KB_BUCKET}/bulk_chunks/1/#{name.parameterize}/chunk_p#{page}_1.txt",
      metadata: { "account_id" => @account.id.to_s, "canonical_name" => name, "original_filename" => "#{name}.pdf",
        "original_source_uri" => source, "page_number" => page } }
  end
end
