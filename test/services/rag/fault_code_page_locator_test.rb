# frozen_string_literal: true

require "test_helper"

# Production cases 99 to 102 (2026-12-11): the row of the reported code was
# missing from Retrieve's results («error 42» for Err42; Err41, Err02), and
# the answer said the documentation did not have it.
class Rag::FaultCodePageLocatorTest < ActiveSupport::TestCase
  BUCKET = KbDocument::KB_BUCKET
  LISTING = "bulk_chunks/1/listing"
  MANUAL = "bulk_chunks/1/manual"
  LISTING_SOURCE = "s3://#{BUCKET}/bulk_uploads/1/fallas.pdf".freeze
  MANUAL_SOURCE = "s3://#{BUCKET}/bulk_uploads/1/manual.pdf".freeze

  # Chunk folders in memory; download_head honours the byte count.
  class Store
    attr_reader :heads

    def initialize(files)
      @files = files
      @heads = 0
    end

    def list_keys(prefix:)
      @files.keys.select { |key| key.start_with?(prefix) }
    end

    def download(key)
      @files[key]&.b
    end

    def download_head(key, bytes:)
      @heads += 1
      @files[key]&.b&.byteslice(0, bytes)
    end
  end

  # Answers with the pages it was given and keeps each request.
  class Client
    attr_reader :requests

    def initialize(pages)
      @pages = pages
      @requests = []
    end

    def messages
      self
    end

    def create(**payload)
      @requests << payload
      { "content" => [ { "type" => "tool_use", "name" => "locate_pages", "input" => { "row_pages" => @pages } } ],
        "usage" => { "input_tokens" => 120, "output_tokens" => 40 } }
    end
  end

  setup do
    @account_id = accounts(:legacy).id.to_s
    @files = {}
    page(LISTING, 5, 1, LISTING_SOURCE, "S10 — Códigos Err01–Err04", "Err01, Err02, Err03, Err04, sobrecorriente aceleración", "| Err02 | Sobrecorriente durante la aceleración |")
    page(LISTING, 16, 1, LISTING_SOURCE, "S10 — Códigos Err39–Err43", "Err39, Err40, Err41, Err42, Err43", "| Err42 | Desconexión de cerradura de puerta |")
    page(LISTING, 16, 2, LISTING_SOURCE, "continuación", "nivel 5A", "Solución: compruebe la cerradura de puerta de piso.")
    page(MANUAL, 166, 1, MANUAL_SOURCE, "S6 — Terminales", "terminales salida, contactor RUN", "Tabla de terminales")
    page(MANUAL, 166, 3, MANUAL_SOURCE, "continuación", "F5-37, X25, circuito de seguridad, bloqueo de puerta", "F5-37 función de X25")
    @store = Store.new(@files)
  end

  test "the index line keeps every chunk's terms of a page" do
    pages = Rag::FaultCodePageIndex.new(store: @store).pages(MANUAL)

    assert_equal [ 166 ], pages.map(&:page)
    assert_includes pages.sole.line, "contactor RUN"
    assert_includes pages.sole.line, "F5-37, X25, circuito de seguridad"
    assert_equal 1, pages.sole.line.scan("S6 — Terminales").size
  end

  test "the index reads only each chunk's header" do
    Rag::FaultCodePageIndex.new(store: @store).pages(LISTING)

    assert_equal 3, @store.heads
  end

  test "the reported code's row page joins the evidence from the listing's own folder" do
    client = Client.new([ { "document" => "D1", "page" => 16 } ])

    result = locator(client).call(code: "error 42", equipment: [ "MONARCH" ], observations: [ "Quedó detenido en el piso 5." ],
      chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

    assert_equal %w[chunk_p16_1.txt chunk_p16_2.txt], result.chunks.map { |chunk| chunk[:location_uri].split("/").last }
    assert_includes result.chunks.first[:content], "Desconexión de cerradura de puerta"
    assert_equal 16, result.chunks.first[:metadata]["page_number"]
    assert_equal [ "D1 p16" ], result.trace["row_pages"]
    request = client.requests.sole
    text = request[:messages].sole[:content].pluck(:text).join("\n")
    assert_includes text, "D1 p16: S10 — Códigos Err39–Err43 | Err39, Err40, Err41, Err42, Err43, nivel 5A"
    assert_includes text, "Código reportado: «error 42»"
    assert_equal({ type: "ephemeral" }, request[:messages].sole[:content].first[:cache_control])
  end

  test "a page that is not in the index is never read" do
    result = locator(Client.new([ { "document" => "D1", "page" => 99 }, { "document" => "D7", "page" => 16 } ]))
      .call(code: "Err77", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

    assert_empty result.chunks
    assert_empty result.trace["row_pages"]
  end

  test "a chunk whose sidecar names another document is dropped" do
    @files["#{LISTING}/chunk_p16_1.txt.metadata.json"] = sidecar(MANUAL_SOURCE, 16)

    result = locator(Client.new([ { "document" => "D1", "page" => 16 } ]))
      .call(code: "Err42", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

    assert_equal [ "chunk_p16_2.txt" ], result.chunks.map { |chunk| chunk[:location_uri].split("/").last }
  end

  test "reference-only evidence offers no document and Haiku is not called" do
    client = Client.new([ { "document" => "D1", "page" => 16 } ])
    chunk = retrieved(LISTING, 7, LISTING_SOURCE).merge(identity_applicability: "reference_only")

    result = locator(client).call(code: "Err42", equipment: [], observations: [], chunks: [ chunk ])

    assert_equal "no_documents", result.trace["result"]
    assert_empty client.requests
  end

  test "a document the catalog proves joins the documents shown" do
    upload = BulkUpload.create!(sha256: SecureRandom.hex(32), original_filename: "m.pdf", status: "complete")
    document = KbDocument.create!(account: accounts(:legacy), s3_key: "bulk_uploads/1/manual.pdf", display_name: "Manual",
      document_uid: SecureRandom.uuid, aliases: [])
    BulkUploadAsset.create!(bulk_upload: upload, kb_document: document, custom_id: SecureRandom.hex(6),
      sha256: SecureRandom.hex(32), filename: "manual.pdf", status: "complete", s3_key: document.s3_key, chunks_s3_prefix: MANUAL)
    client = Client.new([])

    result = locator(client).call(code: "Err42", equipment: [], observations: [],
      chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ], catalog_documents: [ document ])

    assert_equal %w[D1 D2], result.trace["documents"].pluck("label")
    text = client.requests.sole[:messages].sole[:content].first[:text]
    assert_includes text, "D2 = Manual"
    assert_includes text, "D2 p166:"
  end

  test "a short listing keeps its pages when a long manual fills the index" do
    stub_const(Rag::FaultCodePageLocator, :MAX_INDEX_CHARS, 400) do
      upload = BulkUpload.create!(sha256: SecureRandom.hex(32), original_filename: "m.pdf", status: "complete")
      document = KbDocument.create!(account: accounts(:legacy), s3_key: "bulk_uploads/1/manual.pdf", display_name: "Manual",
        document_uid: SecureRandom.uuid, aliases: [])
      BulkUploadAsset.create!(bulk_upload: upload, kb_document: document, custom_id: SecureRandom.hex(6),
        sha256: SecureRandom.hex(32), filename: "manual.pdf", status: "complete", s3_key: document.s3_key, chunks_s3_prefix: MANUAL)
      40.times { |index| page(MANUAL, 200 + index, 1, MANUAL_SOURCE, "Capítulo", "término largo #{index} " * 3, "texto") }
      client = Client.new([])

      locator(client).call(code: "Err42", equipment: [], observations: [],
        chunks: [ retrieved(MANUAL, 166, MANUAL_SOURCE), retrieved(LISTING, 7, LISTING_SOURCE) ], catalog_documents: [ document ])

      text = client.requests.sole[:messages].sole[:content].first[:text]
      assert_includes text, "D2 p16:"
      assert_operator text.scan(/^D1 p/).size, :<, 41
    end
  end

  # Live replay 2026-12-12 (kone_2014_label_alone): the technician read only
  # the label of the row. The listing's index line names the codes that head
  # its groups («fault 110»), Haiku found no page and the answer said the
  # documentation did not have it.
  test "the index keeps the labels that head each page's table rows" do
    drive_listing
    pages = Rag::FaultCodePageIndex.new(store: @store).pages(LISTING)

    assert_equal %w[err02], pages.find { |row| row.page == 5 }.rows
    assert_equal %w[3005 1012 2014], pages.find { |row| row.page == 30 }.rows
    assert_not_includes pages.find { |row| row.page == 30 }.line, "2014"
  end

  test "a label no index line names is found where it heads a table row" do
    drive_listing
    client = Client.new([])

    [ "2014", "error 2014" ].each do |code|
      result = locator(client).call(code: code, equipment: [ "V3F16L" ], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

      assert_equal [ "chunk_p30_1.txt" ], result.chunks.map { |chunk| chunk[:location_uri].split("/").last }, code
      assert_equal [ "D1 p30" ], result.trace["row_pages"]
      assert_equal true, result.trace["row_label"]
    end
  end

  test "the pages Haiku chose stay, and a label that heads rows on many pages names none" do
    drive_listing
    3.times { |index| page(LISTING, 40 + index, 1, LISTING_SOURCE, "Parámetros", "parámetros", "| 7 | Tiempo de puerta |") }
    chosen = locator(Client.new([ { "document" => "D1", "page" => 16 } ]))
      .call(code: "2014", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])
    spread = locator(Client.new([])).call(code: "7", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])
    absent = locator(Client.new([])).call(code: "2031", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

    assert_equal [ "D1 p16" ], chosen.trace["row_pages"]
    assert_nil chosen.trace["row_label"]
    [ spread, absent ].each do |result|
      assert_empty result.chunks
      assert_empty result.trace["row_pages"]
      assert_nil result.trace["row_label"]
    end
  end

  test "a failed request leaves the evidence as it was" do
    client = Client.new([])
    def client.create(**) = raise(IOError, "connection reset")

    result = locator(client).call(code: "Err42", equipment: [], observations: [], chunks: [ retrieved(LISTING, 7, LISTING_SOURCE) ])

    assert_empty result.chunks
    assert_equal "unavailable", result.trace["result"]
  end

  private

  def locator(client)
    Rag::FaultCodePageLocator.new(store_for: ->(_bucket) { @store }, client: client, correlation_id: "query:t")
  end

  def drive_listing
    page(LISTING, 30, 1, LISTING_SOURCE, "S10 — Drive fault codes", "fault 109, fault 110, position lost, heatsink temperature",
      "**Fault 109 — Position**\n\n| Subcode | Description | Reason |\n|---|---|---|\n| 3005 | Position lost | Too big position update |\n" \
      "| 1012 | 77U/N active at same time | Both 77U/N active at same time |\n\n**Fault 110 — Drive Temperature**\n\n" \
      "| Subcode | Description | Reason |\n|---|---|---|\n| 2014 | Heatsink temperature limit exceeded | Ambient temperature too high |")
    @store = Store.new(@files)
  end

  def page(prefix, number, part, source, title, terms, body)
    key = "#{prefix}/chunk_p#{number}_#{part}.txt"
    @files[key] = "[DOCUMENT: x.pdf]\n[SOURCE_URI: #{source}]\n[SEARCH_ALIASES: #{terms}]\n\n#{title}\n\n#{body}\n"
    @files["#{key}.metadata.json"] = sidecar(source, number)
  end

  def sidecar(source, number)
    JSON.generate("metadataAttributes" => { "original_source_uri" => source, "account_id" => @account_id, "page_number" => number,
      "canonical_name" => File.basename(source, ".pdf") })
  end

  def retrieved(prefix, number, source)
    { content: "pasaje", location_uri: "s3://#{BUCKET}/#{prefix}/chunk_p#{number}_1.txt", identity_applicability: "compatible",
      metadata: { "original_source_uri" => source, "account_id" => @account_id, "page_number" => number,
        "canonical_name" => File.basename(source, ".pdf") } }
  end

  def stub_const(owner, name, value)
    original = owner.const_get(name)
    owner.send(:remove_const, name)
    owner.const_set(name, value)
    yield
  ensure
    owner.send(:remove_const, name)
    owner.const_set(name, original)
  end
end
