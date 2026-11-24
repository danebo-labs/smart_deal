# frozen_string_literal: true

require "test_helper"

# Stage 2: the flag is on unless it is explicitly "false".
class Rag::CheckOutcomeFlagTest < ActiveSupport::TestCase
  def with_env(value)
    previous = ENV["FIELD_CHECK_OUTCOME"]
    value.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = value
    yield
  ensure
    previous.nil? ? ENV.delete("FIELD_CHECK_OUTCOME") : ENV["FIELD_CHECK_OUTCOME"] = previous
  end

  test "an unset variable runs the new path" do
    with_env(nil) { assert Rag::CheckOutcomeFlag.enabled? }
  end

  test "true and an empty value run the new path" do
    with_env("true") { assert Rag::CheckOutcomeFlag.enabled? }
    with_env("") { assert Rag::CheckOutcomeFlag.enabled? }
  end

  test "only an explicit false keeps the previous path" do
    with_env("false") { assert_not Rag::CheckOutcomeFlag.enabled? }
    with_env(" FALSE ") { assert_not Rag::CheckOutcomeFlag.enabled? }
  end

  test "the test helper maps nil to the default and false to the previous path" do
    with_check_outcome_flag(nil) { assert Rag::CheckOutcomeFlag.enabled? }
    with_check_outcome_flag("false") { assert_not Rag::CheckOutcomeFlag.enabled? }
  end
end
