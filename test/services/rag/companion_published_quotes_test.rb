# frozen_string_literal: true

require "test_helper"

# A follow-up turn of the pilot (2026-12-10, BL6 Er2) quoted the code row the
# case had already published. The generator now reads what the case already
# quoted as a fact of the case.
class Rag::CompanionPublishedQuotesTest < ActiveSupport::TestCase
  DEFINITION = "Fallas de serie de las puertas: circuito abierto en el funcionamiento del elevador"
  ACTION = "Verifique las condiciones de trabajo de la paleta de la puerta y el circuito de enclavamiento de la puerta"

  test "the note lists the quotes earlier answers published, once, and skips short labels and technician text" do
    turns = [
      { role: "user", text: "Estoy viendo un BL6. El «Er2 dos veces en el piso 3»" },
      { role: "assistant", text: "Er2 indica «#{DEFINITION}» [1]. El listado indica «#{ACTION}» [1]. Tipo «Erro»." },
      { role: "assistant", text: "Para Er2, «#{DEFINITION}» [1]." }
    ]
    note = Rag::CompanionDirectAnswer.send(:published_quotes_note, turns)

    assert_equal format(Rag::CompanionDirectAnswer::PUBLISHED_QUOTES, quotes: "«#{DEFINITION}»; «#{ACTION}»"), note
  end

  test "a case without published quotes adds no note" do
    assert_nil Rag::CompanionDirectAnswer.send(:published_quotes_note, [ { role: "assistant", text: "¿El Er2 se repite?" } ])
  end
end
