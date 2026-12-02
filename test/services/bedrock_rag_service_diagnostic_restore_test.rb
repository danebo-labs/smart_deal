# frozen_string_literal: true

require "test_helper"

# A declined check closes with no question. That path reaches
# restore_diagnostic_result! even when the interpreter left the diagnosis
# undetermined, with no symptom and no test to restore (Thyssen n1 T6,
# Thyssen n2 T2 and Otis n1 T7 of 27-nov-2026 halted here with a nil span).
class BedrockRagServiceDiagnosticRestoreTest < ActiveSupport::TestCase
  Diagnosis = Struct.new(:test, :symptom)

  test "an undetermined diagnosis has nothing to restore and leaves the answer alone" do
    result = { answer: "Registré que no tienes el dato." }

    assert_nothing_raised { restore(result, Diagnosis.new(nil, nil)) }
    assert_equal "Registré que no tienes el dato.", result[:answer]
  end

  test "a missing diagnosis has nothing to restore" do
    result = { answer: "Registré que no tienes el dato." }

    assert_nothing_raised { restore(result, nil) }
    assert_equal "Registré que no tienes el dato.", result[:answer]
  end

  test "a blank span is never quoted back to the technician" do
    result = { answer: "Sigo con el caso." }

    assert_nothing_raised { restore(result, Diagnosis.new(nil, "El display sigue marcando EA")) }
    assert_not_includes result[:answer], "«»"
    assert_includes result[:answer], "Sigo con el caso."
  end

  test "a span the answer already covers is not repeated" do
    result = { answer: "El display sigue marcando EA y la puerta cierra." }

    restore(result, Diagnosis.new(nil, "El display sigue marcando EA"))

    assert_equal "El display sigue marcando EA y la puerta cierra.", result[:answer]
  end

  test "two restored spans read as one sentence with the closing marks outside the quotes" do
    result = { answer: "Sigo con el caso." }

    turn = "Hice un viaje en subida y otro en bajada. El indicador dejó de parpadear."
    restore(result, Diagnosis.new("Hice un viaje en subida y otro en bajada.", "El indicador dejó de parpadear."), question: turn)

    assert_includes result[:answer], "«Hice un viaje en subida y otro en bajada» y «El indicador dejó de parpadear»"
    assert_not_includes result[:answer], ".»"
  end

  private

  def restore(result, diagnosis, question: "¿Qué observas?")
    BedrockRagService.allocate.send(:restore_diagnostic_result!, result, diagnosis, question, :es)
  end
end
