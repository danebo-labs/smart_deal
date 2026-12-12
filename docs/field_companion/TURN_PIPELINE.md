# Field companion turn pipeline

Status: active map, 2026-12-12 (main `1b8428b8`). It names the owner of each
layer so a divergence found in a trace is fixed where it starts. Rules live in
[AGENTS.md](../../AGENTS.md); this page is the map they point to.

## One turn, in order

Each row is a layer. "Capture" is the event name in a turn capture
(`Rag::WebRequestCapture` locally and in replays; `FieldCompanionTrace` and
`bin/pilot_metrics` in production).

| # | Layer | Owner | Decides | Capture |
|---|---|---|---|---|
| 1 | Interpretation | `Rag::TurnInterpreter` (Haiku 5.5; guidance in `INDEXED_GUIDANCE`, `CHECK_REVIEW_GUIDANCE` and related constants) | Move (report, question, reply, meta), identities with their act and slot hint, observations, checks, replies to open parts, symptom status, search, `code_focus` | `interpreter_raw`, `interpreter_invalid` |
| 2 | Perception | `Rag::NumberedPerception`, `Rag::TurnPerception` | Validates spans against the message; types identities with the catalog; one fault per reading | `perception_applied` |
| 3 | Route | `Rag::RoutePolicy` | Ready, clarification, closed, or unavailable; whether to retrieve | `route_decision`, `route_exit` |
| 4 | Case state | `Rag::ActiveEpisode`, `Rag::EpisodeDelta`, `Rag::CheckOutcome` | What the turn settled, which question stays open, what was reported | `episode_delta`, `check_outcome`, `diagnostic_turn` |
| 5 | Identity and scope | `Rag::DocumentIdentityCatalog`, `Rag::DocumentIdentityScope` | Which documents belong to this equipment; whether the identity is known | `document_focus`, `context_fit` |
| 6 | Retrieval | `Rag::FaultCodeRetrieval`, `Rag::FaultCodePageLocator` + `Rag::FaultCodePageIndex`, `BedrockRagService` `Retrieve` | The fault-code query; the page where the reported label heads a row; accepted vs reference chunks | `fault_code_retrieval`, `retrieve_result`, `retrieval_policy`, `fault_code_pages` |
| 7 | Evidence pack | `BedrockRagService`, `Rag::CompanionDefinitionExpander` | The numbered sources the generator sees | `companion_definitions`, `companion_sources`, `generator_evidence` |
| 8 | Generation | `Rag::CompanionDirectAnswer` (Haiku 5.5, adaptive thinking; `companion_direct.txt` plus `DIAGNOSTIC_FOLLOWUP`) | The draft, its citations, its proposed follow-up | `companion_direct` |
| 9 | Claim backing | `Rag::CompanionClaimBacking` | Removes or re-attributes sentences whose quote is not in the cited source | `companion_claim_backing` |
| 10 | Publication | `Rag::CompanionTurnPublication` (R1–R5), controller `after_guards` (`rag_query_concern.rb`) | Accept, rescue, or replace with the abstention line | `companion_publication` |
| 11 | Next step | `Rag::NextStep`, `Rag::FollowupQuestion` | The one question that is appended and stored as pending | `companion_followup` |
| 12 | Delivery | `published_answer`, `assistant_history`; voice in `app/javascript/rag/spoken_voice.js` | What the technician reads and hears | `published_answer`, `assistant_history` |

## Publication rules (layer 10)

| Rule | Rejects |
|---|---|
| R1 | A citation number that is missing or not citable |
| R2 | A quote that is not in its source, or a technician quote that does not match |
| R3 | An uncited sentence that attributes something to the manual or the manufacturer (a list introduction, a source-absence notice, or a conditional boundary is not one) |
| R4 | A truncated generation (`max_tokens`) |
| R5 | An empty draft or a marker; a technical claim without a citation; a guidance value not in the sources; a removed quote |

A question states nothing and is not an uncited claim. Terms the technician
reported need no manual citation. A draft rejected only for a citation gap, or
emptied by claim backing, publishes the decided question instead of the
abstention line.

## Where divergences have started (real traces)

| Symptom the technician saw | First divergence | Layer |
|---|---|---|
| «La identidad de este equipo no está confirmada» with the drive named | Drive label hinted as model; only a controller hint resolved | 2, 5 |
| Search for a code the technician did not report as the fault | Second label promoted to fault code | 2 |
| «No encontré…» for a code that is in the listing | Page index named only group codes, not row labels | 6 |
| «No pude preparar una orientación fiable…» with evidence present | R5 read a mode name or the appended question as an uncited claim; or the generator spent the cap in thinking | 10, 8 |
| A test cell or short definition missing from the answer | Short quote re-numbered to the listing header chunk and left without its row lead | 9 |
| Another code's row offered as a reference | Generation guidance | 8 |
| Closing does not close after a complete trial | Interpreter left the trial incomplete or asked to verify a known identifier | 1, 4 |

Evidence for these: `docs/evidence/field_companion_trace_post_deploy_2026-12-11/`
and `docs/evidence/field_companion_trace_2026-12-12/`.

## Reading a capture

Read one turn in this order: `interpreter_raw` → `perception_applied` →
`route_decision` → `check_outcome` → `fault_code_pages` / `retrieval_policy` →
`generator_evidence` → `companion_direct` (thinking, text, `stop_reason`) →
`companion_claim_backing` → `companion_publication` → `companion_followup` →
`published_answer`. The first event whose content is wrong is the layer to fix.
