# RAG Service Rules

## Retrieval First

* Retrieved knowledge is the source of truth.
* Prefer retrieved evidence over model assumptions.
* Prefer structured business data when it directly answers the question.
* Preserve document identity and evidence references.
* Parse document reference protocols; do not infer document identity from
  text. Identity comes from catalog data (`DocumentIdentityCatalog`).

## Companion Turn Pipeline

The layers, their owners, and their capture events are in
[docs/field_companion/TURN_PIPELINE.md](../../../docs/field_companion/TURN_PIPELINE.md).
Fix the layer where a trace first diverged:

* **Interpretation** (`TurnInterpreter`): meaning of the message. Change its
  guidance, not a downstream pattern, when it misreads a phrase.
* **Perception** (`NumberedPerception`, `TurnPerception`): validates spans and
  types identities with `DocumentIdentityCatalog`. The catalog decides what a
  label is; the interpreter's slot hint does not override catalog data.
* **State** (`ActiveEpisode`, `CheckOutcome`, `NextStep`): what the turn
  settled and the one pending question. A clarification alone does not settle a
  question; a reported result is not asked again.
* **Retrieval** (`FaultCodeRetrieval`, `FaultCodePageLocator`,
  `FaultCodePageIndex`): finds the row of the reported label in the equipment's
  own documents. Index data comes from the chunk body at index time; bump
  `FaultCodePageIndex::CACHE_VERSION` when its shape changes.
* **Generation** (`CompanionDirectAnswer`): drafts from the numbered sources.
  `THINKING_MAX_TOKENS` must leave room for adaptive thinking plus the text of
  the longest row; a `max_tokens` stop publishes the abstention line.
* **Claim backing and publication** (`CompanionClaimBacking`,
  `CompanionTurnPublication`, controller `after_guards`): literal checks only.

## Publication Contract

* Every technical claim the technician reads is backed by a quote in a cited
  source, or is the technician's own report.
* A question states nothing; it is not an uncited claim.
* Terms the technician reported need no manual citation.
* A draft rejected only for a citation gap, or emptied by claim backing,
  publishes the decided question, not the abstention line.
* The abstention line («No pude preparar una orientación fiable…») is for a
  draft with nothing publishable. Seeing it in a trace with evidence present is
  a defect to trace, not an acceptable outcome.
* Identifiers, codes, readings, and units are quoted as the manual or the
  technician wrote them.

## Cost And Latency

* Prefer simple retrieval paths.
* Minimize retrieval payload size.
* Use metadata filtering before semantic expansion.
* Avoid unnecessary reranking or multi-stage orchestration.
* Avoid repeated retrieval calls within the same user turn. A layer whose
  purpose is a second lookup (the fault-code row locator) is bounded to the
  documents the catalog proves and records its call in the capture.
* Reuse existing session context when available.

## Manual corpus scope (summary)

Full implementation rules:
[docs/SESSION_AND_RETRIEVAL.md](../../../docs/SESSION_AND_RETRIEVAL.md#corpus-scope-implementation-rules).
Read them before touching `account_filter`, pins, `knowledge_scope`, or
`manual_corpus`. The invariants:

* `Rag::KnowledgeScopePolicy` is the read authority for pins and suggestions;
  `KnowledgeScopeChange.apply!` is the only writer of `knowledge_scope`.
* Open retrieval is `BedrockRagService#account_filter` (viewer, shared-corpus
  accounts without photos or `manual_corpus=account`, and
  `manual_corpus=general`). `knowledge_scope` does not build it.
* A pin is session focus, never a property of the shared document. A denied or
  ambiguous URI in the pinned set is `DENY_RETRIEVAL`, with no fallback to the
  open corpus.
* A caller filter may narrow the corpus, never widen it
  (`caller_filter_widens_scope`). Do not wrap `account_filter` in another
  `andAll`; a technical predicate uses `account_scope_clause`.
* Chunks with missing or unreadable account metadata are dropped. If every
  citation fails the gate, the generated text is not published.

## Safety

* Never invent procedures, measurements, tolerances, or safety instructions.
* Surface uncertainty explicitly; an inference is said as an inference.
* Known equipment with no compatible manual continues as Danebo guidance
  from the accepted visual observation and the active problem. That turn
  does not teach a foreign procedure and does not end in a refusal.
* `DATA_NOT_AVAILABLE` and `REQUIRE_FIELD_VERIFICATION` are internal markers of
  the legacy generation lane and of telemetry. The companion lane signals
  missing evidence through the Publication Contract above, and
  `CompanionTurnPublication` rejects a draft that leaks a marker.

## Chunk Repair Cache Invalidation (mandatory)

Any script or code path that patches a chunk body or `.metadata.json`
sidecar directly in S3 under `bulk_chunks/<prefix>/...` — not through the
normal ingestion pipeline — MUST result in a call to
`Rag::SectionNeighborExpander.invalidate!(prefix)` for that document's
prefix. Without it, a correction already live in S3/Bedrock can still be
served stale by `Rag::SectionNeighborExpander`'s page-index cache for up to
`INDEX_CACHE_TTL` (ciclo 5 H1/H2, 2026-08-04 — a `canonical_name` fix sat
behind exactly this gap for a full day).

* `S3DocumentsService#upload_text` / `#upload_binary` already call
  `invalidate!` automatically for every key under `bulk_chunks/` — a repair
  script that writes through them needs no extra step.
* `S3DocumentsService#delete_prefix` does the same for a directory prefix
  under `bulk_chunks/` after a successful list/delete loop. Deleting the
  objects without that hook leaves the expander index pointing at a prefix
  that no longer exists.
* A script that mutates `bulk_chunks/` objects any other way (raw
  `Aws::S3::Client` calls, bypassing `S3DocumentsService`) MUST call
  `invalidate!(prefix)` explicitly, with a comment stating which hallazgo/
  cycle this satisfies and why the write bypasses the automatic hook.
* Never invalidate by recomputing the cache key by hand
  (`"section_neighbor_index/..." + Digest::SHA256...`) — always go through
  `invalidate!`/`index_cache_key`, the single source of truth for that
  derivation.

