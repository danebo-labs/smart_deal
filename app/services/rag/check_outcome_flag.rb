# frozen_string_literal: true

module Rag
  # Stage 1 of docs/field_companion/DISENO_FIELD_COMPANION_20261119.md.
  # Enables Rag::CheckOutcome, the single pending-question writer
  # (PendingQuestion.from_publication), the output contract and the
  # "Estado de la comprobación" block. Stage 2: on unless the variable is
  # explicitly "false". "false" keeps the previous behavior, still reachable
  # for rollback; an unset variable runs the new path.
  module CheckOutcomeFlag
    module_function

    def enabled?
      ENV["FIELD_CHECK_OUTCOME"].to_s.strip.downcase != "false"
    end
  end
end
