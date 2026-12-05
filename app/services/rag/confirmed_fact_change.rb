# frozen_string_literal: true

module Rag
  # One decision about a numbered assertion, shared by routing and the writer.
  class ConfirmedFactChange
    def initialize(episode, perception)
      @facts = episode.facts.dup
      @pending = episode.pending_question
      @perception = perception
    end

    def conflicts
      return [] unless @perception.indexed? && @perception.move != "new_work"

      asserted = @perception.facts.filter_map { |item| conflict(item) }
      provisional = Array(@perception.identity_candidates).filter_map do |item|
        current = protected_fact(item.fetch("fact"))
        item.merge("existing" => current.fetch("value")) if current && !same_value?(current["value"], item.fetch("candidate"))
      end
      (asserted + provisional).uniq
    end

    def conflict(item)
      current = protected_fact(item.slot)
      return if !current || same_value?(current["value"], item.value)
      return if corrected?(item.slot) || confirms_candidate?(item) || new_event?(item)

      { "fact" => item.slot, "existing" => current.fetch("value"), "candidate" => item.value }
    end

    def corrected?(slot)
      return false unless @perception.move == "correct"

      previous = @facts.dig(slot, "value")
      @perception.identities.any? { |item| item.kind == "negate" && item.slot == slot && same_value?(item.value, previous) } &&
        @perception.facts.any? { |item| item.slot == slot }
    end

    def protected_fact(slot)
      return unless @perception.indexed?

      fact = @facts[slot]
      fact if fact&.dig("status") == "known" && %w[user photo].include?(fact["source"])
    end

    def new_event?(item)
      item.slot == "fault_code" && Array(@perception.grounded_faults).any? { |value| same_value?(value, item.value) }
    end

    def resolves_pending?
      slot = @pending&.dig("identity_slot")
      return false if slot.blank?

      corrected?(slot) || @perception.facts.any? do |item|
        item.slot == slot && item.source == "user" &&
          (confirms_candidate?(item) || same_value?(@facts.dig(slot, "value"), item.value))
      end
    end

    def same_value?(left, right)
      TurnPerception.orthographic_fold(left.to_s.squish) == TurnPerception.orthographic_fold(right.to_s.squish)
    end

    private

    def confirms_candidate?(item)
      @pending&.dig("identity_slot") == item.slot && item.source == "user" &&
        same_value?(@pending["identity_candidate"], item.value)
    end
  end
end
