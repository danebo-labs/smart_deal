# frozen_string_literal: true

require "test_helper"

class BatchChunkingPromptTest < ActiveSupport::TestCase
  def prompt
    @prompt ||= BatchChunkingPrompt::SYSTEM_BLOCKS.first.fetch(:text)
  end

  test "declares a contract version and a stable prompt fingerprint" do
    assert_equal "field_records_v9", BatchChunkingPrompt::INGESTION_CONTRACT_VERSION
    assert_match(/\A[0-9a-f]{64}\z/, BatchChunkingPrompt.prompt_fingerprint_sha256)
    assert_equal BatchChunkingPrompt.prompt_fingerprint_sha256,
                 Digest::SHA256.hexdigest(BatchChunkingPrompt::SYSTEM_BLOCKS.pluck(:text).join("\n"))
  end

  test "diagram rules require a component and its voltage label on the same line" do
    assert_includes prompt, "FOTOCELULA — 220V"
    assert_match(/Never leave the component in one\s+bullet and its value in another/, prompt)
  end

  test "diagram rules forbid a 1:1 component assignment on shared or chained terminals" do
    assert_includes prompt, "A numbered terminal block is NOT a 1:1 component list"
    assert_match(/2-pole device lands on two terminals/, prompt)
    assert_match(/emit the terminal RANGE with the shared chain/, prompt)
    assert_match(/per-terminal assignment REQUIRES_FIELD_VERIFICATION/, prompt)
    assert_match(/Never split a shared chain into one component per terminal/, prompt)
  end

  test "a drawn relation is stated and a legibility limit is not a document absence" do
    assert_match(/A relation the figure draws between printed labels .* is evidence/m, prompt)
    assert_match(/Never write that the\s+page does not indicate a relation the figure draws/, prompt)
    assert_match(/"illegible in this rendering" \+ REQUIRES_FIELD_VERIFICATION,\s+never "not indicated"/, prompt)
    assert_match(/Transcribe every legible printed label of a figure/, prompt)
    assert_match(/not described by its title or brand alone/, prompt)
  end

  test "a printed table stays a compact table" do
    assert_includes prompt, "Use compact tables `| ID | Function | Connection | Voltage |` where useful."
    assert_not_includes prompt, "header by header"
    assert_not_includes prompt, "Do not merge two adjacent cells"
  end

  test "each fragment of a table retains its governing label and column headers" do
    assert_match(/visible identifying label verbatim with the\s+rows it governs/, prompt)
    assert_match(/repeat the applicable label and column headers in\s+every chunk containing those rows/, prompt)
    assert_match(/Proximity alone does not establish\s+which rows a label governs/, prompt)
  end

  test "printed headings and examples stay in the chunk body" do
    assert_match(/classification, not text to insert/, prompt)
    assert_match(/Do not write\s+that label unless the page prints it/, prompt)
    assert_match(/opening lines of this page are the opening lines of its first chunk/, prompt)
    assert_match(/Do not add a heading, a safety note/, prompt)
    assert_match(/sentence marked as an example stays an example/, prompt)
    assert_match(/Omit the record\s+rather than turn that example into a general instruction/, prompt)
  end

  test "section identity is declared only from a visible section heading" do
    assert_includes prompt, "SECTION IDENTITY (multi-brand compendia)"
    assert_includes prompt, "section_identity"
    assert_match(/ONLY when THIS page visibly opens a new/, prompt)
    assert_match(/Copy it verbatim from visible text\. NEVER infer it/, prompt)
    assert_match(/omit the key/, prompt)
    assert_match(/it never changes\s+`document_name`/, prompt)
  end

  test "system prompt declares PAGE ROLE section with ANCHOR/CONTENT rules" do
    assert_includes prompt, "PAGE ROLE"
    assert_includes prompt, "ANCHOR_PAGE"
    assert_includes prompt, "CONTENT_PAGE"
    assert_includes prompt, "ANCHOR_PAGE only for multi-page parses"
  end

  test "S0 chunks[0] rule is scoped to no-tag or ANCHOR_PAGE and excludes CONTENT_PAGE" do
    assert_includes prompt, "chunks[0].text MUST contain the S0 — DOCUMENT IDENTIFICATION section"
    assert_match(/ONLY when there is no "Page role:" tag.*ANCHOR_PAGE/m, prompt)
    assert_match(/When the tag is CONTENT_PAGE, omit S0 entirely/, prompt)
  end

  test "system prompt ties summary/companion_offer exceptions to CONTENT_PAGE role" do
    assert_includes prompt, "Exception for per-page parses: CONTENT_PAGE role omits summary"
    assert_includes prompt, "Exception for per-page parses: CONTENT_PAGE role omits companion_offer"
  end

  test "anchor page instruction injects ANCHOR_PAGE role tag" do
    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 1, total_pages: 5, filename: "m.pdf", anchor: true
    ).last.fetch(:text)
    assert_includes instruction, "Page role: ANCHOR_PAGE"
    assert_not_includes instruction, "Page role: CONTENT_PAGE"
  end

  test "content page instruction injects CONTENT_PAGE role tag" do
    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 3, total_pages: 5, filename: "m.pdf", anchor: false
    ).last.fetch(:text)
    assert_includes instruction, "Page role: CONTENT_PAGE"
    assert_not_includes instruction, "Page role: ANCHOR_PAGE"
  end

  test "page_user_content defaults to CONTENT_PAGE when anchor not specified" do
    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 10, total_pages: 24, filename: "m.pdf"
    ).last.fetch(:text)
    assert_includes instruction, "Page role: CONTENT_PAGE"
  end

  test "preserves mid-section page continuations" do
    assert_includes prompt, "PAGE CONTINUATION"
    assert_includes prompt, "NEVER drop that content"
    assert_includes prompt, "(continuación de página anterior)"

    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 10, total_pages: 24, filename: "m.pdf"
    ).last.fetch(:text)
    assert_not_includes instruction, "begins mid-section"
    assert_not_includes instruction, "never drop it"
    assert_includes instruction, "The attached document is exactly the page to extract."
    assert_includes instruction, "10 is the PDF page index."
    assert_includes instruction, "24 is the number of pages in the PDF."
    assert_includes instruction, "A printed folio may differ from that index."
  end

  test "system prompt enforces exact document_name match when Document name hint is present" do
    assert_includes prompt, "Document name hint: <name>"
    assert_match(/document_name.*MUST equal exactly.*<name>/m, prompt)
    assert_includes prompt, "no reformatting, no\ncreative rewriting"
    assert_match(/applies to all page roles.*CONTENT_PAGE/m, prompt)
  end

  test "system prompt rejects page-specific document_name for CONTENT_PAGE without hint" do
    assert_match(/When no `Document name hint:` is present.*whole-file manual\n\s+identity/m, prompt)
    assert_includes prompt, "do NOT use chapter, section, page heading"
    assert_match(/page-specific topic titles as the\s+document name/m, prompt)
  end

  test "page_user_content includes document_name_hint verbatim in user instruction" do
    hint = "Manual Plataforma Tijera Operación Controles"
    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 3, total_pages: 5, filename: "m.pdf",
      document_name_hint: hint, anchor: false
    ).last.fetch(:text)
    assert_includes instruction, "Document name hint: #{hint}"
    assert_includes instruction, "Page role: CONTENT_PAGE"
  end

  test "page_user_content omits document_name_hint line when hint is nil" do
    instruction = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 2, total_pages: 5, filename: "m.pdf",
      document_name_hint: nil, anchor: false
    ).last.fetch(:text)
    assert_not_includes instruction, "Document name hint:"
  end

  test "types test-section steps as FUNCTIONAL_TEST and forbids restated results" do
    assert_includes prompt, "INSIDE a functional-test section"
    assert_includes prompt, "k=FUNCTIONAL_TEST"
    assert_includes prompt, "NEVER restate the action's intent as its result"
  end

  test "preserves source modality and action verbs" do
    assert_includes prompt, "Preserve the source's exact modality and action verbs"
    assert_includes prompt, '"Check", "avoid"'
    assert_includes prompt, '"may", and "must" are not interchangeable'
  end

  test "does not infer PPE certificates or stop conditions" do
    assert_includes prompt, "Do not add PPE, helmets, harnesses, certificates"
    assert_match(/unless the visible source\s+explicitly requires them/, prompt)
    assert_includes prompt, "A standard mentioned by the source is informational"
  end

  test "uses field verification only for observed uncertainty" do
    assert_includes prompt, "illegible text or images"
    assert_includes prompt, "ambiguous value or identity"
    assert_includes prompt, "partial input"
    assert_includes prompt, "truncated output"
    assert_includes prompt, "never authorizes creating an action"
  end

  test "requests atomic field records without model-generated identifiers" do
    assert_includes prompt, '"field_records"'
    assert_includes prompt, "# FIELD-SAFETY EVIDENCE RECORDS"
    assert_includes prompt, "independently verifiable record per result"
    assert_includes prompt, "Omit absent optional keys and record IDs. Rails creates IDs"
    assert_includes prompt, "Never emit a field_record without ev"
    assert_includes prompt, "Never merge opposing states or separate results"
  end

  test "requires explicit paired stop-work evidence" do
    assert_includes prompt, "STOP_WORK_CONDITION requires both sw elements"
    assert_includes prompt, "from the same visible fragment"
    assert_includes prompt, "otherwise use another type"
    assert_includes prompt, "Conditional operating-limit statements are STOP_WORK_CONDITION"
    assert_includes prompt, "exceeding the limit requires lifting"
    assert_includes prompt, "non-driving recovery method"
  end

  test "keeps records with their semantic chunk" do
    assert_includes prompt, "Records belong in the same semantic chunk"
    assert_includes prompt, "Do not create a separate one-sentence chunk"
    assert_includes prompt, "more than 8 records"
  end

  test "uses compact output keys and omits unavailable optional details" do
    assert_includes prompt, '"k": "<record type>"'
    assert_includes prompt, '"ev": "<short exact supporting phrase>"'
    assert_includes prompt, "Omit absent optional keys"
    assert_not_includes prompt, '"preconditions":'
    assert_not_includes prompt, '"measurements_or_limits":'
  end

  # ---------------------------------------------------------------------------
  # Fase 4 (contract v8): LAYOUT DIGEST — read-only topology context
  # ---------------------------------------------------------------------------

  test "declares the LAYOUT DIGEST rules and forbids the model from emitting TOPOLOGY_EDGE" do
    assert_includes prompt, "LAYOUT DIGEST"
    assert_includes prompt, 'NEVER emit a field_record with "k": "TOPOLOGY_EDGE"'
    assert_match(/NEVER copy, paraphrase, or restate a LAYOUT DIGEST line/, prompt)
  end

  test "page_user_content appends a LAYOUT DIGEST block when layout_digest is present" do
    blocks = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 3, total_pages: 6, filename: "m.pdf",
      layout_digest: "EDGES:\nLIMITADOR -> CONECTOR AI (leader_line): evidence text"
    )

    digest_block = blocks.last
    assert_equal "text", digest_block[:type]
    assert_includes digest_block[:text], "LAYOUT DIGEST"
    assert_includes digest_block[:text], "do not restate, reformulate"
    assert_includes digest_block[:text], "LIMITADOR -> CONECTOR AI"
  end

  test "page_user_content omits the LAYOUT DIGEST block when layout_digest is nil" do
    blocks = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 3, total_pages: 6, filename: "m.pdf", layout_digest: nil
    )

    assert_equal 2, blocks.size, "expected only the document block and the instruction text block"
    assert_not(blocks.any? { |b| b[:text].to_s.include?("LAYOUT DIGEST") })
  end

  test "page_user_content without layout_digest kwarg is unaffected (flag-off default)" do
    blocks = BatchChunkingPrompt.page_user_content(
      binary: "%PDF-fake", page_number: 1, total_pages: 1, filename: "m.pdf"
    )
    assert_equal 2, blocks.size
  end
end
