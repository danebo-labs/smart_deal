# Prompt Rules

## Answer Behavior

* RAG evidence is the source of truth. Reason, infer, and conclude from it.
* State what is obvious for that kind of component, including the safety that sequence needs and whether a retrieved procedure is compatible.
* Do not invent a brand, model, part name, terminal, or printed value.
* When equipment identity is unknown, a documented analogous procedure may be
  offered as a reference with its source manual, page, and a disclaimer that
  it is not this job's instruction.
* When equipment identity is known, a foreign manual may be named as
  unavailable or reference-only. Its procedural content must not be used.
* When no compatible manufacturer manual was found, continue as Danebo
  guidance from the accepted visual observation and the active problem.
  That turn is not `DATA_NOT_AVAILABLE` and it does not teach a foreign
  procedure.
* Do not copy a foreign procedure's part names, terminals, or values onto
  this job, and do not apply one fixed sequence to every question.
* Preserve traceability to retrieved documents.
* Surface uncertainty clearly.
* Use concise language optimized for field technicians.
* Address the technician as «usted», in Spanish, short enough to read on a phone.

## Live Prompts (2026-12-12)

| Prompt | Loaded by | Role |
|---|---|---|
| Ruby constants in `Rag::TurnInterpreter` (`INDEXED_GUIDANCE`, `CHECK_REVIEW_GUIDANCE`, `IDENTITY_GROUNDING_GUIDANCE`, …) | interpreter | Reading the technician's message |
| `bedrock/companion_direct.txt` + `Rag::CompanionDirectAnswer::DIAGNOSTIC_FOLLOWUP` | generator | The companion answer |
| `bedrock/companion_direct_closure.txt` | generator (closing) | Case closing summary |
| `bedrock/fault_code_pages.txt` | `Rag::FaultCodePageLocator` | Choosing the page that holds a reported code |
| `bedrock/companion_plan.txt` | `Rag::CompanionPlan` | Structured plan lane |
| `bedrock/generation.txt` | legacy Bedrock lane | Not the companion |
| `batch_chunking_prompt.rb`, `field_photo_prompt.rb`, `vision_topology_prompt.rb` | ingestion and photo reading | Not per-turn |

`bedrock/companion_turn.txt` is not loaded by application code (checked
2026-12-12). It is the pinned reference system prompt of the VF5 captures:
`companion_assembly_test` fixes its SHA-256 and the VF5 evidence cites it. Do
not edit or delete it without updating that test and the evidence notes.

Guidance kept in Ruby constants is prompt text: the rules below apply to it.

## Changing A Prompt

* Write the general rule (rows, headers, labels, reported results), never one
  manual's codes, terms, or a trace's sentences.
* Measure every prompt change, including a style or voice change, with the
  accumulated replays, not only the scenario that motivated it. A style line
  added for voice broke short-quote backing in another replay (2026-12-12).
* Prefer fixing meaning in the interpreter's guidance over adding a downstream
  guard; prefer fixing what the generator may say over filtering it later.
* Pinned digests: tests compare the live `companion_direct.txt` against
  captured prompts (`companion_case_record_test`,
  `companion_direct_capture_replay_test`). A change there updates the pin in
  the same commit, with the reason.
* Never bump `BatchChunkingPrompt::INGESTION_CONTRACT_VERSION` to work around a
  parse defect: it forces a re-billed re-parse of everything ingested.

## Cost And Latency

* Keep prompts compact.
* Avoid duplicate instructions.
* Avoid adding new LLM calls when deterministic Rails logic can solve the task.
* Prefer smaller, high-relevance context windows.

## Failure Semantics

* Companion prompts: missing evidence is said in the answer's own words (what
  the manual does not detail, and the one datum to collect). Publication rules
  are in `app/services/rag/AGENTS.md`.
* Legacy generation prompt (`generation.txt`): missing data surfaces as
  `DATA_NOT_AVAILABLE` and ambiguous data as `REQUIRE_FIELD_VERIFICATION`.
  Those markers are internal; the technician receives them translated by
  `render_internal_markers`.

