# frozen_string_literal: true

require "test_helper"

# The functional result is read from what the technician reported, in any of
# the usual wordings, and a negated report is not a result.
class Rag::FunctionalReportTest < ActiveSupport::TestCase
  def reported?(text)
    Rag::CompanionDirectAnswer.functional_result_reported?(text)
  end

  def opened?(text)
    Rag::CompanionDirectAnswer.functional_check_opened?(text)
  end

  test "maneuver completed and fault gone is the result, in several wordings" do
    [
      "Ajusté el contacto, P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció",
      "La maniobra se completa sin mostrar EA",
      "Se completó el recorrido y el código ya no aparece",
      "Completó la maniobra; la falla no volvió a aparecer",
      "El recorrido se completa y el display sigue sin marcar la falla"
    ].each { |text| assert reported?(text), text }
  end

  test "a negated maneuver or a fault still present is not the result" do
    [
      "La maniobra no se completa y EA desapareció",
      "No se completa la maniobra, aunque el código ya no aparece",
      "La maniobra se completa pero EA sigue en el display",
      "EA desapareció"
    ].each { |text| assert_not reported?(text), text }
  end

  test "a restored reading with the fault gone opens the check, and the full result does not" do
    assert opened?("P28 volvió a +110 Vcc y EA desapareció")
    assert opened?("Ahora mide 24 V y el código ya no aparece")
    assert_not opened?("P28 volvió a +110 Vcc, la maniobra se completa y EA desapareció")
    assert_not opened?("EA desapareció")
    assert_not opened?("Mide 0 Vcc y EA sigue")
  end
end
