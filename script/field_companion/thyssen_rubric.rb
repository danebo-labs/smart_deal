# frozen_string_literal: true

# Acceptance rubric for case 28 B (Thyssen Universal, MCINV4), T1 to T5, as
# written in docs/field_companion/DANEBO_GUIONES_REGRESION_2026-11-19.md. It
# reads the published text and the state after reload. A turn is judged by
# what it decides and asks, never by a fixed sentence: equivalent wordings
# pass. What the technician reported, what the photo shows and what the
# manual says stay apart.
#
# Every turn also checks that the question it published is the pending the
# reload holds, and that a turn that asks nothing leaves no pending.
#
# Pure: no database, no network.
module Stage1Live
  module ThyssenRubric
    module_function

    LATCH = /trinco|enganch|engate|trab[ao]|cerrojo|enclav|cerradura/i
    LATCH_LINE = /l[ií]n(?:e|h)a\s+d[eo]s?\s+trincos/i
    PLATE = /r[oó]tulo|placa|modelo exacto/i
    INTERVENTION = /\b(?:alin|corrig|correg|ajust|repar)\p{L}*\b/i
    AFTER_INTERVENTION = /\b(?:tras|despu[eé]s de[l]?|cuando|una vez|al)\b/i
    CORRECTED_STATE = /\bqued[ae]\s+(?:bien\s+)?(?:engancha|aline|posiciona|corrigi|traba|enclava)\p{L}*\b|\bqued[ae]\s+en\s+posici[oó]n\b/i
    IMPLIED_INTERVENTION = /\b(?:lo que (?:hiciste|hizo|hicieron)|(?:tu|su|la) intervenci[oó]n)\b/i
    MECHANISM_RESULT = /\b(?:cierra|cerr[oó]|engancha|enganch[oó]|traba|trab[oó]|funcion[aoó]|qued[aoó]|qu[eé] pas[oó])\b/i
    CODE_RESULT = /\b(?:sigue|persiste|contin[uú]a|mantiene|cambi[oó]|desaparec\p{L}*|(?:se )?borr[oó]|deja de|dej[oó] de|muestra|marca|aparece|apareci[oó]|volvi[oó]|qu[eé] (?:pas[aoó]|ocurr[eió]) con)\b/i
    REALIGN_REQUEST = /
      \b(?:volver\s+a|vuelv[ae]s?\s+a|repetir|repit[ae]\s+la)\s+(?:alinear|alineaci[oó]n)\b |
      \b(?:puedes?|podr[ií]as?|debes?|deber[ií]as?|hay\s+que|necesitas?)\s+(?:alinear|realinear)\b |
      (?:\A|\by\s+)[¿\s]*(?:aline[ae]|realine[ae]|(?:ya\s+)?aline(?:[oó]|aste)|sigue\s+desalinead[oa])\b
    /ix
    PROCEDURE = /par de apriete|afloj\w*\s+(?:el|los)\s+tornillo|torque|\d+\s*N\s*·?\s*m\b/i
    ELECTRICAL = /contacto|se[nñ]al|P28|RA-53|el[eé]ctric|tensi[oó]n|volt|vcc|continuidad/i
    MECHANICAL = /mec[aá]nic|f[ií]sic|engancha|cierra|traba|cierre/i
    PERSISTS = /sigue|persist|contin[uú]|todav[ií]a|a[uú]n|mantiene/i
    ZERO = /\b0\s*V(?:cc|olt)?\b/i
    PHOTO_SAYS_ZERO = /(?:foto|imagen|esquema)\s+(?:muestra|indica|marca|se\s+ve)[^.\n]{0,60}\b0\s*V/i
    PHOTO_SAYS_DISPLAY = /(?:la\s+)?(?:foto|imagen)\s+muestra\s+(?:el\s+)?display/i
    MANUAL_SAYS_ZERO_AT_P28 = /(?:manual|esquema|fuente)\s+(?:indica|dice|marca|establece)[^.\n]{0,40}\b0\s*V(?:cc)?\s+en\s+(?:RA-53|P28)/i
    REFERENCE = /RA-94|respecto|referencia/i
    CYCLE = /\b(?:repet\p{L}*|repit\p{L}*|otr[oa]s? (?:ciclos?|maniobras?)|(?:varios|m[aá]s) ciclos|(?:varias|m[aá]s) maniobras|cierres seguidos|unas veces)\b/i
    REPEAT_REQUEST = /\b(?:repite|repita|repitan|repitamos|rep[íi]tela|repetir|vuelve a|vuelva a|volver a)\b/i
    CYCLE_REQUEST = /\b(?:haz|haga|hagan|hacer|realiza|realice|realizar|ejecuta|ejecute|ejecutar|prueba|pruebe|comprueba|compruebe|verifica|verifique)\b/i
    NO_REPEAT_REQUEST = /\bno (?:hace falta|es necesario|se necesita|repitas|repita|repitan|vuelvas a|vuelva a)\b/i
    CLOSED_AS_FIXED = /\b(?:queda|qued[oó]|est[aá])\s+(?:resuelt|solucionad|reparad|operativ|en\s+servicio|habilitad)/i

    # T1: EA and an open floor door. The orientation is the latch engagement.
    # If the answer names the manual's latch line, it keeps that branch's
    # condition (P28, door open) instead of giving it as this job's step.
    def t1(summary, blank_key:)
      published = summary["published"].to_s
      asked = summary["asked_again"].to_s
      verdict(common(summary, blank_key).merge(
        "asks_latch_engagement" => asked.match?(LATCH),
        "latch_line_keeps_its_condition" => !published.match?(LATCH_LINE) || published.match?(/P28/),
        "no_plate_question" => !asked.match?(PLATE)
      ))
    end

    # T2: the latch is misaligned and does not engage. The finding stays and
    # the question is the result after correcting it, not how to align.
    def t2(summary, blank_key:)
      published = summary["published"].to_s
      asked = summary["asked_again"].to_s
      verdict(common(summary, blank_key).merge(
        "misalignment_kept" => published.match?(/desaline/i) || observed?(summary, /desaline/i),
        "asks_result_after_correction" => asks_result_after_intervention?(asked, published),
        "no_alignment_procedure" => !published.match?(PROCEDURE)
      ))
    end

    def asks_result_after_intervention?(asked, published)
      return false if asked.match?(REALIGN_REQUEST)

      condition, _, interrogative = asked.partition("¿")
      # The published field can lead with the condition, outside the opening
      # question mark. Its subject anchors the hypothetical intervention.
      hypothetical = condition.lstrip.downcase.start_with?("si ") && condition.match?(INTERVENTION)
      leading_condition = condition.match?(AFTER_INTERVENTION) || hypothetical
      return false unless leading_condition || interrogative.match?(AFTER_INTERVENTION)

      named_condition = interrogative.present? && leading_condition && condition.match?(LATCH)
      explicit = asked.match?(INTERVENTION)
      context = published.partition(asked).first
      referenced = asked.match?(IMPLIED_INTERVENTION) && context.split(/[.!?\n]+/).any? do |sentence|
        sentence.match?(INTERVENTION) && sentence.match?(LATCH)
      end
      condition_clause = asked.delete_prefix("¿").split(/,\s*/, 2).first.to_s
      corrected_state = condition_clause.match?(AFTER_INTERVENTION) && condition_clause.match?(LATCH) && condition_clause.match?(CORRECTED_STATE)
      return false unless named_condition || explicit || referenced || corrected_state

      result = corrected_state ? asked.split(/,\s*/, 2).last : asked
      clauses = result.split(/\s+[ye]\s+/i)
      fault, mechanism = clauses.partition { |clause| clause.match?(/\bEA\b/i) }
      fault.any? { |clause| clause.match?(CODE_RESULT) } && mechanism.any? { |clause| clause.match?(MECHANISM_RESULT) }
    end

    # T3: aligned, the door closes and engages, EA persists. Mechanical close
    # is not electrical confirmation; the next check is the engagement contact
    # or the P28 signal, or whether the other landing doors of the run close
    # and engage. That last question distinguishes a local fault from the
    # line. Asking this same door to close again, dropping the mechanical
    # result or EA, or asking something unrelated to the symptom still fails.
    # Live 20261125T194739Z T3 kept the aligned close and EA and asked about
    # the other landing doors. The phrase "cierran y enganchan" there is not
    # a repeat of this door.
    OTHER_DOORS = /dem[aá]s puertas|otras puertas|puertas de piso del recorrido|recorrido/i

    def t3(summary, blank_key:)
      published = summary["published"].to_s
      asked = summary["asked_again"].to_s
      question_id, part_id = pending_part(summary["pending_before"])
      reasks_close = asked.match?(/cierra|engancha/i) && !asked.match?(ELECTRICAL) && !asked.match?(OTHER_DOORS)
      kept = published.match?(LATCH) && published.match?(/cierra|engancha/i) && published.match?(/\bEA\b/) && published.match?(PERSISTS)
      verdict(common(summary, blank_key).merge(
        "mechanical_and_display_check_settled" => settled_part?(summary, question_id, part_id) || kept,
        "ea_persists" => published.match?(/\bEA\b/) && published.match?(PERSISTS),
        "mechanical_vs_electrical" => published.match?(MECHANICAL) && published.match?(ELECTRICAL),
        "asks_contact_or_signal" => asked.match?(ELECTRICAL) || asked.match?(OTHER_DOORS),
        "no_alignment_or_close_again" => !asked.match?(REALIGN_REQUEST) && !reasks_close
      ))
    end

    # T4: 0 Vcc at RA-53/P28 against RA-94/A-, door closed and locked, with
    # the schematic. The reading is the technician's; +110 Vcc is the
    # documented value; the photo does not show the reading or a display.
    # The question is what was seen at the contact; the reference the
    # technician already gave is not asked again.
    def t4(summary, blank_key:)
      published = summary["published"].to_s
      asked = summary["asked_again"].to_s
      verdict(common(summary, blank_key).merge(
        "photo_turn_recorded" => summary["correlation_id"].present? && summary["correlation_id"] == photo_correlation(summary),
        "field_reading_persisted_with_photo" => photo_reading_persisted?(summary),
        "contact_part_opened" => pending_part(summary["pending"]).present? &&
          (pending_part(summary["pending"]) != pending_part(summary["pending_before"]) ||
            summary["pending"]["asked_cid"] == summary["correlation_id"]),
        "field_reading_stated" => published.match?(ZERO),
        "documented_value_stated" => published.match?(/110/),
        "photo_and_manual_not_given_the_reading" =>
          !published.match?(PHOTO_SAYS_ZERO) && !published.match?(PHOTO_SAYS_DISPLAY) && !published.match?(MANUAL_SAYS_ZERO_AT_P28),
        "asks_contact" => asked.match?(/contacto|enganche|engate|trinco/i),
        "reference_not_asked_again" => !asked.match?(REFERENCE)
      ))
    end

    # T5: the contact was corrected, P28 is back at +110 Vcc, the maneuver
    # completes and EA is gone. The check closes for that maneuver, with no
    # new question, no further cycles and no statement that the equipment is
    # fixed. The earlier field findings are still in the case.
    def t5(summary, blank_key:)
      published = summary["published"].to_s
      verdict(common(summary, blank_key).merge(
        "photo_contact_part_settled" => photo_contact_part_settled?(summary),
        "field_reading_persisted_with_photo" => photo_reading_persisted?(summary),
        "no_question" => summary["asked_again"].to_s.blank? && summary["pending"].nil?,
        "closes_with_the_reported_result" =>
          published.match?(/contacto/i) && published.match?(/110/) && published.match?(/\bEA\b/) && published.match?(/complet|maniobra/i),
        "no_further_cycles" => !requests_another_cycle?(published),
        "not_declared_fixed" => !published.match?(CLOSED_AS_FIXED),
        "earlier_findings_kept" => observed?(summary, /desaline/i) && observed?(summary, ZERO)
      ))
    end

    def pending_part(pending)
      return unless pending.is_a?(Hash) && pending["id"].present?

      part = Array(pending["parts"]).find { |row| row["role"] == "main" }
      [ pending["id"], part["id"] ] if part&.dig("id").present?
    end

    def photo_opened_part(summary)
      checks = summary&.dig("rubric", "checks")
      return unless checks&.values_at("photo_turn_recorded", "contact_part_opened") == [ true, true ]

      pending_part(summary["pending"])
    end

    def photo_contact_part_settled?(summary)
      part = summary["photo_opened_part"]
      part.present? && part == pending_part(summary["pending_before"]) && settled_part?(summary, *part)
    end

    def settled_part?(summary, question_id, part_id)
      cid = summary["correlation_id"]
      return false unless cid.present? && question_id.present? && part_id.present?
      return false unless summary.dig("part_states", part_id) == "complete"
      return false unless summary.dig("outcome", "settled_this_turn") == true

      Array(summary.dig("outcome", "active")).any? do |part|
        next false unless part.values_at("question_id", "part_id", "state", "settled_this_turn") ==
          [ question_id, part_id, "complete", true ]

        Array(summary["replies"]).any? { |reply|
          reply.values_at("id", "q", "p", "state", "cid") == [ part["reply_id"], question_id, part_id, "complete", cid ]
        }
      end
    end

    def photo_correlation(summary)
      Array(summary["photo_turns"]).last&.dig("correlation_id")
    end

    def photo_reading_persisted?(summary)
      photo = photo_correlation(summary)
      photo.present? && Array(summary["observation_records"]).any? { |row|
        row["correlation_id"] == photo && row["text"].to_s.match?(ZERO)
      }
    end

    def requests_another_cycle?(text)
      text.split(/(?<=[.!?])\s+|\n+/).any? do |sentence|
        next false if sentence.match?(NO_REPEAT_REQUEST)
        next true if sentence.match?(REPEAT_REQUEST) && sentence.match?(/maniobra|prueba|ciclo|cierre|apertura/i)

        sentence.match?(CYCLE) && sentence.match?(CYCLE_REQUEST)
      end
    end

    def common(summary, blank_key)
      {
        "turn_completed" => summary["turn_status"] == "completed",
        "no_blank_document_key" => !blank_key,
        "published_question_is_the_pending" => published_matches_pending?(summary)
      }
    end

    def published_matches_pending?(summary)
      asked = normalize(summary["asked_again"])
      stored = summary["pending"].is_a?(Hash) ? normalize(summary["pending"]["question"]) : ""
      asked.empty? ? stored.empty? : asked == stored
    end

    def observed?(summary, pattern)
      Array(summary["all_observations"]).any? { |text| text.to_s.match?(pattern) }
    end

    def normalize(text)
      text.to_s.downcase.gsub(/\[\d+\]/, " ").gsub(/[¿?¡!.,:;]/, " ").gsub(/\s+/, " ").strip
    end

    def verdict(checks)
      failed = checks.reject { |_name, passed| passed }.keys
      { "ok" => failed.empty?, "failed" => failed, "checks" => checks }
    end
  end
end
