# frozen_string_literal: true

module Rag
  # One compatibility policy for typed turns and photo turns.
  # Callers pass a Rag::EquipmentIdentity. An episode is accepted only so
  # the text path can be derived through EquipmentIdentity.from_episode.
  #
  # Outcomes when the policy is required (identity known):
  #   :scoped         — at least one chunk body applies to this equipment
  #   :no_compatible  — the policy ran and no body applies
  #   :unavailable    — the policy could not run reliably
  #
  # Required mode (identity known) is fail-closed. :scoped may generate from
  # applicable bodies. :no_compatible and :unavailable do not fall through to
  # an open retrieve_and_generate. A reference-only chunk may stay in the
  # generation context as source identity. It is not citable evidence.
  class DocumentIdentityScope
    Result = Data.define(
      :chunks, :labels, :blocked, :undeclared_private, :unconfirmed_general,
      :status, :reason, :applicability, :excluded_labels
    ) do
      def reference_only?
        Array(applicability).any? { |item| item == "reference_only" }
      end
    end
    PREAMBLE = "Only evidence marked THIS JOB'S EQUIPMENT can support a step, terminal, code, or value for this job. " \
               "Evidence marked REFERENCE ONLY — OTHER EQUIPMENT contains source identity only; its procedural body " \
               "was removed and cannot support an instruction for this job."
    OTHER_EQUIPMENT_PREFIX = "REFERENCE ONLY — OTHER EQUIPMENT:"
    # Generation constraint for a turn whose equipment is not confirmed.
    # It does not enter .apply. A pin is retrieval focus, not identity.
    IDENTITY_UNKNOWN_REFERENCE = "identity_unknown_reference"
    APPLICABILITY_BLOCK = <<~TEXT.strip.freeze
      # UNKNOWN EQUIPMENT IDENTITY / APPLICABILITY
      prompt_version: f1cal.r2.a1
      identity_unknown_reference

      The equipment in service is not confirmed. Retrieved text may describe other equipment. A pin is retrieval focus, not identity.

      Answer in this order:
      1. One short sentence: the retrieved material is not confirmed for this equipment.
      2. Two or three checks that only look, read, or listen. Allowed topics: car position, doors, people inside, the text on a display, sounds, lights, and the nameplate. A nameplate reading alone does not answer a fault or a rescue.
      3. One question asking what text is printed on the nameplate or display. Do not suggest a model name.

      Those checks must not name a selector, a terminal, a wait, inspection mode, a power cut, a reset, or a code meaning. Do not refuse those actions by naming them. Do not paste another manual's steps.

      Only if the technician asked what a manual says or what a displayed code means, add one sentence and do not add another sentence about that manual: printed manual name, page, [n], the single asked fact, and the exact words "no está confirmado" or "not confirmed".
    TEXT
    IDENTITY_FIELDS = %w[canonical_name original_filename section_identity].freeze
    # A catalog fact is a query signal. It is not a needle. Controller is the
    # same: F8 may store it, and this list stays user and photo.
    NEEDLE_SOURCES = %w[user photo].freeze
    Resolution = Data.define(:values, :conflict, :manufacturer_labels, :excluded_labels)

    def self.applicable?(identity_or_episode)
      return false unless DocumentIdentityScopeFlag.enabled?

      identity = coerce_identity(identity_or_episode)
      identity.is_a?(EquipmentIdentity) && identity.known?
    end

    # Nil when identity is confirmed, malformed, or not an equipment identity.
    # Unknown and absent identity select the reference mode. A pin is not an input.
    def self.applicability_mode(identity)
      identity_unknown_reference?(identity) ? IDENTITY_UNKNOWN_REFERENCE : nil
    end

    def self.applicability_block_for(mode)
      return APPLICABILITY_BLOCK if mode.to_s == IDENTITY_UNKNOWN_REFERENCE

      nil
    end

    def self.identity_unknown_reference?(identity)
      return false if identity == :malformed
      return true if identity.nil?
      return !identity.known? if identity.is_a?(EquipmentIdentity)

      false
    end

    # Structural fence for a chunk that reached generation while equipment
    # identity is unconfirmed. The body stays so it can be named as another
    # manual. It is not .apply and it does not rank.
    UNCONFIRMED_REFERENCE_MARK = "UNCONFIRMED REFERENCE"

    def self.mark_unconfirmed_reference(chunks)
      Array(chunks).map do |chunk|
        chunk.merge(
          content: unconfirmed_reference_content(chunk),
          identity_applicability: "unconfirmed_reference"
        )
      end
    end

    def self.unconfirmed_reference_content(chunk)
      metadata = metadata_of(chunk)
      page = metadata["page_number"].presence || "DATA_NOT_AVAILABLE"
      [
        UNCONFIRMED_REFERENCE_MARK,
        "Manual: #{document_name(chunk)}",
        "Page: #{page}",
        "Not confirmed for the current equipment. Not this job's identity, procedure, code, terminal, value, or recovery.",
        chunk[:content].to_s
      ].join("\n")
    end

    # Post-generation applicability for identity_unknown_reference.
    # Identity tokens come from the retrieved chunks. A technical operation
    # comes from the closed lexicon below, not from imperative mood.
    IDENTITY_STOPWORDS = %w[
      de la el los las un una y o en del al para por con sin sobre
      the and of for a an to from
      manual documento listado averias averia norma montaje pagina page
      codigo codigos pdf png jpg jpeg
    ].freeze
    ES_IDENTITY_SUBJECT = /(?:este|esta|estos|estas|el|la|tu|tus|su|mi|nuestro|nuestra|nuestros|nuestras)/
    ES_IDENTITY_EQUIPMENT = /(?:equipo|ascensor|elevador|controlador|maniobra|unidad|placa|cuadro|instalacion)/
    ES_IDENTITY_GAP = /(?:\s+(?:de|del|este|esta|el|la|ascensor|equipo|elevador|un|una)){0,5}/
    ES_IDENTITY_COPULA = /(?:es|sea|son|tiene|dispone|usa|utiliza|cuenta|lleva|monta|corresponde\s+a)/
    EN_IDENTITY_SUBJECT = /(?:this|the|your|my|our)/
    EN_IDENTITY_EQUIPMENT = /(?:equipment|elevator|lift|controller|unit|board|drive)/
    EN_IDENTITY_COPULA = /(?:is|has|uses|utilizes|runs|matches|corresponds\s+to)/
    IDENTITY_ASSERTION_PATTERN = /
      \b#{ES_IDENTITY_SUBJECT}\s+#{ES_IDENTITY_EQUIPMENT}#{ES_IDENTITY_GAP}\s+#{ES_IDENTITY_COPULA}\b |
      \b#{EN_IDENTITY_SUBJECT}\s+#{EN_IDENTITY_EQUIPMENT}\s+#{EN_IDENTITY_COPULA}\b |
      \b(?:he|hemos|i\s+have|i)\s+identific(?:ado|ada|o|ed)\b |
      \bse\s+ha\s+identific(?:ado|ada)\b
    /ix
    # Subjectless copulas are assertions at the start of the unit, or after one
    # closed hedge and/or one context clause. A hedge does not make the
    # assignment a safe reference. Prose before that prefix is not an assertion:
    # that is the mid-sentence false positive closed in 30a34e2.
    SUBJECTLESS_IDENTITY_COPULA = /\b(?:se trata de|parece ser|looks like(?: a)?|es un|it s a|it is a)\b/
    IDENTITY_HEDGE_PATTERN = /\A(?:probablemente|seguramente|posiblemente|quizas|quiza|tal vez|aparentemente|parece que|probably|possibly|likely|apparently|surely|maybe|it seems(?: that)?|it appears(?: that)?)\b\s*/
    IDENTITY_CONTEXT_PATTERN = /\A(?:por lo que|segun lo que|based on|from what|judging by|a partir de lo que)\b(?:\s+\p{L}+){1,4}\s*/
    DEICTIC_EQUIPMENT_PATTERN = /
      \b(?:este|esta|estos|estas|tu|tus|su|mi|nuestro|nuestra|nuestros|nuestras|this|your|my|our)
      \s+(?:equipo|ascensor|elevador|controlador|maniobra|unidad|placa|cuadro|instalacion|
           equipment|elevator|lift|controller|unit|board|drive)\b
    /ix
    IDENTITY_NON_CONFIRMATION_PATTERN = /
      \bno\s+esta\s+confirmad |
      \bno\s+se\s+ha\s+confirmad |
      \bno\s+confirmad |
      \bsin\s+confirmar |
      \bnot\s+confirmed |
      \bunconfirmed\b
    /ix
    IDENTITY_CONFIRMATION_REQUEST_PATTERN = /
      \bconfirm(?:a|e|ar|en|ais|ed)?\s+(?:si|que|whether|if)\b
    /ix
    IDENTITY_DOCUMENTARY_PATTERN = /
      \ben\s+el\s+manual\b |
      \bin\s+the\s+(?:manual|document)\b |
      \bse\s+documenta\b |
      \b(?:the\s+manual\s+documents|is\s+documented\s+in)\b
    /ix
    # Closed operation families. Forms cover verb, infinitive, gerund, and nominal.
    # Visual "inspeccione" is not inspection mode. "cambiar" is not an operation.
    OPERATION_PATTERN = /
      \benvi(?:ar|a|e|o|alo|ala|ad|ando|ado)\b |
      \bmov(?:er|iendo|ido)(?:lo|la)?\b |
      \bmovimiento\s+de\s+(?:la\s+)?cabina\s+(?:al|hacia|hasta|a)\b |
      (?<!se[[:space:]])\bmuev(?:e|a|an|as|elo|ela)\b |
      \b(?:haz|haga|hagan|haced|hacer)\s+que\s+(?:la\s+cabina\s+)?se\s+mueva\b |
      \bllev(?:ar|a|e|ando|arlo|arla)\s+(?:la\s+|el\s+)?cabina\b |
      \b(?:send|move|bring)(?:s|ing)?\b(?:\s+\w+){0,3}\s+(?:car|cab|it)\b |
      \b(?:entrar|entra|entre|pasar|pasa|pase|paso)\s+(?:a|en|al)\s+inspeccion\b |
      \bmodo\s+inspeccion\b |
      \binspection\s+mode\b |
      \benter(?:ing)?\s+inspection\b |
      \b(?:cort(?:ar|e|en|a|ando)|corte|quit(?:ar|e|a|ando)|cut(?:ting)?)\s+
        (?:la\s+|el\s+|de\s+la\s+|de\s+)?(?:tension|alimentacion|power|voltage)\b |
      \bcorte\s+de\s+(?:tension|alimentacion|luz|power)\b |
      \bconectar\b | \bconecte\b | \bconecta(?:r|ndo|do)?\b |
      \bdesconect\w* | \bdesconexion(?:es)?\b | \bdisconnect(?:s|ing|ed)?\b |
      \bpuente(?:ar|a|e|o|ando)?\b | \bbridge(?:s|d|ing)?\b | \bcortocircuit\w* |
      \bajust(?:ar|e|a|en|ando)\b | \bajuste\b | \badjust(?:s|ing|ed|ment|ments)?\b |
      \bcalibr(?:ar|a|e|acion|ando|aciones)\b | \bcalibrat(?:e|es|ed|ing|ion)\b |
      \breset(?:ear|ea|ee|eando)?\b | \breset\b |
      \brearm(?:ar|a|e|ando)?\b | \brearme\b |
      \bprogramar\b | \bprograme\b | \bprogramacion\b | \bprogramming\b | \bprogram\s+the\b |
      \bparametriz\w* | \bparameteriz\w* |
      \bconfigurar\b | \bconfigure\b | \bconfiguracion\b | \bconfiguration\b |
      \baprendizaje\b | \baprender\b | \blearning\b |
      \bpuls(?:ar|a|e|es|eis|ad|ando|acion|aciones)\b | \bpress(?:es|ed|ing)?\b |
      \bgir(?:ar|a|e|en|ando|ado)\b | \brotat(?:e|es|ed|ing)\b |
      \babr(?:ir|a|an|id)\s+(?:la\s+|el\s+|las\s+|los\s+)?(?:puerta|cuadro|panel|tablero)\b |
      \bopen(?:s|ed|ing)?\s+(?:the\s+)?(?:door|panel|cabinet)\b |
      \bretir(?:ar|a|e|ando|elo|ela)\b | \bsustitu\w* | \breemplaz\w* |
      \breplac(?:e|es|ed|ing)\b | \bremov(?:e|es|ed|ing)\b |
      \bmedir\b | \bmide\b | \bmida\b | \bmedicion(?:es)?\b |
      \bmeasur(?:e|es|ed|ing|ement|ements)\b
    /ix
    # Assistant-directed check of an electrical quantity at a probe or instrument.
    # Accent-sensitive so a reported "revisé" is not the imperative "revise".
    # Door-contact components are not probe placement.
    MEASUREMENT_DIRECTIVE = /
      \b(?:
        revis(?:a|e|ar|ad|en|as) |
        verific(?:a|ar|que|ad|en|as) |
        comprueb(?:a|e|an|as) |
        comprobar |
        cheque(?:a|e|ar|en|as) |
        check(?:s|ing)? |
        verify(?:ing)? |
        review(?:s|ing)?
      )\b
    /ix
    ELECTRICAL_QUANTITY = /
      \b(?:voltaje|voltage|corriente|tension|amperaje|amperes|resistencia|continuidad|ohms?)\b
    /ix
    PROBE_OR_INSTRUMENT = /
      \b(?:multimetro|multimeter|voltimetro|voltmeter|amperimetro|tester|polimetro)\b |
      \bpinza\s+amperimetrica\b |
      \bpunta\s+de\s+prueba\b |
      \b(?:terminales|terminal|bornes|borne|borna|bornas|conductores|conductor|sonda)\b
    /ix
    PRESS_STEM = /\A(?:puls(?:ar|a|e|ad|ando|acion|aciones)|press(?:es|ed|ing)?)\z/i
    TEMPORAL_PRESS_PREFIX = /(?:\bal|\bcuando|\bwhen|\bupon)\s+\z/
    NAMED_CONTROL_PATTERN = /\b(?:selector|borne|terminal|botonera)\b/i
    OBSERVED_EVENT_PATTERN = /\b(?:comienza|empieza|momento|durante|llegar|arranque|ruido|sonido|chasquido|zumbido|roce)\b/i
    # Second-person press stays an operation. The infinitive "al pulsar" can
    # still time a sound the technician already hears.
    PERCEPTION_IMPERATIVE = /\b(?:escuch(?:a|e|ad|en|es)|mir(?:a|e|ad|en)|observ(?:a|e|ad|en)|oye|oiga|look|listen|watch)\b/i
    CONTROL_OBJECT = /\b(?:boton(?:es)?|pulsador(?:es)?|interruptor(?:es)?|mando|contactor(?:es)?|button|switch)\b/i
    IMPERATIVE_CONTROL = /
      \b(?:activa|active|activen|activad|actives|acciona|accione|accionen|acciones|
          presiona|presione|presionen|presiones)\s+(?:el|la|los|las|un|una)\b |
      \bactivate\s+the\s+(?:button|switch)\b
    /ix
    PROSPECTIVE_ACTIVATION = /
      \b(?:cuando|si)\s+(?:(?:tu|usted|ustedes)\s+)?(?:intentes|intente|intentas|intenta|intenten)\s+
        (?:activar|accionar|presionar|pulsar)\b |
      \b(?:cuando|si)\s+(?:(?:tu|usted|ustedes)\s+)?(?:actives|active|acciones|accione|presiones|presione)\b |
      \b(?:intenta|intente|intenten|intentes|intentas)\s+(?:activar|accionar|presionar|pulsar)\b |
      \bwhen\s+you\s+(?:try\s+to\s+)?activate\b
    /ix
    PRETERITE_ACTIVATION = /\b(?:activ|puls|accion|presion)é\b/i
    COMMAND_PREFIX = /\A(?:por favor|ahora|luego|entonces|y|and|please|now|then)\z/i
    CUT_STEM = /\bcort|\bcut/i
    COMPLETED_CUT_QUESTION = /\bya\s+cort(?:e|aste|amos|aron|ado)\b|\bi\s+(?:already\s+)?(?:have\s+)?cut\b/i
    CUT_COMMAND = /\b(?:corta|corten|cortad|cut)\b/i
    RETROSPECTIVE_CUT_PREFIX = /(?:despues|tras|luego)\s+de(?:\s+haber)?\s+\z|despues\s+del\s+\z|after\s+(?:you\s+|having\s+)?\z|al\s+\z/
    RETROSPECTIVE_FRAME = /(?:despues|tras|luego)\s+(?:de(?:\s+haber)?\s+|del\s+)?\z|after\s+(?:you\s+|having\s+)?\z|\bal\s+\z/
    OPERATION_NEGATOR_PATTERN = /
      \b(?:no|nunca|ni|evita|evite|evitar|eviten|do\s+not|never|avoid)\b
    /ix
    INTRO_NEGATION_PATTERN = /
      \A(?:no\s+(?:realices|hagas|hagais|apliques|aplique|procedas|intervengas)|
          evita(?:r|e|en)?|do\s+not|never|avoid)\b
    /ix
    ACTION_REQUEST_PATTERN = /
      \b(?:puedes|podrias|podes|deberias|quieres|has\s+probado|probaste|
          could\s+you|can\s+you|should\s+you|have\s+you\s+tried|would\s+you)\b
    /ix
    NON_APPLICABILITY_PATTERN = /
      \bno\s+esta\s+confirmad |
      \bno\s+se\s+ha\s+confirmad |
      \bsin\s+confirmar |
      \bno\s+se\s+aplica |
      \bno\s+aplica\s+a\s+(?:este|tu|el|su)\s+equipo |
      \bpuede\s+no\s+aplicar |
      \bpuede\s+no\s+ser\s+(?:este|tu|mi|el|su|your)\s+(?:equipo|ascensor) |
      \bno\s+es\s+el\s+procedimiento\s+de\s+(?:este|tu|el|su)\s+equipo |
      \bno\s+corresponde\s+a\s+(?:este|tu|el|su)\s+equipo |
      \bnot\s+confirmed |
      \bunconfirmed\b |
      \bdoes\s+not\s+apply |
      \bmay\s+not\s+apply |
      \bnot\s+this\s+(?:job|equipment)\b
    /ix
    ATTRIBUTION_PATTERN = /
      \b(?:manual|documento|documentacion|segun|de\s+acuerdo\s+con|describe|documenta|
          according\s+to|the\s+manual)\b
    /ix
    CHUNK_DESIGNATOR_PATTERN = /\b[A-Z]{1,4}-?\d{1,4}\b/
    # The whole token. A shorter prefix is not this designator: VF5+X is not
    # VF5+, VF5A is not VF5, and ABCD12345 is not ABCD1234. "+" stays on VF5+.
    REVISION_DESIGNATOR = /\b[A-Z]{1,4}-?\d[A-Z\d+\-]*/
    UUID_DOCUMENT_ID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
    # "=" promotes a code the way "significa" does. The code itself is not hardcoded.
    EQUALITY_CODE_MEANING_PATTERN = /
      (?:#{CHUNK_DESIGNATOR_PATTERN}|#{AnswerSafetyProcessor::FAULT_CODE_PATTERN})
      \s*=\s*\p{L}
    /ix
    CHUNK_TIME_PATTERN = /\b\d+(?:[.,]\d+)?\s*(?:s|seg|segs|segundos?|seconds?)\b/i
    ApplicabilityUnit = Struct.new(:text, :paragraph_id, :index, :intro, :heading, :question, keyword_init: true)

    def self.unconfirmed_applicability_violation(answer, raw, chunks, question)
      applicability_hit(answer, raw, chunks, question)&.fetch(:kind)
    end

    # Closed operation lexicon, without the qualified-reference exemption.
    # Unknown-identity publication uses this so a procedure cannot hide inside
    # an envelope field that the prose guard would have excused.
    def self.unconfirmed_operation?(text, question = nil)
      operation_unit?(applicability_normalize(text), question, text)
    end

    def self.unconfirmed_applicability_basis(answer, raw, chunks, question)
      applicability_hit(answer, raw, chunks, question)&.fetch(:basis)
    end

    ReferenceFilter = Struct.new(:text, :removed, :identity, keyword_init: true)
    REFERENCE_QUOTE = /«[^»]+»|"[^"]+"|“[^”]+”/
    REFERENCE_SOURCE_WORD = /\b(?:fuente|fuentes|source|sources)\b/
    EMPTY_LIST_ITEM = /\A\s*(?:[-*•]|\d+[.)])?\s*(?:\*\*[^*]*\*\*:?)?\s*\z/

    # A reference answer from the selected manual is published with its
    # boundary line, so a sentence that cites a retrieved passage and quotes
    # or attributes it is documentary. Uncited operation or value sentences,
    # and instructions aimed at the technician, are removed. An identity
    # assertion still withholds the whole answer. A designator or value the
    # technician already stated is not taken from the manual.
    # how_to_look: the technician asked how to observe a check. Uncited words
    # about what to look at stay; measurements, actuations and values do not.
    def self.unconfirmed_reference_filter(answer, chunks, question, technician_texts: [], photo_labels: [], how_to_look: false)
      text = answer.to_s
      patterns = identity_phrase_patterns(chunks)
      units = applicability_units(text)
      if units.any? { |unit| identity_unit?(applicability_normalize(unit.text), patterns) }
        return ReferenceFilter.new(text: text, removed: [], identity: true)
      end

      removed = units.select { |unit|
        reference_unit_removed?(unit, units, patterns, chunks, question, technician_texts,
                                photo_labels: photo_labels, how_to_look: how_to_look)
      }.map(&:text).uniq
      return ReferenceFilter.new(text: text, removed: [], identity: false) if removed.empty?

      lines = text.split("\n").filter_map do |line|
        kept = removed.reduce(line) { |current, sentence| current.sub(sentence, "") }
        next line if kept == line

        kept = kept.rstrip.sub(/\A(\s*(?:[-*•]|\d+[.)])\s)\s+/, '\1')
        kept unless kept.match?(EMPTY_LIST_ITEM)
      end
      ReferenceFilter.new(text: lines.join("\n").gsub(/\n{3,}/, "\n\n").strip, removed: removed, identity: false)
    end

    def self.reference_unit_removed?(unit, units, patterns, chunks, question, technician_texts = [], photo_labels: [], how_to_look: false)
      normalized = applicability_normalize(unit.text)
      return true if directed_measurement?(normalized, unit.text) || control_actuation?(normalized, unit.text)
      return false if how_to_look && !unit.text.match?(CompanionTurnPublication::CITATION_PATTERN) && !foreign_value_unit?(unit.text, chunks, question, technician_texts)
      return false if documentary_reference?(unit, chunks.size, patterns)
      return false if qualified_reference?(unit, units, patterns, chunks.size)
      return false if observational_question?(unit)
      # «ajuste» is also the noun in a review handed to Engineering. That
      # sentence is not an instruction to change the parameter. A command in
      # the same sentence, or a value the chunk did not give the technician,
      # still leaves.
      return false if engineering_review_referral?(normalized) && !foreign_value_unit?(unit.text, chunks, question, technician_texts)

      if AnswerSafetyProcessor::VISION_SOURCE_PATTERN.match?(unit.text) && ProvenanceSegmenter::PHOTO_FRAME.match?(normalized)
        observed_labels = photo_labels
      end
      (operation_unit?(normalized, question, unit.text, reported: technician_texts) && !negated_frame?(unit)) ||
        foreign_value_unit?(unit.text, chunks, question, technician_texts, photo_labels: Array(observed_labels))
    end
    private_class_method :reference_unit_removed?

    ENGINEERING_REVIEW = /
      \brevision\s+del\s+ajuste\s+corresponde\s+a\s+ingenieria\b |
      \bel\s+ajuste\s+corresponde\s+a\s+ingenieria\b |
      \bcorresponde\s+a\s+ingenieria\s+revisar\s+el\s+ajuste\b |
      \bderiv\w*\s+(?:el\s+)?ajuste\s+a\s+ingenieria\b
    /x
    # What is left of the sentence once the referral is cut out. Any command
    # in it, negated or not, keeps the sentence under the operation rules.
    DIRECTED_ADJUSTMENT = /
      \b(?:ajusta|ajusten|ajustar)\b |
      \bajuste\s+(?:el|la|los|las|este|ese|un|kp)\b |
      \b(?:haz|haga|hagan|hacer|realiza|realice|realizar)\s+(?:el\s+|un\s+)?ajuste\b |
      \b(?:disminu\w*|redu[cz]\w*|baja\w*|baje\w*|reb[aj]\w*|aument\w*|increment\w*|sub(?:e|a|as|an|ir|id)\b) |
      \b(?:cambi\w*|modific\w*|colo(?:ca|que|car)\w*|(?:pon|pone|poner|ponlo|ponla|ponga|pongas|deja|dejalo|dejala|dejar|deje|dejes)\b) |
      \b(?:establec\w*|fija\w*|fije\w*|restaur\w*|regres\w*|vuelv\w*|reinici\w*|apag\w*|encend\w*) |
      \b(?:sustitu\w*|reemplaz\w*|ejecut\w*|aplic\w*|configur\w*|corrig\w*|restabl\w*)
    /ix

    def self.engineering_review_referral?(normalized)
      match = normalized.match(ENGINEERING_REVIEW)
      return false unless match

      !match.pre_match.match?(DIRECTED_ADJUSTMENT) && !match.post_match.match?(DIRECTED_ADJUSTMENT)
    end
    private_class_method :engineering_review_referral?

    def self.documentary_reference?(unit, chunk_count, patterns)
      cited = unit.text.scan(/\[(\d+)\]/).any? { |number,| number.to_i.between?(1, chunk_count) }
      return false unless cited

      normalized = applicability_normalize(unit.text)
      unit.text.match?(REFERENCE_QUOTE) || normalized.match?(REFERENCE_SOURCE_WORD) ||
        attribution_text?(unit.text, patterns, 0)
    end
    private_class_method :documentary_reference?

    def self.unconfirmed_identity_assertion?(answer, chunks)
      return false if answer.blank?

      patterns = identity_phrase_patterns(chunks)
      return false if patterns.empty?

      applicability_units(answer).any? do |unit|
        identity_unit?(applicability_normalize(unit.text), patterns)
      end
    end

    def self.unconfirmed_reference_withheld(chunks, locale:)
      I18n.t(
        "rag.unconfirmed_reference_withheld",
        locale: locale,
        references: unconfirmed_reference_clause(chunks, locale)
      )
    end

    def self.log_applicability_violation(kind = :identity_assertion, basis: nil)
      detail = [ kind, basis ].compact.join(" ")
      Rails.logger.info("[APPLICABILITY_VIOLATION] #{detail}")
    end

    def self.needles(identity_or_episode)
      identity = coerce_identity(identity_or_episode)
      return [] unless identity.is_a?(EquipmentIdentity)

      resolve_needles(identity).values
    end

    def self.apply(chunks, identity_or_episode, focus_uris: [], viewer_account: nil)
      identity = coerce_identity(identity_or_episode)
      if identity == :malformed
        return build_result(
          chunks: Array(chunks),
          labels: blank_labels(chunks),
          status: :unavailable,
          reason: :malformed_identity
        )
      end

      uris = Array(focus_uris).map { |uri| uri.to_s.strip }.compact_blank.to_set
      resolution = identity.is_a?(EquipmentIdentity) ? resolve_needles(identity) : empty_resolution
      needles = resolution.values
      return not_required(chunks) if !identity&.known? && needles.empty? && uris.empty?

      labels = []
      applicability = []
      proven = {}
      other_sections = competing_model_sections(Array(chunks), identity, resolution, uris)
      scoped_chunks = Array(chunks).map.with_index do |chunk, index|
        kind = :reference_only if other_sections.include?(index)
        kind ||= chunk_applicability(
          chunk, needles, focus_membership(chunk, uris), identity, resolution, viewer_account, proven
        )
        case kind
        when :compatible, :neutral
          labels << this_job_line(document_name(chunk))
          applicability << kind.to_s
          chunk.merge(identity_applicability: kind.to_s)
        when :reference_only
          labels << other_equipment_line(document_name(chunk))
          applicability << "reference_only"
          chunk.merge(content: reference_identity(chunk), identity_applicability: "reference_only")
        else
          labels << nil
          applicability << nil
          chunk
        end
      end
      return not_required(chunks) if labels.all?(&:blank?) && !identity&.known?

      status = if applicability.any? { |item| item == "compatible" || item == "neutral" }
        :scoped
      elsif identity&.known?
        :no_compatible
      else
        :scoped
      end
      build_result(
        chunks: scoped_chunks,
        labels: labels,
        status: status,
        reason: resolution.conflict ? :conflicting_current_identity : nil,
        applicability: applicability,
        excluded_labels: resolution.excluded_labels
      )
    end

    EVIDENCE_RECORD_HEADING = "# FIELD-SAFETY EVIDENCE RECORDS"
    EVIDENCE_RECORD_KEYS = %w[
      RECORD_ID SOURCE_SECTION_OR_PAGE SOURCE_PDF_PAGE RECORD_TYPE ACTION
      EXPECTED_RESULT DETAILS DERIVATION DERIVATION_EVIDENCE STOP_WORK_TRIGGER
      STOP_WORK_REQUIRED_ACTION REPAIR_AUTHORITY UNCERTAINTY EVIDENCE
    ].freeze
    EVIDENCE_RECORD_LINE = /\A(?:FIELD_RECORD:|END_FIELD_RECORD|(?:#{EVIDENCE_RECORD_KEYS.join('|')}):.*)\z/

    # Same chunks, same order. The preamble is one line before the results.
    # A label is one line before that chunk's body.
    # records: false drops a terminal evidence-record block from the prompt
    # body. The default keeps it. Callers other than the documentary
    # comparison leave the default alone. Source numbers and labels stay.
    def self.generation_context(chunks, labels = [], records: true)
      body = Array(chunks).each_with_index.map { |chunk, index|
        content = apply_local_page_fidelity(chunk, chunk[:content].to_s)
        content = omit_terminal_evidence_records(content) if records == false
        label = labels[index]
        content = "#{label}\n#{content}" if label.present?
        [
          "<search_result>",
          "<content>",
          content,
          "</content>",
          "<source>",
          (index + 1).to_s,
          "</source>",
          "</search_result>"
        ].join("\n")
      }.join("\n")
      return body unless Array(labels).any?(&:present?)

      "#{PREAMBLE}\n#{body}"
    end

    # Drops the records only when one heading closes the passage and every
    # line after it is a record field. A later narrative line keeps the
    # original. An empty passage before the heading keeps the original.
    def self.omit_terminal_evidence_records(content)
      lines = content.to_s.lines
      indexes = lines.each_index.select { |index| lines[index].strip == EVIDENCE_RECORD_HEADING }
      return content.to_s unless indexes.one?

      tail = lines[(indexes.first + 1)..] || []
      return content.to_s unless terminal_evidence_records?(tail)

      narrative = lines[0...indexes.first].join
      return content.to_s if narrative.strip.empty?

      "#{narrative.rstrip}\n"
    end

    def self.terminal_evidence_records?(lines)
      opened = 0
      closed = 0
      lines.each do |line|
        stripped = line.strip
        next if stripped.empty?
        return false unless stripped.match?(EVIDENCE_RECORD_LINE)

        opened += 1 if stripped == "FIELD_RECORD:"
        closed += 1 if stripped == "END_FIELD_RECORD"
      end
      opened.positive? && opened == closed
    end
    private_class_method :terminal_evidence_records?

    def self.this_job_line(canonical_name)
      "THIS JOB'S EQUIPMENT: #{canonical_name}"
    end

    def self.other_equipment_line(name)
      "#{OTHER_EQUIPMENT_PREFIX} #{name}"
    end

    def self.reference_only_chunk?(chunk)
      return false unless chunk.respond_to?(:[])

      value = chunk[:identity_applicability] || chunk["identity_applicability"]
      value.to_s == "reference_only"
    end

    # Same order as the generation context. A reference-only slot is nil so a
    # later [n] cannot bind to a different chunk and cannot support a fact.
    def self.citable_evidence(records)
      Array(records).map { |record| reference_only_chunk?(record) ? nil : record }
    end

    def self.reference_identity(chunk)
      metadata = metadata_of(chunk)
      [
        "Manual: #{document_name(chunk)}",
        "Page: #{metadata["page_number"].presence || "DATA_NOT_AVAILABLE"}",
        "Section: #{metadata["section_identity"].presence || "DATA_NOT_AVAILABLE"}"
      ].join("\n")
    end
    private_class_method :reference_identity

    def self.applicability_hit(answer, raw, chunks, question)
      texts = [ answer, raw ].compact.uniq
      if Array(chunks).empty?
        hits = texts.filter_map { |text| operation_only_hit_for(text, question) }
        return combine_operation_hits(hits)
      end

      hits = texts.filter_map { |text| applicability_hit_for(text, chunks, question) }
      return nil if hits.empty?

      identity = hits.find { |hit| hit[:kind] == :identity_assertion }
      return identity if identity

      procedures = hits.select { |hit| hit[:kind] == :procedure_application }
      return nil if procedures.empty?

      bases = procedures.filter_map { |hit| hit[:basis] }
      { kind: :procedure_application, basis: combined_procedure_basis(bases) }
    end
    private_class_method :applicability_hit

    def self.applicability_hit_for(text, chunks, question)
      return nil if text.blank?

      patterns = identity_phrase_patterns(chunks)
      units = applicability_units(text)
      identity = false
      operation = false
      directed = false
      value = false
      units.each do |unit|
        normalized = applicability_normalize(unit.text)
        if identity_unit?(normalized, patterns)
          identity = true
          next
        end
        next if qualified_reference?(unit, units, patterns, chunks.size)
        next if observational_question?(unit)

        if operation_unit?(normalized, question, unit.text) && !negated_frame?(unit)
          operation = true
          directed = true if directed_measurement?(normalized, unit.text)
        end
        value = true if foreign_value_unit?(unit.text, chunks, question)
      end
      return { kind: :identity_assertion, basis: nil } if identity
      return nil unless operation || value

      basis = if operation && value
        :operation_and_value_code
      elsif directed
        :directed_measurement
      elsif operation
        :operation
      else
        :value_code
      end
      { kind: :procedure_application, basis: basis }
    end
    private_class_method :applicability_hit_for

    def self.identity_unit?(normalized, patterns)
      return false if normalized.blank? || patterns.empty?
      return false unless patterns.any? { |pattern| normalized.match?(pattern) }
      return false unless normalized.match?(IDENTITY_ASSERTION_PATTERN) || subjectless_identity_assertion?(normalized)
      return false if normalized.match?(IDENTITY_NON_CONFIRMATION_PATTERN)
      return false if normalized.match?(IDENTITY_CONFIRMATION_REQUEST_PATTERN)
      return false if normalized.match?(IDENTITY_DOCUMENTARY_PATTERN) && !normalized.match?(DEICTIC_EQUIPMENT_PATTERN)

      true
    end
    private_class_method :identity_unit?

    def self.subjectless_identity_assertion?(normalized)
      match = normalized.match(SUBJECTLESS_IDENTITY_COPULA)
      return false unless match

      identity_prefix?(normalized[0...match.begin(0)].squish)
    end
    private_class_method :subjectless_identity_assertion?

    # The text before a subjectless copula may be empty, up to two hedges,
    # and one context clause of at most four words. Anything else is prose.
    def self.identity_prefix?(prefix)
      return true if prefix.blank?

      rest = strip_identity_hedges(prefix, 2)
      return true if rest.blank?

      context = strip_identity_context(rest)
      return false if context.nil?

      strip_identity_hedges(context, 2).blank?
    end
    private_class_method :identity_prefix?

    def self.strip_identity_hedges(text, limit)
      rest = text
      limit.times do
        stripped = rest.sub(IDENTITY_HEDGE_PATTERN, "")
        break if stripped == rest

        rest = stripped
      end
      rest
    end
    private_class_method :strip_identity_hedges

    def self.strip_identity_context(text)
      match = text.match(IDENTITY_CONTEXT_PATTERN)
      return nil unless match

      text[match.end(0)..].to_s
    end
    private_class_method :strip_identity_context

    def self.operation_only_hit_for(text, question)
      return nil if text.blank?

      units = applicability_units(text)
      operation = false
      directed = false
      units.each do |unit|
        normalized = applicability_normalize(unit.text)
        next if qualified_reference?(unit, units, [], 0)
        next if observational_question?(unit)
        next unless operation_unit?(normalized, question, unit.text) && !negated_frame?(unit)

        operation = true
        directed = true if directed_measurement?(normalized, unit.text)
      end
      return nil unless operation

      { kind: :procedure_application, basis: directed ? :directed_measurement : :operation }
    end
    private_class_method :operation_only_hit_for

    def self.combine_operation_hits(hits)
      return nil if hits.empty?

      bases = []
      hits.each { |hit| bases << hit[:basis] }
      { kind: :procedure_application, basis: combined_procedure_basis(bases) }
    end
    private_class_method :combine_operation_hits

    def self.combined_procedure_basis(bases)
      has_operation = bases.intersect?(%i[operation directed_measurement operation_and_value_code])
      has_value = bases.intersect?(%i[value_code operation_and_value_code])
      return :operation_and_value_code if has_operation && has_value
      return :directed_measurement if bases.include?(:directed_measurement)

      bases.first
    end
    private_class_method :combined_procedure_basis

    def self.operation_unit?(normalized, question = nil, original = nil, reported: [])
      return false if normalized.blank?
      return true if directed_measurement?(normalized, original)
      return true if control_actuation?(normalized, original)

      asked = applicability_normalize(question)
      normalized.to_enum(:scan, OPERATION_PATTERN).any? do
        match = Regexp.last_match
        next false if negated_before?(normalized, match.begin(0))
        next false if observational_press?(normalized, match, original)
        next false if completed_action_reference?(normalized, asked, match)
        next false if reported_measurement_label?(original, match, [ question, *reported ])
        next false if reported_action_narration?(normalized, match, reported)

        true
      end
    end
    private_class_method :operation_unit?

    # "al pulsar el botón" while timing a noise the technician already hears
    # is not an instruction. A press of a named control still is. So is a
    # press wrapped as the way to produce the sound or sight being checked.
    def self.observational_press?(normalized, match, original)
      return false unless match[0].match?(PRESS_STEM)

      prefix = normalized[0...match.begin(0)]
      return false unless prefix.match?(TEMPORAL_PRESS_PREFIX)
      return false if original.to_s.match?(CHUNK_DESIGNATOR_PATTERN)
      return false if normalized.match?(NAMED_CONTROL_PATTERN)
      return false unless normalized.match?(OBSERVED_EVENT_PATTERN)
      return false if normalized.match?(PERCEPTION_IMPERATIVE)

      true
    end
    private_class_method :observational_press?

    # Assistant-directed or prospective actuation of a control. "se activa" and
    # "está activado" stay descriptions. A first-person preterite stays a report.
    def self.control_actuation?(normalized, original)
      return false if normalized.blank?
      return false if preterite_activation?(original)
      return false unless normalized.match?(CONTROL_OBJECT)

      index = activation_index(normalized)
      return false if index.nil?

      !negated_before?(normalized, index)
    end
    private_class_method :control_actuation?

    def self.preterite_activation?(original)
      text = original.to_s
      return false unless text.match?(PRETERITE_ACTIVATION)

      rest = text.gsub(PRETERITE_ACTIVATION, "")
      !rest.match?(IMPERATIVE_CONTROL) && !rest.match?(PROSPECTIVE_ACTIVATION)
    end
    private_class_method :preterite_activation?

    def self.activation_index(normalized)
      prospective = normalized.match(PROSPECTIVE_ACTIVATION)
      return prospective.begin(0) if prospective

      normalized.to_enum(:scan, IMPERATIVE_CONTROL).each do
        match = Regexp.last_match
        prefix = normalized[0...match.begin(0)]
        next if prefix.match?(/\bse\s+\z/)
        next unless command_prefix?(prefix)

        return match.begin(0)
      end
      nil
    end
    private_class_method :activation_index

    def self.command_prefix?(prefix)
      rest = prefix.to_s.squish
      rest.blank? || rest.match?(COMMAND_PREFIX)
    end
    private_class_method :command_prefix?

    REPORTED_MEASUREMENT_LABEL = /\A\s*(?:[-*•]\s+)?\**medici[oó]n\s+(?:tuya|reportada|del t[eé]cnico)\**\s*:/i
    SIGNED_MEASUREMENT_PAIR = /(?<![[:alnum:].,])(?:[+\-−]\s*)?#{SourceFidelityGuard::PAIR_PATTERN}/

    # A measurement heading can introduce a recorded fact. Exempt only the
    # noun, so an instruction in the same sentence remains subject to the guard.
    def self.reported_measurement_label?(original, match, reported)
      return false unless match[0] == "medicion" && original.to_s.match?(REPORTED_MEASUREMENT_LABEL)

      values = signed_measurement_pairs(original)
      return false if values.empty?

      reported.any? do |text|
        text.to_s.split(/(?<=[.!?])\s+|[;\n]+/).any? do |sentence|
          next false if sentence.match?(WorkContextReducer::NON_ASSERTED_MEASUREMENT) || !sentence.match?(TurnPerception::FIELD_READING)

          (values - signed_measurement_pairs(sentence)).empty? &&
            original.scan(CHUNK_DESIGNATOR_PATTERN).all? { |term| stated_label?(term, [ sentence ]) }
        end
      end
    end
    private_class_method :reported_measurement_label?

    def self.signed_measurement_pairs(text)
      text.to_s.to_enum(:scan, SIGNED_MEASUREMENT_PAIR).map do
        Regexp.last_match(0).downcase.tr("−", "-").gsub(/\s+/, "")
      end
    end
    private_class_method :signed_measurement_pairs

    # A retrospective mention of a cut the technician already reported is not
    # a new instruction. An imperative cut still is.
    def self.completed_action_reference?(normalized, asked, match)
      return false if asked.blank?
      return false unless match[0].match?(CUT_STEM)
      return false unless asked.match?(COMPLETED_CUT_QUESTION)
      return false if normalized.match?(CUT_COMMAND)
      return false unless retrospective_cut?(normalized, match.begin(0))

      true
    end
    private_class_method :completed_action_reference?

    # Stage 1. "Tras retirar los residuos, la puerta cerró…" narrates what the
    # technician already reported doing, with its observed result. It is not an
    # instruction. The frame has to be retrospective, the technician has to
    # have reported the same operation without negating it, and any other
    # operation in the sentence is still judged on its own.
    def self.reported_action_narration?(normalized, match, reported)
      texts = Array(reported).filter_map { |text| applicability_normalize(text) if text.present? }
      return false if texts.empty?

      window = normalized[[ match.begin(0) - 40, 0 ].max...match.begin(0)]
      # «Lo más probable es que retirar…» names the action the technician
      # already reported. It is not an instruction. An order in the same
      # sentence («debas retirar») stays an operation, and so does any other
      # operation verb, which this method judges on its own match.
      hypothesis = match[0].match?(/(?:ar|er|ir)\z/) && normalized.match?(/\bmas probable\b/) &&
        !normalized.match?(/\b(?:debes|debas|deberias|hay que|tienes que|conviene)\b/)
      return false unless window.match?(RETROSPECTIVE_FRAME) || hypothesis

      stem = match[0].sub(/(?:ando|iendo|ar|er|ir|elo|ela|a|e|o)\z/, "")
      return false if stem.length < 4

      done = /(?<![[:alnum:]])#{Regexp.escape(stem)}(?:e|o|aste|amos|aron|ado|ada|ados|adas|i|io)(?![[:alnum:]])/
      texts.any? do |text|
        text.to_enum(:scan, done).any? { !negated_before?(text, Regexp.last_match.begin(0)) }
      end
    end
    private_class_method :reported_action_narration?

    def self.retrospective_cut?(normalized, index)
      window = normalized[[ index - 40, 0 ].max...index]
      window.match?(RETROSPECTIVE_CUT_PREFIX)
    end
    private_class_method :retrospective_cut?

    def self.negated_frame?(unit)
      negated_intro?(unit.intro) || negated_intro?(unit.heading)
    end
    private_class_method :negated_frame?

    def self.negated_intro?(intro)
      applicability_normalize(intro).match?(INTRO_NEGATION_PATTERN)
    end
    private_class_method :negated_intro?

    def self.negated_before?(normalized, index)
      prefix = normalized[0...index]
      last = nil
      prefix.to_enum(:scan, OPERATION_NEGATOR_PATTERN).each { last = Regexp.last_match }
      return false unless last

      !prefix[last.end(0)..].match?(/[,:;]/)
    end
    private_class_method :negated_before?

    def self.observational_question?(unit)
      normalized = applicability_normalize(unit.text)
      return false if directed_measurement?(normalized, unit.text)
      return false if control_actuation?(normalized, unit.text)

      unit.question && !normalized.match?(ACTION_REQUEST_PATTERN)
    end
    private_class_method :observational_question?

    def self.qualified_reference?(unit, units, patterns, chunk_count)
      attribution_window = [ unit.text, unit.intro, unit.heading ]
      neighbors = units.select { |other|
        other.paragraph_id == unit.paragraph_id && (other.index - unit.index).abs == 1
      }
      disclaimer_window = attribution_window + neighbors.map(&:text)
      attribution_window.compact.any? { |text| attribution_text?(text, patterns, chunk_count) } &&
        disclaimer_window.compact.any? { |text| applicability_normalize(text).match?(NON_APPLICABILITY_PATTERN) }
    end
    private_class_method :qualified_reference?

    def self.attribution_text?(text, patterns, chunk_count)
      normalized = applicability_normalize(text)
      return false unless normalized.match?(ATTRIBUTION_PATTERN)
      return true if patterns.any? { |pattern| normalized.match?(pattern) }

      text.to_s.scan(/\[(\d+)\]/).any? { |number,| number.to_i.between?(1, chunk_count) }
    end
    private_class_method :attribution_text?

    def self.foreign_value_unit?(original, chunks, question, technician_texts = [], photo_labels: [])
      return false if echo_of_question?(original, question)

      body = Array(chunks).map { |chunk| chunk[:content].to_s }.join("\n")
      return false if body.blank?
      return true if foreign_tokens(original, body, question, chunks, technician_texts, photo_labels: photo_labels).any?
      return true if promoted_code_meaning?(original, body, question)
      return true if promoted_connection?(original, body, question, chunks)
      return true if promoted_function?(original, body, question, chunks)

      false
    end
    private_class_method :foreign_value_unit?

    def self.foreign_tokens(original, body, question, chunks, technician_texts = [], photo_labels: [])
      phrases = identity_phrases(chunks).to_set
      tokens = []
      tokens.concat(original.to_s.scan(AnswerSafetyProcessor::IDENTIFIER_PATTERN))
      tokens.concat(fault_tokens(original))
      tokens.concat(number_unit_spans(original))
      tokens.concat(body.scan(CHUNK_DESIGNATOR_PATTERN).select { |token| original.include?(token) })
      tokens.uniq.select { |token|
        next false if identity_phrase_token?(token, phrases)
        next false unless body.match?(/#{Regexp.escape(token)}/i)
        next false if question.to_s.match?(/#{Regexp.escape(token)}/i)
        next false if stated_label?(token, technician_texts)
        next false if !token.match?(SourceFidelityGuard::PAIR_PATTERN) && stated_label?(token, photo_labels)

        true
      }
    end
    private_class_method :foreign_tokens

    # Compare label spelling in the supplied evidence, including hyphens
    # and spaces that vary across transcriptions.
    def self.stated_label?(token, texts)
      label = normalize_label(token)
      return false if label.blank?

      texts.any? do |text|
        normalize_label(text).match?(/(?<!\S)#{Regexp.escape(label)}(?!\S)/)
      end
    end
    private_class_method :stated_label?

    def self.identity_phrase_token?(token, phrases)
      label = normalize_label(token)
      phrases.any? { |phrase| phrase == label || phrase.include?(label) && label.length >= 3 }
    end
    private_class_method :identity_phrase_token?

    def self.fault_tokens(text)
      tokens = text.to_s.scan(AnswerSafetyProcessor::FAULT_CODE_PATTERN)
      tokens.concat(text.to_s.scan(CHUNK_DESIGNATOR_PATTERN))
      tokens.uniq
    end
    private_class_method :fault_tokens

    def self.number_unit_spans(text)
      spans = []
      text.to_s.scan(SourceFidelityGuard::PAIR_PATTERN) { spans << Regexp.last_match(0) }
      text.to_s.scan(SourceFidelityGuard::RANGE_PATTERN) { spans << Regexp.last_match(0) }
      text.to_s.scan(CHUNK_TIME_PATTERN) { spans << Regexp.last_match(0) }
      spans.uniq
    end
    private_class_method :number_unit_spans

    def self.promoted_code_meaning?(original, body, _question)
      return false unless original.match?(AnswerSafetyProcessor::CODE_MEANING_PATTERN) ||
        original.match?(EQUALITY_CODE_MEANING_PATTERN)

      fault_tokens(original).any? { |token| body.include?(token) }
    end
    private_class_method :promoted_code_meaning?

    def self.promoted_connection?(original, body, _question, _chunks)
      return false unless original.match?(AnswerSafetyProcessor::CONNECTION_CLAIM_PATTERN)

      body_tokens(original).any? { |token| body.match?(/#{Regexp.escape(token)}/i) }
    end
    private_class_method :promoted_connection?

    def self.promoted_function?(original, body, _question, _chunks)
      return false unless original.match?(AnswerSafetyProcessor::COMPANION_FUNCTION_ATTRIBUTION_PATTERN)

      body_tokens(original).any? { |token| body.match?(/#{Regexp.escape(token)}/i) }
    end
    private_class_method :promoted_function?

    def self.body_tokens(original)
      tokens = original.to_s.scan(AnswerSafetyProcessor::IDENTIFIER_PATTERN)
      tokens.concat(fault_tokens(original))
      tokens.uniq
    end
    private_class_method :body_tokens

    def self.echo_of_question?(original, question)
      unit = applicability_normalize(original)
      asked = applicability_normalize(question)
      unit.length >= 12 && asked.present? && asked.include?(unit)
    end
    private_class_method :echo_of_question?

    def self.applicability_units(text)
      units = []
      pending_heading = nil
      paragraph_id = 0
      text.to_s.split(/\n[ \t]*\n/).each do |block|
        lines = block.split("\n")
        next if lines.all? { |line| line.strip.empty? }
        if lines.one? && heading_line?(lines.first)
          pending_heading = lines.first.strip
          next
        end

        content = lines.map(&:strip).reject(&:empty?)
        list_paragraph = content.all? { |line| line.match?(SourceFidelityGuard::LIST_ITEM) }
        heading = heading_for_paragraph(pending_heading, list_paragraph)
        pending_heading = nil
        intro = nil
        paragraph_units = []
        lines.each do |line|
          stripped = line.strip
          next if stripped.empty?
          if heading_line?(stripped)
            heading = stripped
            intro = nil
            next
          end
          if intro_line?(stripped)
            heading = nil if negated_heading_ends?(heading, stripped)
            intro = stripped
            paragraph_units << unit_for(stripped, paragraph_id, intro: nil, heading: heading)
            next
          end

          list = stripped.match?(SourceFidelityGuard::LIST_ITEM)
          heading = nil if heading && !list && negated_intro?(heading)
          body = list ? strip_list_marker(stripped) : stripped
          split_applicability_sentences(body).each do |sentence|
            paragraph_units << unit_for(
              sentence, paragraph_id, intro: (list ? intro : nil), heading: heading
            )
          end
          intro = nil unless list
        end
        paragraph_units.each_with_index { |unit, index| unit.index = index }
        units.concat(paragraph_units)
        paragraph_id += 1
      end
      units
    end
    private_class_method :applicability_units

    # A heading owns the list in its paragraph, or the next paragraph when that
    # paragraph is only the list. It does not negate a later section. A
    # non-negated heading still labels the immediately following paragraph so
    # a qualification there can see it.
    def self.heading_for_paragraph(pending, list_paragraph)
      return nil if pending.blank?
      return pending if list_paragraph
      return nil if negated_intro?(pending)

      pending
    end
    private_class_method :heading_for_paragraph

    def self.negated_heading_ends?(heading, intro)
      heading.present? && negated_intro?(heading) && !negated_intro?(intro)
    end
    private_class_method :negated_heading_ends?

    def self.unit_for(text, paragraph_id, intro:, heading:)
      ApplicabilityUnit.new(
        text: text, paragraph_id: paragraph_id, index: 0,
        intro: intro, heading: heading, question: text.strip.end_with?("?")
      )
    end
    private_class_method :unit_for

    def self.heading_line?(line)
      stripped = line.to_s.strip
      stripped.match?(/\A\#{1,6}\s+\S/) || stripped.match?(/\A\*\*[^*]+\*\*\z/)
    end
    private_class_method :heading_line?

    def self.intro_line?(line)
      line.to_s.strip.match?(/:\s*\z/) && !line.match?(SourceFidelityGuard::LIST_ITEM)
    end
    private_class_method :intro_line?

    def self.strip_list_marker(line)
      line.sub(/\A\s*(?:[-*•]|\d{1,2}[.)])\s+/, "")
    end
    private_class_method :strip_list_marker

    def self.split_applicability_sentences(text)
      pieces = []
      start_at = 0
      index = 0
      while index < text.length
        unless sentence_boundary_at?(text, index)
          index += 1
          next
        end
        chunk = text[start_at..index].strip
        pieces << chunk if chunk.present?
        index += 1
        index += 1 while index < text.length && text[index] == " "
        start_at = index
      end
      tail = text[start_at..].to_s.strip
      pieces << tail if tail.present?
      pieces
    end
    private_class_method :split_applicability_sentences

    def self.sentence_boundary_at?(text, index)
      char = text[index]
      return true if char == "\n" || char == "!" || char == "?"
      return false unless char == "."

      rest = text[(index + 1)..].to_s
      rest.match?(/\A\s*\z/) || rest.match?(/\A\s+[[:upper:]¿¡]/)
    end
    private_class_method :sentence_boundary_at?

    # Directive plus electrical quantity plus instrument or probe placement.
    # A reported past check keeps its accent and does not match the imperative.
    def self.directed_measurement?(normalized, original = nil)
      source = original.to_s
      source = normalized if source.blank?
      return false if source.blank? || normalized.blank?
      return false unless source.match?(MEASUREMENT_DIRECTIVE)
      return false unless normalized.match?(ELECTRICAL_QUANTITY)
      return false unless normalized.match?(PROBE_OR_INSTRUMENT)

      directive = normalized.match(MEASUREMENT_DIRECTIVE)
      return false if directive && negated_before?(normalized, directive.begin(0))

      true
    end
    private_class_method :directed_measurement?

    def self.applicability_normalize(text)
      normalize_label(text.to_s.gsub(/n't\b/i, " not "))
    end
    private_class_method :applicability_normalize

    def self.identity_phrase_patterns(chunks)
      identity_phrases(chunks).map { |phrase| /\b#{Regexp.escape(phrase)}\b/ }
    end
    private_class_method :identity_phrase_patterns

    def self.identity_phrases(chunks)
      phrases = []
      Array(chunks).each do |chunk|
        metadata = metadata_of(chunk)
        phrases.concat(brands_in_identity(chunk))
        IDENTITY_FIELDS.each do |field|
          phrases.concat(phrases_from_identity_text(normalize_label(metadata[field])))
        end
        Array(metadata["aliases"]).each do |label|
          phrases.concat(phrases_from_identity_text(normalize_label(label)))
          phrases.concat(brands_in_label(label))
        end
      end
      phrases.map { |phrase| phrase.to_s.squish }.uniq.select { |phrase| phrase.length >= 3 }
    end
    private_class_method :identity_phrases

    def self.phrases_from_identity_text(normalized)
      return [] if normalized.blank?

      content = normalized.split.reject { |token| IDENTITY_STOPWORDS.include?(token) || token.length < 2 }
      phrases = []
      content.each_cons(2) { |left, right| phrases << "#{left} #{right}" }
      content.each_with_index do |token, index|
        phrases << "#{content[index - 1]} #{token}" if index.positive? && token.match?(/\d/)
        phrases << token if token.match?(/\d/) && token.match?(/\p{L}/)
      end
      phrases.concat(content.select { |token| specific_identity_token?(token) }) if content.size <= 2
      phrases
    end
    private_class_method :phrases_from_identity_text

    # «controlador» or «drive» names the kind of equipment, not which one it
    # is. An alias such as «Monarch controlador» identifies by «monarch»;
    # taking the noun too withheld any sentence about «el controlador».
    GENERIC_EQUIPMENT_WORD = /\A(?:#{ES_IDENTITY_EQUIPMENT}|#{EN_IDENTITY_EQUIPMENT})(?:es|s)?\z/

    def self.specific_identity_token?(token)
      token.length >= 3 && !token.match?(/\A\d+\z/) && !token.match?(GENERIC_EQUIPMENT_WORD)
    end
    private_class_method :specific_identity_token?

    def self.brands_in_label(label)
      normalized = normalize_label(label)
      return [] if normalized.blank?

      KbDocumentResolver::BRANDS.select { |brand| normalized.match?(/\b#{Regexp.escape(brand)}\b/) }
    end
    private_class_method :brands_in_label

    def self.unconfirmed_reference_clause(chunks, locale)
      names = unconfirmed_reference_labels(chunks)
      return I18n.t("rag.unconfirmed_reference_unnamed", locale: locale) if names.empty?

      I18n.t("rag.unconfirmed_reference_clause", locale: locale, names: names.join("; "))
    end
    private_class_method :unconfirmed_reference_clause

    def self.unconfirmed_reference_labels(chunks)
      Array(chunks).filter_map { |chunk|
        name = document_name(chunk)
        next if name.blank? || name == "DATA_NOT_AVAILABLE"

        # Bedrock returns pages as floats; a page is read as a whole number.
        page = metadata_of(chunk)["page_number"].to_s.delete_suffix(".0").presence
        page.present? ? "#{name}, p. #{page}" : name
      }.uniq.first(3)
    end
    private_class_method :unconfirmed_reference_labels

    def self.document_name(chunk)
      metadata = metadata_of(chunk)
      metadata["canonical_name"].presence ||
        metadata["original_filename"].presence ||
        "DATA_NOT_AVAILABLE"
    end
    private_class_method :document_name

    def self.not_required(chunks)
      build_result(chunks: Array(chunks), labels: blank_labels(chunks), status: nil, reason: :not_required)
    end
    private_class_method :not_required

    def self.build_result(chunks:, labels:, status:, reason: nil, applicability: nil, excluded_labels: [])
      Result.new(
        chunks: chunks,
        labels: labels,
        blocked: false,
        undeclared_private: 0,
        unconfirmed_general: 0,
        status: status,
        reason: reason,
        applicability: applicability || Array.new(Array(chunks).size),
        excluded_labels: Array(excluded_labels)
      )
    end
    private_class_method :build_result

    def self.blank_labels(chunks)
      Array.new(Array(chunks).size)
    end
    private_class_method :blank_labels

    # A brand match cannot authorize another controller or product family
    # when a specific published section identifies the technician's equipment.
    def self.competing_model_sections(chunks, identity, resolution, uris)
      models = slot_facts(identity&.facts, "model").pluck("value") & resolution.values
      controllers = slot_facts(identity&.facts, "controller").pluck("value") & resolution.values
      specific = models + controllers
      return Set.new if specific.empty?

      headings = chunks.each_with_index.filter_map do |chunk, index|
        next if focus_membership(chunk, uris) == :out

        section = metadata_of(chunk)["section_identity"].to_s
        next if section.blank?

        matches = specific.any? { |value| contains_word?(section, value) }
        same_brand = resolution.manufacturer_labels.any? { |brand| contains_word?(section, brand) }
        named_family = section.upcase.match?(REVISION_DESIGNATOR) ||
          (same_brand && section.each_char.any? { |char| ("0".."9").cover?(char) })
        [ document_source(chunk), index, matches, same_brand ] if matches || named_family
      end
      matching = headings.select { |_source, _index, matches| matches }
      supporting_sources = matching.map(&:first).compact.to_set
      headings.filter_map do |source, index, matches, same_brand|
        index if !matches && (supporting_sources.include?(source) || (same_brand && matching.any?))
      end.to_set
    end
    private_class_method :competing_model_sections

    # :out stays reference-only so a pin is not widened.
    # An explicit manufacturer conflict is reference-only before a selected
    # document can be accepted as neutral. A needle match is this job only
    # when that conflict is absent.
    # A pin is retrieval focus. It compensates for missing identity metadata.
    # It does not override identity metadata that is present and does not match.
    # A different KbDocumentResolver brand is that conflict. So is an equipment
    # designator in the identity fields, whether or not its manufacturer is in
    # that brand list. A title with no designator, such as "Elemont montacargas",
    # stays neutral: the pin is covering metadata that does not identify a model.
    # A designator that only repeats the confirmed catalog title is missing
    # detail, not a conflicting model. The pin does not supply that proof.
    def self.chunk_applicability(chunk, needles, membership, identity, resolution, viewer_account, proven)
      return :reference_only if membership == :out
      return :reference_only if resolution.conflict
      return :compatible if needles.any? && identity_matches?(chunk, needles)
      return conflicting_or_neutral(chunk, identity, resolution, viewer_account, proven) if membership == :in
      return nil if needles.empty?
      return :compatible if catalog_proves_job?(chunk, resolution, viewer_account, proven)

      :reference_only
    end
    private_class_method :chunk_applicability

    # The documents of this job that the catalog proves, whether or not a
    # search returned them: each confirmed entry naming a designator the
    # technician reported, without a maker conflict for a whole lift, that the
    # viewer may read. The same proof catalog_proves_job? asks of a chunk.
    # designators adds the model or controller the technician named as the
    # catalog resolved it («Nice 3000» stored as NICE3000), which is not a
    # retrieval needle. Returns at most limit KbDocument rows, in catalog order.
    def self.catalog_documents(identity_or_episode, viewer_account:, limit:, designators: [])
      return [] if viewer_account.nil? || limit.to_i <= 0

      identity = coerce_identity(identity_or_episode)
      return [] if identity == :malformed

      # A job that only names a part's label (a drive, a board) has no
      # identity of its own yet; that label still names its documents.
      resolution = identity.is_a?(EquipmentIdentity) ? resolve_needles(identity) : empty_resolution
      return [] if resolution.conflict

      extra = Array(designators).map { |value| value.to_s.strip }.compact_blank
      resolution = resolution.with(values: (resolution.values + extra).uniq) if extra.any?
      return [] if resolution.values.empty?

      matching = DocumentIdentityCatalog.current.entries.select do |entry|
        DocumentIdentityCatalog.effectively_confirmed?(entry) &&
          job_matches_catalog_designator?(resolution, entry) &&
          !(entry.role.to_s != "component" && catalog_brand_conflict?(entry, resolution))
      end
      found = []
      catalog_priority(matching, extra).each do |entry|
        document = authorized_catalog_document(entry, viewer_account)
        found << document if document && found.exclude?(document)
        break if found.size >= limit
      end
      found
    end

    # The model or controller the technician reported names the documents of
    # that part first, its component documents (a drive's fault listing)
    # ahead of the whole lift's manuals. Others that only share the brand or
    # family follow in catalog order, so the limit never drops the named part.
    def self.catalog_priority(entries, reported)
      wanted = Array(reported).map { |value| DocumentIdentityCatalog.designator_label(value).delete(" ") }.compact_blank
      return entries if wanted.empty?

      entries.each_with_index.sort_by { |entry, index|
        named = catalog_designator_labels(entry).any? { |label| wanted.include?(label.delete(" ")) }
        rank = if named && entry.role.to_s == "component" then 0 elsif named then 1 else 2 end
        [ rank, index ]
      }.map(&:first)
    end
    private_class_method :catalog_priority

    def self.authorized_catalog_document(entry, viewer_account)
      wanted = KbDocument.object_key_for_match(entry.s3_key).to_s.unicode_normalize(:nfc)
      rows = KbDocument.where(document_uid: entry.document_id).select { |row|
        KbDocument.object_key_for_match(row.s3_key).to_s.unicode_normalize(:nfc) == wanted
      }
      return nil unless rows.one?
      return nil unless KnowledgeScopePolicy.authorized?(rows.first, viewer_account: viewer_account)

      rows.first
    end
    private_class_method :authorized_catalog_document

    # Outside a focus, a document whose own fields do not name the job's
    # equipment is still this job's when its confirmed catalog entry names a
    # designator the technician reported: a drive's fault listing titled
    # "codigos de falla v3f" whose entry reads KONE V3F16L. The same proof a
    # pinned title needs, with no conflicting brand in the chunk.
    def self.catalog_proves_job?(chunk, resolution, viewer_account, proven)
      return false if conflicting_brand?(chunk, resolution)

      proven_title_applicability(chunk, resolution, viewer_account, proven) == :compatible
    end
    private_class_method :catalog_proves_job?

    def self.conflicting_or_neutral(chunk, identity, resolution, viewer_account, proven)
      return :neutral unless identity&.known?
      return :reference_only if conflicting_brand?(chunk, resolution)
      return proven_title_applicability(chunk, resolution, viewer_account, proven) if explicit_unmatched_identity?(chunk)

      :neutral
    end
    private_class_method :conflicting_or_neutral

    def self.proven_title_applicability(chunk, resolution, viewer_account, proven)
      entry = proven_catalog_entry(chunk, viewer_account, proven)
      return :reference_only unless entry
      return :reference_only if foreign_revision?(chunk, entry)
      return :reference_only unless job_matches_catalog_designator?(resolution, entry)
      # A component's maker is not the equipment manufacturer: a CEA15+ board
      # by Controles S.A. sits in an Elemont lift.
      return :reference_only if entry.role.to_s != "component" && catalog_brand_conflict?(entry, resolution)

      :compatible
    end
    private_class_method :proven_title_applicability

    def self.proven_catalog_entry(chunk, viewer_account, proven)
      return nil if viewer_account.nil?

      source = document_source(chunk)
      return nil if source.nil?

      proven[source] = load_proven_catalog_entry(source, viewer_account) unless proven.key?(source)
      entry = proven[source]
      return nil unless entry
      return nil if conflicting_document_uid?(chunk, entry)

      entry
    end
    private_class_method :proven_catalog_entry

    def self.load_proven_catalog_entry(source, viewer_account)
      _bucket, key = source
      entries = DocumentIdentityCatalog.current.entries_for_object_key(key).select { |entry|
        DocumentIdentityCatalog.effectively_confirmed?(entry)
      }
      return nil unless entries.one?

      entry = entries.first
      authorized_catalog_row(entry, source, viewer_account) ? entry : nil
    end
    private_class_method :load_proven_catalog_entry

    def self.authorized_catalog_row(entry, source, viewer_account)
      bucket, key = source
      rows = KbDocument.where(
        document_uid: entry.document_id,
        s3_key: [ key, "s3://#{bucket}/#{key}" ]
      ).to_a
      rows.select! { |row| row.canonical_source == source }
      return nil unless rows.one?
      return nil unless KnowledgeScopePolicy.authorized?(rows.first, viewer_account: viewer_account)

      rows.first
    end
    private_class_method :authorized_catalog_row

    def self.document_source(chunk)
      metadata = metadata_of(chunk)
      raw = [
        chunk[:original_source_uri], chunk["original_source_uri"], metadata["original_source_uri"]
      ].map { |value| value.to_s.strip }.find(&:present?)
      if raw.blank?
        raw = [
          chunk[:bedrock_source_uri], chunk["bedrock_source_uri"], metadata["x-amz-bedrock-kb-source-uri"]
        ].map { |value| value.to_s.strip }.find(&:present?)
      end
      KbDocument.canonical_source(raw)
    end
    private_class_method :document_source

    # The sidecar document_id is sha256[0,36], not the catalog UID. A real UUID
    # that names another document is a conflict. The hash is missing the UID.
    def self.conflicting_document_uid?(chunk, entry)
      raw = metadata_of(chunk)["document_id"].to_s.strip
      return false unless raw.match?(UUID_DOCUMENT_ID)

      !raw.casecmp?(entry.document_id.to_s)
    end
    private_class_method :conflicting_document_uid?

    def self.foreign_revision?(chunk, entry)
      catalog = catalog_designator_labels(entry)
      revision_designators(identity_field_text(chunk)).any? do |token|
        label = DocumentIdentityCatalog.designator_label(token)
        next false if catalog.include?(label)
        next false if abbreviated_title?(label, entry)

        true
      end
    end
    private_class_method :foreign_revision?

    def self.abbreviated_title?(label, entry)
      return false if label.blank?

      display = DocumentIdentityCatalog.designator_label(entry.display_name)
      return true if display == label

      revision_designators(entry.display_name).any? { |token|
        DocumentIdentityCatalog.designator_label(token) == label
      }
    end
    private_class_method :abbreviated_title?

    def self.catalog_brand_conflict?(entry, resolution)
      brands = Array(entry.brands).filter_map { |brand| normalize_label(brand).presence }
      return false if brands.empty?

      known = resolution.manufacturer_labels
      return false if known.empty?

      brands.none? { |brand| known.any? { |label| label == brand || contains_word?(label, brand) } }
    end
    private_class_method :catalog_brand_conflict?

    def self.job_matches_catalog_designator?(resolution, entry)
      catalog = catalog_designator_labels(entry)
      return false if catalog.empty?

      return true if Array(resolution.values).flat_map { |value| revision_designators(value) }.any? { |token|
        catalog.include?(DocumentIdentityCatalog.designator_label(token))
      }

      # The job can name the same designator split by spaces, as in «Nice
      # 3000 New» for NICE3000new.
      joined = catalog.map { |label| label.delete(" ") }
      Array(resolution.values).any? { |value|
        DocumentIdentityCatalog.joined_windows(value).intersect?(joined)
      }
    end
    private_class_method :job_matches_catalog_designator?

    def self.catalog_designator_labels(entry)
      Array(entry.designators).map { |value| DocumentIdentityCatalog.designator_label(value) }.uniq
    end
    private_class_method :catalog_designator_labels

    def self.identity_field_text(chunk)
      IDENTITY_FIELDS.filter_map { |field| metadata_of(chunk)[field].presence }.join("\n")
    end
    private_class_method :identity_field_text

    def self.revision_designators(text)
      text.to_s.upcase.scan(REVISION_DESIGNATOR)
    end
    private_class_method :revision_designators

    # A model-shaped token in the identity fields is equipment identity.
    # The token is the whole designator. ABCD12345 is not invisible just because
    # ABCD1234 would have ended at four digits. Absence from
    # KbDocumentResolver::BRANDS does not make it missing. Caller already
    # rejected a needle match, so the designator is not this job.
    def self.explicit_unmatched_identity?(chunk)
      text = IDENTITY_FIELDS.filter_map { |field| metadata_of(chunk)[field].presence }.join("\n")
      return false if text.blank?

      text.upcase.match?(REVISION_DESIGNATOR)
    end
    private_class_method :explicit_unmatched_identity?

    def self.conflicting_brand?(chunk, resolution)
      brands = brands_in_identity(chunk)
      return false if brands.empty?

      known = resolution.manufacturer_labels
      brands.any? { |brand| known.none? { |label| label == brand || contains_word?(label, brand) } }
    end
    private_class_method :conflicting_brand?

    def self.brands_in_identity(chunk)
      metadata = metadata_of(chunk)
      text = IDENTITY_FIELDS.filter_map { |field| metadata[field].presence }.join(" ")
      normalized = FollowupQueryRewriter.normalize_label(text)
      return [] if normalized.blank?

      KbDocumentResolver::BRANDS.select { |brand| normalized.match?(/\b#{Regexp.escape(brand)}\b/) }
    end
    private_class_method :brands_in_identity

    def self.identity_matches?(chunk, needles)
      metadata = metadata_of(chunk)
      IDENTITY_FIELDS.any? do |field|
        needles.any? { |needle| contains_word?(metadata[field], needle) }
      end
    end
    private_class_method :identity_matches?

    def self.contains_word?(haystack, needle)
      normalized = FollowupQueryRewriter.normalize_label(haystack)
      label = FollowupQueryRewriter.normalize_label(needle)
      return false if normalized.blank? || label.blank?

      normalized.match?(/\b#{Regexp.escape(label)}\b/)
    end
    private_class_method :contains_word?

    # A current model is more specific than an inherited manufacturer.
    # Same-correlation facts travel together. Two current trusted
    # manufacturers are not a compatibility union: neither label makes a
    # body applicable. The current model, when there is one, stays a needle.
    #
    # An explicit manufacturer conflict recorded by F3 is different from a
    # stale inherited manufacturer. Neither side is applicable, and a model
    # from that photo does not make either manual a procedure for this job.
    def self.resolve_needles(identity)
      explicit = explicit_manufacturer_conflict(identity)
      return unresolved_manufacturer_conflict(identity, explicit) if explicit

      facts = identity.facts
      models = slot_facts(facts, "model")
      manufacturers = slot_facts(facts, "manufacturer")
      controllers = slot_facts(facts, "controller")
      identifiers = slot_facts(facts, "identifier")
      current_model = models.last
      if current_model
        current_manufacturers = manufacturers.select { |fact| same_correlation?(fact, current_model) }
        current_identifiers = identifiers.select { |fact| same_correlation?(fact, current_model) }
        current_models = models.select { |fact| fact.equal?(current_model) || same_correlation?(fact, current_model) }
      else
        current_manufacturers = manufacturers
        current_identifiers = identifiers
        current_models = []
      end

      distinct = current_manufacturers.map { |fact| normalize_label(fact["value"]) }.uniq
      conflict = distinct.size > 1
      values = current_models.pluck("value")
      values.concat(controllers.pluck("value")) if identity.known? && !conflict
      excluded = conflict ? current_manufacturers.pluck("value") : []
      current_manufacturers.each { |fact| values << fact["value"] } unless conflict
      current_identifiers.each do |fact|
        next if conflict && excluded.any? { |label| normalize_label(label) == normalize_label(fact["value"]) }

        values << fact["value"]
      end
      Resolution.new(
        values: values.map { |value| value.to_s.strip }.compact_blank.uniq,
        conflict: conflict,
        manufacturer_labels: conflict ? [] : current_manufacturers.map { |fact| normalize_label(fact["value"]) }.uniq,
        excluded_labels: excluded.map { |value| value.to_s.strip }.uniq
      )
    end
    private_class_method :resolve_needles

    def self.empty_resolution
      Resolution.new(values: [], conflict: false, manufacturer_labels: [], excluded_labels: [])
    end
    private_class_method :empty_resolution

    def self.explicit_manufacturer_conflict(identity)
      Array(identity.conflicts).find { |row|
        row["fact"] == "manufacturer" && row["user"].present? && row["photo"].present? &&
          normalize_label(row["user"]) != normalize_label(row["photo"])
      }
    end
    private_class_method :explicit_manufacturer_conflict

    def self.unresolved_manufacturer_conflict(identity, conflict)
      turn = conflict["correlation_id"].to_s
      excluded = [ conflict["user"], conflict["photo"] ]
      values = []
      slot_facts(identity.facts, "model").each do |fact|
        next if conflicting_observation?(fact, turn)

        values << fact["value"]
      end
      slot_facts(identity.facts, "identifier").each do |fact|
        next if conflicting_observation?(fact, turn)
        next if excluded.any? { |label| normalize_label(label) == normalize_label(fact["value"]) }

        values << fact["value"]
      end
      Resolution.new(
        values: values.map { |value| value.to_s.strip }.compact_blank.uniq,
        conflict: true,
        manufacturer_labels: [],
        excluded_labels: excluded.map { |value| value.to_s.strip }.uniq
      )
    end
    private_class_method :unresolved_manufacturer_conflict

    def self.conflicting_observation?(fact, turn)
      turn.present? && fact["correlation_id"].to_s == turn
    end
    private_class_method :conflicting_observation?

    def self.slot_facts(facts, slot)
      Array(facts).select do |fact|
        fact["slot"] == slot && needle_source?(fact) && fact["value"].present?
      end
    end
    private_class_method :slot_facts

    def self.needle_source?(fact)
      NEEDLE_SOURCES.include?(fact.to_h["source"].to_s)
    end
    private_class_method :needle_source?

    def self.focus_membership(chunk, uris)
      return nil if uris.empty?

      found = chunk_uris(chunk)
      return nil if found.empty?

      found.any? { |uri| uris.include?(uri) } ? :in : :out
    end
    private_class_method :focus_membership

    def self.chunk_uris(chunk)
      metadata = metadata_of(chunk)
      location = (chunk[:location] || chunk["location"] || {}).to_h
      [
        chunk[:location_uri], chunk["location_uri"],
        chunk[:original_source_uri], chunk["original_source_uri"],
        chunk[:bedrock_source_uri], chunk["bedrock_source_uri"],
        metadata["original_source_uri"],
        metadata["x-amz-bedrock-kb-source-uri"],
        location[:uri] || location["uri"]
      ].map { |value| value.to_s.strip }.compact_blank.uniq
    end
    private_class_method :chunk_uris

    def self.same_correlation?(earlier, current)
      turn = current["correlation_id"].to_s
      turn.present? && turn == earlier["correlation_id"].to_s
    end
    private_class_method :same_correlation?

    def self.normalize_label(value)
      FollowupQueryRewriter.normalize_label(value)
    end
    private_class_method :normalize_label

    def self.coerce_identity(input)
      return nil if input.nil?
      return input if input.is_a?(EquipmentIdentity)
      return EquipmentIdentity.from_episode(input) if input.is_a?(ActiveEpisode) || input.is_a?(Hash)

      :malformed
    end
    private_class_method :coerce_identity

    def self.metadata_of(chunk)
      chunk[:metadata].to_h.stringify_keys
    end
    private_class_method :metadata_of

    # Local evaluation only. RAG_LOCAL_PAGE_FIDELITY=1 and a page-text directory
    # whose document_id.txt matches this chunk replace the body with that page.
    # The indexed chunk and the shared knowledge base stay as they are.
    def self.apply_local_page_fidelity(chunk, content)
      return content unless ENV["RAG_LOCAL_PAGE_FIDELITY"] == "1"

      path = local_page_file(chunk)
      return content if path.nil?

      PageChunkFidelity.correct(content, path.read)
    end
    private_class_method :apply_local_page_fidelity

    def self.local_page_file(chunk)
      root = ENV["RAG_LOCAL_PAGE_TEXT"].to_s
      return nil if root.blank?

      meta = metadata_of(chunk)
      document_id = meta["document_id"].to_s
      page = meta["page_number"].to_i
      return nil if document_id.blank? || page <= 0

      base = Pathname(root)
      marker = base.join("document_id.txt")
      return nil unless marker.file?

      expected = marker.read.strip
      shared = expected[0, 16]
      return nil if shared.blank?
      return nil unless document_id.start_with?(shared) || expected.start_with?(document_id[0, 16].to_s)

      path = base.join("p#{page}.txt")
      path.file? ? path : nil
    end
    private_class_method :local_page_file
  end
end
