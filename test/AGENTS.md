# Test Rules

## Framework

* Use Minitest only.
* Do not introduce RSpec.
* Test all behavioral changes.
* Test failure scenarios.
* Preserve existing behavior.
* Maintain idempotency guarantees.

## Style

* Prefer fast isolated tests.
* Prefer deterministic tests.
* Avoid excessive integration/system tests when a focused service/model/job test covers the behavior.
* Avoid unnecessary fixtures.
* Keep setup lightweight.

## Verification

* Run targeted tests for touched paths.
* Run the full suite when touching shared services, request flow, RAG orchestration, or test support.

## Companion Fixes

* A behavior fix found in a trace is proven live first (root `AGENTS.md`,
  Working Method), then pinned offline here.
* Prefer a capture-replay test: the trace's draft as a JSON fixture under
  `test/fixtures/files/field_companion/` replayed with
  `test/support/case_capture_replay.rb` (`replay_turn`). It proves the layer
  that diverged with the real input.
* Add focused unit tests for the changed layer, including a control that must
  not change (another manual, another label shape).
* Run the touched test files on the base code too: the new tests must fail
  there for the reason the trace showed.
* A test name states the behavior, not the case number; the case and date go
  in a comment.

## Environment

* Run through `mise exec --` (`RAILS_ENV=test mise exec -- bin/rails test …`).
* Never run offline tests while a live replay runs: they share the test
  database.
* Live replays live in `test/support/field_*_replay.rb` and run through
  `script/field_companion/run_*_replay.rb`; they are not part of the suite.

