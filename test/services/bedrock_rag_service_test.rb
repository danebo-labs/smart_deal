# frozen_string_literal: true

require 'test_helper'
require 'ostruct'

class BedrockRagServiceTest < ActiveSupport::TestCase
  # Disable parallelization for this test class because it manipulates
  # global constants (Aws) which can cause race conditions when running in parallel
  parallelize(workers: 1)

  TEST_KB_ID = 'test-kb-id'
  TEST_AWS_REGION = 'us-east-1'
  TEST_SESSION_ID = 'test-session-123'

  setup do
    # Set up test knowledge base ID to avoid initialization errors
    ENV['BEDROCK_KNOWLEDGE_BASE_ID'] = TEST_KB_ID
    ENV['AWS_REGION'] = TEST_AWS_REGION
    # Clean up BedrockQuery records between tests
    BedrockQuery.delete_all
    @account = accounts(:legacy)
    KbDocument.create!(
      account: @account,
      s3_key: "s3://bucket/documents/AWS-Certified-Solutions-Architect-v4.pdf",
      display_name: "AWS",
      aliases: []
    )
  end

  teardown do
    ENV.delete('BEDROCK_KNOWLEDGE_BASE_ID')
    ENV.delete('AWS_REGION')
  end

  test "a field location reference keeps exact BL6 documents and excludes Planos BLT" do
    service = BedrockRagService.new(account: @account, knowledge_base_id: TEST_KB_ID)
    episode = Rag::ActiveEpisode.open(correlation_id: "query:case81", now: Time.current)
    episode.append_identifier!("BL6", correlation_id: "query:case81")
    names = [ "Codigos de Error BL6", "BL6-PLANO ELECTRICO", "Planos BLT" ]
    chunks = Rag::DocumentIdentityCatalog.current.entries.select { |entry| names.include?(entry.display_name) }.map do |entry|
      { metadata: { "original_source_uri" => entry.s3_key, "canonical_name" => entry.display_name } }
    end

    scope = service.send(:reference_location_scope, "¿Dónde se identifica el contacto de la puerta de piso?", episode)
    kept, _mismatched, confirmed = service.send(:direct_reference_chunks, chunks, scope, nil)

    assert_equal names.first(2).sort, kept.map { |chunk| chunk.dig(:metadata, "canonical_name") }.sort
    assert_not confirmed
    assert_nil episode.fact("controller")
    assert_nil service.send(:reference_location_scope, "El código Er2 sigue presente.", episode)
  end

  # Fake AWS BedrockAgentRuntime Client
  class FakeBedrockAgentRuntimeClient
    attr_accessor :retrieve_and_generate_response, :retrieve_response,
                  :should_raise_error, :error_message, :generation_prompts,
                  :generation_script, :last_invoke_temperature
    attr_reader :last_retrieve_params, :retrieve_calls

    def last_retrieve_and_generate_params
      return @last_retrieve_and_generate_params if @last_retrieve_and_generate_params
      return nil if @last_retrieve_params.nil? && Array(@generation_prompts).empty?

      {
        input: { text: @last_retrieve_params&.dig(:retrieval_query, :text) },
        retrieve_and_generate_configuration: {
          knowledge_base_configuration: {
            retrieval_configuration: {
              vector_search_configuration: @last_retrieve_params&.dig(
                :retrieval_configuration, :vector_search_configuration
              )
            },
            generation_configuration: {
              prompt_template: { text_prompt_template: @generation_prompts.last },
              inference_config: { text_inference_config: { temperature: nil, max_tokens: nil } }
            }
          }
        }
      }
    end

    def initialize(*)
      @retrieve_and_generate_response = nil
      @should_raise_error = false
      @error_message = nil
      @last_retrieve_and_generate_params = nil
      @last_retrieve_params = nil
      @retrieve_calls = 0
      @generation_prompts = []
    end

    def retrieve_and_generate(params)
      @last_retrieve_and_generate_params = params
      if @should_raise_error
        # Raise a real instance of Aws::BedrockAgentRuntime::Errors::ServiceError
        # This will be properly caught by the service's rescue clause
        error_message = @error_message || 'AWS Error'
        raise Aws::BedrockAgentRuntime::Errors::ServiceError.new(nil, error_message)
      end

      @retrieve_and_generate_response || default_retrieve_and_generate_response
    end

    def note_generation!(prompt)
      @generation_prompts << prompt
    end

    def generation_text
      scripted = Array(@generation_script).shift
      return scripted if scripted

      response = @retrieve_and_generate_response || default_retrieve_and_generate_response
      response.output.text
    end

    def retrieve(params)
      @retrieve_calls += 1
      @last_retrieve_params = params
      if @should_raise_error
        raise Aws::BedrockAgentRuntime::Errors::ServiceError.new(nil, @error_message || "AWS Error")
      end
      return @retrieve_response if @retrieve_response

      response = @retrieve_and_generate_response || default_retrieve_and_generate_response
      refs = Array(response.citations).flat_map { |citation| Array(citation.retrieved_references) }
      ::OpenStruct.new(
        retrieval_results: refs.map do |ref|
          ::OpenStruct.new(
            content: ref.content,
            score: 0.4,
            metadata: ref.metadata,
            location: ref.location
          )
        end
      )
    end

    private

    def default_retrieve_and_generate_response
      ::OpenStruct.new(
        output: ::OpenStruct.new(
          text: 'This is a test answer about AWS S3.'
        ),
        citations: [
          ::OpenStruct.new(
            retrieved_references: [
              ::OpenStruct.new(
                content: ::OpenStruct.new(
                  text: 'Amazon S3 is a storage service that provides object storage...'
                ),
                location: ::OpenStruct.new(
                  s3_location: ::OpenStruct.new(
                    uri: 's3://bucket/documents/AWS-Certified-Solutions-Architect-v4.pdf'
                  )
                ),
                metadata: { "account_id" => Account.find_by!(slug: "danebo-legacy").id.to_s }
              )
            ]
          )
        ],
        session_id: TEST_SESSION_ID
      )
    end
  end

  # Helper method to stub AWS BedrockAgentRuntime client
  def with_mock_bedrock_client(mock_retrieve_and_generate_response: nil, should_raise: false, error_message: nil)
    fake_agent_client = FakeBedrockAgentRuntimeClient.new
    fake_agent_client.retrieve_and_generate_response = mock_retrieve_and_generate_response if mock_retrieve_and_generate_response

    if should_raise
      fake_agent_client.should_raise_error = true
      fake_agent_client.error_message = error_message
    end

    original_agent_new = Aws::BedrockAgentRuntime::Client.method(:new)
    original_runtime_new = Aws::BedrockRuntime::Client.method(:new)
    Aws::BedrockAgentRuntime::Client.define_singleton_method(:new) { |*_args| fake_agent_client }
    Aws::BedrockRuntime::Client.define_singleton_method(:new) do |*_args|
      runtime = Object.new
      runtime.define_singleton_method(:invoke_model) do |params|
        body = JSON.parse(params[:body])
        prompt = body.dig("messages", 0, "content")
        fake_agent_client.last_invoke_temperature = body["temperature"]
        fake_agent_client.note_generation!(prompt)
        payload = {
          "content" => [ { "text" => fake_agent_client.generation_text } ],
          "usage" => { "input_tokens" => 11, "output_tokens" => 4 },
          "stop_reason" => "end_turn"
        }
        OpenStruct.new(body: StringIO.new(JSON.generate(payload)))
      end
      runtime
    end

    yield fake_agent_client
  ensure
    if original_agent_new
      Aws::BedrockAgentRuntime::Client.define_singleton_method(:new) { |*args| original_agent_new.call(*args) }
    end
    if original_runtime_new
      Aws::BedrockRuntime::Client.define_singleton_method(:new) { |*args| original_runtime_new.call(*args) }
    end
  end

  def authorized_chunk(body = "Retrieved manual excerpt.", uri: "s3://bucket/manual.pdf")
    ::OpenStruct.new(
      content: ::OpenStruct.new(text: body),
      score: 0.4,
      metadata: {
        "account_id" => @account.id.to_s,
        "canonical_name" => "Manual",
        "original_source_uri" => uri
      },
      location: ::OpenStruct.new(s3_location: ::OpenStruct.new(uri: uri))
    )
  end

  def authorized_retrieve(body = "Retrieved manual excerpt.", uri: "s3://bucket/manual.pdf")
    ::OpenStruct.new(retrieval_results: [ authorized_chunk(body, uri: uri) ])
  end

  def known_manual_identity
    Rag::EquipmentIdentity.new(
      manufacturer: "Manual",
      needles: [ "Manual" ],
      facts: [ { "slot" => "manufacturer", "value" => "Manual", "source" => "user", "correlation_id" => "bedrock-known" } ]
    )
  end

  def with_known_generation_scope
    previous = ENV.fetch("DOCUMENT_IDENTITY_SCOPE_ENABLED", nil)
    ENV["DOCUMENT_IDENTITY_SCOPE_ENABLED"] = "true"
    yield
  ensure
    if previous.nil?
      ENV.delete("DOCUMENT_IDENTITY_SCOPE_ENABLED")
    else
      ENV["DOCUMENT_IDENTITY_SCOPE_ENABLED"] = previous
    end
  end

  def cited_answer(answer_text, body: nil)
    response = fake_response(answer_text)
    response.citations = [
      ::OpenStruct.new(retrieved_references: [ authorized_chunk(body || answer_text) ])
    ]
    response
  end

  # Builds a fake retrieve_and_generate response with the given answer text.
  def fake_response(answer_text)
    ::OpenStruct.new(
      output: ::OpenStruct.new(text: answer_text),
      citations: [],
      session_id: TEST_SESSION_ID
    )
  end

  # Helper method to temporarily modify environment variables
  def with_env_vars(vars)
    original = {}
    vars.each do |key, value|
      original[key] = ENV.fetch(key, nil)
      if value.nil?
        ENV.delete(key)
      else
        ENV[key] = value
      end
    end
    yield
  ensure
    original.each do |key, value|
      if value.nil?
        ENV.delete(key)
      else
        ENV[key] = value
      end
    end
  end

  test 'query raises MissingKnowledgeBaseError when knowledge base ID is not configured' do
    # Stub credentials so knowledge_base_id is nil (service reads credentials first, then ENV)
    original_credentials = Rails.application.credentials
    stub_credentials = Object.new
    stub_credentials.define_singleton_method(:dig) do |*keys|
      return nil if keys == [:bedrock, :knowledge_base_id]
      original_credentials.dig(*keys)
    end
    original_credentials_method = Rails.application.method(:credentials)
    Rails.application.define_singleton_method(:credentials) { stub_credentials }
    begin
      with_env_vars('BEDROCK_KNOWLEDGE_BASE_ID' => nil) do
        with_mock_bedrock_client do
          service = BedrockRagService.new(account: @account)

          assert_raises(BedrockRagService::MissingKnowledgeBaseError) do
            service.query('Test question')
          end
        end
      end
    ensure
      Rails.application.define_singleton_method(:credentials, original_credentials_method)
    end
  end

  test 'query returns answer, citations, and session_id when successful' do
    with_mock_bedrock_client do
      service = BedrockRagService.new(account: @account)
      result = service.query('What is S3?')

      assert result.is_a?(Hash)
      assert result.key?(:answer)
      assert result.key?(:citations)
      assert result.key?(:session_id)
      assert result[:answer].is_a?(String)
      assert result[:citations].is_a?(Array)
      assert_nil result[:session_id]
    end
  end

  test 'query raises BedrockServiceError when AWS Bedrock raises ServiceError' do
    with_mock_bedrock_client(should_raise: true, error_message: 'AccessDeniedException: User is not authorized') do
      service = BedrockRagService.new(account: @account)

      assert_raises(BedrockRagService::BedrockServiceError) do
        service.query('Test question')
      end
    end
  end

  test 'query returns successful response even if metrics tracking fails' do
    with_mock_bedrock_client do
      service = BedrockRagService.new(account: @account)

      original_create = BedrockQuery.method(:create!)
      BedrockQuery.singleton_class.define_method(:create!) do |*_args|
        raise StandardError, 'Database error'
      end

      begin
        result = service.query('What is S3?')

        assert result.is_a?(Hash)
        assert result.key?(:answer)
        assert result.key?(:citations)
        assert result.key?(:session_id)
      ensure
        BedrockQuery.singleton_class.define_method(:create!, original_create)
      end
    end
  end

  test 'query replaces Bedrock no-results guardrail message with user-friendly I18n message' do
    bedrock_sorry = "Sorry, I am unable to assist you with this request."
    with_mock_bedrock_client(mock_retrieve_and_generate_response: fake_response(bedrock_sorry)) do
      service = BedrockRagService.new(account: @account)
      result = service.query('que es EC2')

      # Spanish question -> Spanish response (detected from question text)
      assert_includes result[:answer], "No pude redactar la respuesta"
      assert_equal [], result[:citations]
    end
  end

  test 'query returns English no-results message when question is in English' do
    bedrock_sorry = "Sorry, I am unable to assist you with this request."
    with_mock_bedrock_client(mock_retrieve_and_generate_response: fake_response(bedrock_sorry)) do
      service = BedrockRagService.new(account: @account)
      result = service.query('What is S3?')

      assert_includes result[:answer], "I could not compose an answer"
      assert_equal [], result[:citations]
    end
  end

  test 'query uses response_locale for no-results message when question text looks Spanish' do
    bedrock_sorry = "Sorry, I am unable to assist you with this request."
    with_mock_bedrock_client(mock_retrieve_and_generate_response: fake_response(bedrock_sorry)) do
      service = BedrockRagService.new(account: @account)
      result = service.query('modernización', response_locale: :en)

      assert_includes result[:answer], "I could not compose an answer"
      assert_equal [], result[:citations]
    end
  end

  test 'query injects English prompt when response_locale is :en despite Spanish-looking question' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve
      service = BedrockRagService.new(account: @account)
      with_known_generation_scope do
        service.query('modernización', response_locale: :en, equipment_identity: known_manual_identity)
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, 'You MUST write your ENTIRE response in English'
    end
  end

  # Regression: long accent-less Spanish queries were detected as :es but Haiku
  # still answered in English because only a middle bullet was injected.
  # Directive now appears at TOP (before # ROLE) and TAIL (after session_context).
  # Middle injection removed (cost_opt 2026-05-22: saves ~30-40 tokens/query).
  test 'query reinforces Spanish language directive at top and tail of prompt' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve
      service = BedrockRagService.new(account: @account)
      session_context = "## Recent Conversation\nUser: prior question\nAssistant: prior English answer"
      with_known_generation_scope do
        service.query(
          'si deseo hacer una integracion entre ellos guiame paso a paso',
          session_context: session_context,
          equipment_identity: known_manual_identity
        )
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, '# RESPONSE LANGUAGE (ABSOLUTE PRIORITY)'
      assert_includes template, 'You MUST write your ENTIRE response in Spanish'
      assert_includes template, '# FINAL LANGUAGE REMINDER'
      idx_header = template.index('# RESPONSE LANGUAGE (ABSOLUTE PRIORITY)')
      idx_role   = template.index('# ROLE')
      idx_ctx    = template.index('## Recent Conversation')
      idx_footer = template.index('# FINAL LANGUAGE REMINDER')
      assert idx_header < idx_role, 'language header must precede # ROLE'
      assert idx_ctx < idx_footer,  'final reminder must come after session_context'
    end
  end

  test 'query does not alter a real answer that happens to start with sorry' do
    real_answer = "Sorry for the delay in this documentation — the procedure is as follows."
    cited_response = FakeBedrockAgentRuntimeClient.new.send(
      :default_retrieve_and_generate_response
    )
    cited_response.output.text = real_answer

    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_response) do
      service = BedrockRagService.new(account: @account)
      result = service.query('What is the procedure?')

      assert_equal real_answer, result[:answer]
    end
  end

  test 'uses BEDROCK_RAG_* env vars when set' do
    with_env_vars(
      'BEDROCK_RAG_NUMBER_OF_RESULTS' => '12',
      'BEDROCK_RAG_GENERATION_TEMPERATURE' => '0.1'
    ) do
      with_mock_bedrock_client do |client|
        service = BedrockRagService.new(account: @account)
        service.query('Test question')

        params = client.last_retrieve_and_generate_params
        kb_config = params.dig(:retrieve_and_generate_configuration, :knowledge_base_configuration)
        retrieval = kb_config[:retrieval_configuration][:vector_search_configuration]
        gen_inference = kb_config.dig(:generation_configuration, :inference_config, :text_inference_config)

        # number_of_results is now controlled by RagRetrievalProfile (no-pin → 8),
        # not by BEDROCK_RAG_NUMBER_OF_RESULTS. Temperature still comes from ENV.
        assert_equal 8, retrieval[:number_of_results]
        assert_equal 0.1, client.last_invoke_temperature
      end
    end
  end

  test 'uses documentary fidelity defaults when RAG env vars are absent' do
    with_env_vars(
      'BEDROCK_RAG_GENERATION_TEMPERATURE' => nil,
      'BEDROCK_RAG_GENERATION_MAX_TOKENS' => nil
    ) do
      service = BedrockRagService.new(account: @account)
      config = service.build_complete_optimized_config
      inference = config.dig(
        :generation_configuration,
        :inference_config,
        :text_inference_config
      )

      assert_equal 0.1, inference[:temperature]
      assert_equal 3000, inference[:max_tokens]
    end
  end

  # A stop sequence closing an internal XML block once broke Bedrock's own output
  # parser and turned 7/12 answers into the canned "Sorry" refusal.
  test 'generation configuration declares no stop_sequences' do
    config = BedrockRagService.new(account: @account).build_complete_optimized_config

    generation = config[:generation_configuration]
    assert_not generation.key?(:stop_sequences)
    assert_not generation.fetch(:inference_config).fetch(:text_inference_config).key?(:stop_sequences)
  end

  # Verified against the production KB (2026-07-26): when the rendered template
  # emitted the DELIVERY CHANNEL / language-reminder blocks AFTER
  # $output_format_instructions$, retrieve_and_generate discarded the answer and
  # returned its canned "Sorry" refusal even with valid retrieval.
  test 'rendered generation prompt keeps output_format_instructions as the last block' do
    service = BedrockRagService.new(account: @account)
    template = service.send(
      :load_generation_prompt_with_locale,
      'Compara las dos fotocélulas: qué tensión documenta cada una?',
      response_locale: :es,
      session_context: "## Recent Conversation\nUser: prior question",
      output_channel: :web
    )

    assert_equal 1, template.scan('$output_format_instructions$').size
    assert template.rstrip.end_with?('$output_format_instructions$'),
           'dynamic directives must be appended before the output contract'
    assert_includes template, '# DELIVERY CHANNEL'
    assert_includes template, 'MUST be written entirely in Spanish'
  end

  test 'unknown non-reference generation is body-free companion guidance' do
    sentinel = "SENTINEL_XQ7_BORNE"
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer("ok", body: sentinel)) do |client|
      service = BedrockRagService.new(account: @account)
      service.query(
        'Compara las dos fotocélulas: qué tensión documenta cada una?',
        response_locale: :es,
        session_context: "## Recent Conversation\nUser: prior question\nAssistant: #{sentinel} en la respuesta anterior",
        output_channel: :web,
        equipment_identity: nil,
        raw_question: "Compara las dos fotocélulas: qué tensión documenta cada una?"
      )

      prompt = client.generation_prompts.last
      assert_includes prompt, "# FIELD COMPANION"
      assert_includes prompt, "The equipment identity is not confirmed."
      assert_not_includes prompt, sentinel
      assert_not_includes prompt, "identity_unknown_reference"
      assert_not_includes prompt, "UNCONFIRMED REFERENCE"
      assert_not_includes prompt, "APPLICABILITY_BLOCK"
    end
  end

  test 'reranks exhaustive candidates from 15 down to 12 when enabled' do
    with_env_vars('BEDROCK_RERANKER_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)
      config = service.build_complete_optimized_config(
        question: "Enumera todas las pruebas de funcionamiento",
        entity_sources: [ "document" ]
      )
      vector = config.dig(:retrieval_configuration, :vector_search_configuration)

      assert_equal 15, vector[:number_of_results]
      assert_equal 12,
                   vector.dig(
                     :reranking_configuration,
                     :bedrock_reranking_configuration,
                     :number_of_reranked_results
                   )
    end
  end

  test 'does not pay for reranking on focused queries' do
    with_env_vars('BEDROCK_RERANKER_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)
      config = service.build_complete_optimized_config(
        question: "Como pruebo el freno?",
        entity_sources: [ "document" ]
      )
      vector = config.dig(:retrieval_configuration, :vector_search_configuration)

      assert_equal 3, vector[:number_of_results]
      assert_nil vector[:reranking_configuration]
    end
  end

  test 'works with tenant nil (single-tenant)' do
    with_mock_bedrock_client do
      service = BedrockRagService.new(account: @account)
      result = service.query('What is S3?')

      assert result.key?(:answer)
      assert result.key?(:citations)
    end
  end

  test 'query appends session_context to generation prompt when provided' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve
      service = BedrockRagService.new(account: @account)
      ctx = "## Session Focus\nThe following documents/images have been referenced\n- [document] manual.pdf"
      with_known_generation_scope do
        service.query('What is S3?', session_context: ctx, equipment_identity: known_manual_identity)
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, "## Session Focus\nThe following documents"
      assert_includes template, '[document] manual.pdf'
    end
  end

  test 'query appends DELIVERY CHANNEL block when output_channel is :whatsapp' do
    skip "WA channel disabled for MVP — whatsapp_delivery_channel_directive removed"
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('What is S3?', output_channel: :whatsapp)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, '# DELIVERY CHANNEL'
      assert_includes template, 'sent via WhatsApp'
      assert_includes template, '① ② ③'
    end
  end

  test 'DELIVERY CHANNEL block prohibits double-asterisk bold' do
    skip "WA channel disabled for MVP — whatsapp_delivery_channel_directive removed"
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('test', output_channel: :whatsapp)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, 'NEVER use **double asterisk**'
    end
  end

  test 'DELIVERY CHANNEL block declares safety warnings as NON-NEGOTIABLE' do
    skip "WA channel disabled for MVP — whatsapp_delivery_channel_directive removed"
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('test', output_channel: :whatsapp)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, 'NON-NEGOTIABLE'
      assert_includes template, 'REQUIRES_FIELD_VERIFICATION'
      assert_includes template, 'VOLTAJE NO VERIFICADO'
    end
  end

  test 'DELIVERY CHANNEL block enumerates intent tokens for faceted output' do
    skip "WA channel disabled for MVP — whatsapp_delivery_channel_directive removed"
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('test', output_channel: :whatsapp)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, 'OUTPUT STRUCTURE'
      assert_includes template, 'IDENTIFICATION'
      assert_includes template, 'TROUBLESHOOTING'
      assert_includes template, 'EMERGENCY'
      assert_includes template, 'EMERGENCY OVERRIDE'
    end
  end

  test 'DELIVERY CHANNEL block defines structured labels and dynamic menu kinds' do
    skip "WA channel disabled for MVP — whatsapp_delivery_channel_directive removed"
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('test', output_channel: :whatsapp)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      %w[[INTENT] [DOCS] [RESUMEN] [RIESGOS] [SECCIONES] [MENU]].each do |label|
        assert_includes template, label, "expected prompt to document label #{label}"
      end
      %w[__riesgos__ __sec_1__ __new_query__].each do |kind|
        assert_includes template, kind, "expected prompt to list menu kind #{kind}"
      end

      # Legacy facet labels must be gone (they leaked multi-doc queries into a
      # single-document frame before the refactor).
      assert_not_includes template, '[PARÁMETROS]'
      assert_not_includes template, '[DETALLE]'

      # Pinned risk-section safety contract must be explicit.
      assert_includes template, 'PINNED'
      assert_includes template, 'sin riesgos específicos documentados'
    end
  end

  test 'web channel appends its own DELIVERY CHANNEL block with web-specific rules' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve
      service = BedrockRagService.new(account: @account)
      with_known_generation_scope do
        service.query('What is S3?', output_channel: :web, equipment_identity: known_manual_identity)
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, '# DELIVERY CHANNEL'
      assert_includes template, 'technician using web chat'
      assert_includes template, 'under 300 words'
      assert_not_includes template, 'sent via WhatsApp'
    end
  end

  test 'query does not append session_context when nil' do
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      service.query('What is S3?', session_context: nil)

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      # RULE 9 in the base prompt contains the quoted text "## Session Focus" but not
      # the injected block header followed by its descriptive line. That combination
      # only appears when SessionContextBuilder.build injects real session content.
      assert_not_includes template, "## Session Focus\nThe following documents"
    end
  end

  # ============================================
  # 3.1 — Entity-Aware Retrieval Filter
  # ============================================

  test 'build_complete_optimized_config adds or_all filter spanning legacy and batch metadata keys for 2+ entity_s3_uris' do
    service = BedrockRagService.new(account: @account)
    uris = [ 's3://bucket/doc1.pdf', 's3://bucket/doc2.pdf' ]
    uris.each { |uri| own_pin_uri!(uri) }
    config = service.build_complete_optimized_config(entity_s3_uris: uris)

    filter = config.dig(:retrieval_configuration, :vector_search_configuration, :filter)
    assert_not_nil filter

    # The pin is those URIs alone, on both metadata keys.
    clauses = uri_key_clauses(filter)
    assert_equal 2, clauses.size
    assert_equal BedrockRagService::URI_METADATA_KEYS.sort, clauses.pluck(:key).sort
    clauses.each do |clause|
      assert_equal uris.sort, clause[:value].sort
    end
    assert_not filter_contains?(filter, "account_id", @account.id.to_s)
    assert_not filter_contains?(filter, "manual_corpus", "general")
    assert_bedrock_filter filter
  end

  test 'build_complete_optimized_config uses or_all even for a single entity_s3_uri so batch chunks are matched' do
    service = BedrockRagService.new(account: @account)
    own_pin_uri!('s3://bucket/only.pdf')
    config = service.build_complete_optimized_config(entity_s3_uris: [ 's3://bucket/only.pdf' ])

    filter = config.dig(:retrieval_configuration, :vector_search_configuration, :filter)
    assert_not_nil filter

    clauses = uri_key_clauses(filter)
    assert_equal 2, clauses.size
    assert clauses.all? { |clause| clause[:value] == 's3://bucket/only.pdf' }
    assert_equal %w[x-amz-bedrock-kb-source-uri original_source_uri].sort,
                 clauses.pluck(:key).sort
    assert_not filter_contains?(filter, "account_id", accounts(:pilot).id.to_s)
    assert_not filter_contains?(filter, "manual_corpus", "general")
  end

  test 'build_complete_optimized_config uses only account filter when entity_s3_uris empty' do
    service = BedrockRagService.new(account: @account)
    config = service.build_complete_optimized_config(entity_s3_uris: [])

    filter = config.dig(:retrieval_configuration, :vector_search_configuration, :filter)
    # Account filter is always present; no entity/or_all filter when no URIs
    assert_not_nil filter
    assert_account_filter filter
    assert filter_contains?(filter, "account_id", accounts(:legacy).id.to_s)
    assert filter_contains?(filter, "account_id", accounts(:pilot).id.to_s)
    assert filter_contains?(filter, "manual_corpus", "general")
    assert_not filter_contains?(filter, "account_id", accounts(:climb).id.to_s)
    assert_nil filter[:and_all], "no and_all wrapping needed without entity filter"
  end

  test 'query sends filter params to Bedrock when entity_s3_uris provided and query is short' do
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/junction_box.pdf')
      service.query('dame los torques', entity_s3_uris: [ 's3://bucket/junction_box.pdf' ])

      filter = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :retrieval_configuration,
        :vector_search_configuration,
        :filter
      )
      assert_not_nil filter, "Expected filter to be present for short query"
    end
  end

  test 'query omits entity filter when query is long and names a different document' do
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/junction_box.pdf')
      service.query('Show me information about the MotorController installation manual please',
                    entity_s3_uris: [ 's3://bucket/junction_box.pdf' ])

      filter = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :retrieval_configuration,
        :vector_search_configuration,
        :filter
      )
      # Account filter always present; entity filter in and_all[1] must be absent
      assert_not_nil filter, "account filter must always be present"
      assert_account_filter filter
      assert_nil filter[:and_all], "no entity filter: query names a different document"
    end
  end

  test 'query omits entity filter when short query explicitly names a document not in session URIs' do
    # Regression: "Que es el Esquema SOPREL?" (short, 25 chars) was incorrectly filtered
    # to the session document (Orona CPU board), returning wrong results.
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/Orona CPU board.pdf')
      service.query('Que es el Esquema SOPREL?',
                    entity_s3_uris: [ 's3://bucket/Orona CPU board.pdf' ])

      filter = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :retrieval_configuration,
        :vector_search_configuration,
        :filter
      )
      # Account filter always present; entity filter must be absent
      assert_not_nil filter
      assert_account_filter filter
      assert_nil filter[:and_all], "Expected no entity filter: SOPREL is not in the session URIs"
    end
  end

  test 'query applies entity filter when force_entity_filter is true even if query names a different document' do
    # Regression: WhatsApp post-reset doc picker seeds queries like
    # "Describe Orona ARCA BASICO ..." that contain many capitalized words.
    # Without force_entity_filter, query_names_different_document? would
    # bypass the filter and Bedrock would search the whole KB.
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/orona_arca_basico.pdf')
      service.query(
        'Describe Orona ARCA BASICO Safety Circuit Electrical Schematic',
        entity_s3_uris:      [ 's3://bucket/orona_arca_basico.pdf' ],
        force_entity_filter: true
      )

      filter = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :retrieval_configuration,
        :vector_search_configuration,
        :filter
      )
      assert_not_nil filter, "force_entity_filter must scope retrieval to the picked doc"
      clauses = uri_key_clauses(filter)
      assert_equal [ 's3://bucket/orona_arca_basico.pdf' ], clauses.pluck(:value).uniq
      assert_equal %w[original_source_uri x-amz-bedrock-kb-source-uri], clauses.pluck(:key).sort
    end
  end

  test 'auto_scope_filter does not pin a document' do
    with_mock_bedrock_client do |client|
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/mpk_708a.pdf')
      service.query(
        'Show me information about the MotorController installation manual please',
        entity_s3_uris:    [ 's3://bucket/mpk_708a.pdf' ],
        auto_scope_filter: true
      )

      filter = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :retrieval_configuration,
        :vector_search_configuration,
        :filter
      )
      assert_not_includes filter.to_s, 'mpk_708a.pdf'
      assert filter_contains?(filter, 'account_id', accounts(:legacy).id.to_s)
      assert filter_contains?(filter, 'account_id', accounts(:pilot).id.to_s)
    end
  end

  test 'auto-scoped query retries without filter when filtered result returns no results' do
    call_count = 0
    no_results_text = "I'm sorry, I couldn't find relevant information."
    real_answer     = "Revisa primero la alimentación."

    open_hit = authorized_retrieve("Alimentación documentada.")
    with_mock_bedrock_client do |client|
      client.generation_script = [ real_answer ]
      client.define_singleton_method(:retrieve) do |params|
        call_count += 1
        filter = params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
        if filter.to_s.include?("s3://bucket/mpk_708a.pdf")
          ::OpenStruct.new(retrieval_results: [])
        else
          open_hit
        end
      end

      own_pin_uri!('s3://bucket/mpk_708a.pdf')
      service = BedrockRagService.new(account: @account)
      result = service.query(
        'Que significa el codigo de error de la tarjeta MPK 708A?',
        entity_s3_uris:    [ 's3://bucket/mpk_708a.pdf' ],
        auto_scope_filter: true
      )

      assert_equal 2, call_count, "auto_scope_filter must still retry without filter on no-results, unlike force_entity_filter"
      assert_equal real_answer, result[:answer]
    end
  end

  test 'query appends photo label safety override for photo-only pins' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve(uri: "s3://bucket/photo.jpg")
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/photo.jpg')
      with_known_generation_scope do
        service.query(
          'Que componentes aparecen?',
          entity_s3_uris: [ 's3://bucket/photo.jpg' ],
          entity_sources: [ 'image_upload' ],
          output_channel: :web,
          force_entity_filter: true,
          equipment_identity: known_manual_identity
        )
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, "PHOTO LABEL SAFETY OVERRIDE"
      assert_includes template, "Do not group labels under inferred categories"
      assert_includes template, "Safe form: `<LABEL>: identificador visible"
      assert template.index("# DELIVERY CHANNEL") < template.index("PHOTO LABEL SAFETY OVERRIDE")
    end
  end

  test 'query appends stop-work evidence override only for stop-work intent' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = authorized_retrieve
      service = BedrockRagService.new(account: @account)
      with_known_generation_scope do
        service.query('Cuando debo detener el trabajo?', equipment_identity: known_manual_identity)
      end

      template = client.last_retrieve_and_generate_params.dig(
        :retrieve_and_generate_configuration,
        :knowledge_base_configuration,
        :generation_configuration,
        :prompt_template,
        :text_prompt_template
      )
      assert_includes template, "STOP-WORK EVIDENCE OVERRIDE"
      assert_match(/Answer in running prose.*with no headings, field labels, bullets, or numbering/m, template)
      assert_match(/Both must come from the same retrieved evidence fragment/, template)
      assert_match(/Prior conversation context never promotes a precaution/, template)
      assert_not_includes template, "Precauciones e inspecciones"
      assert_not_includes template, "Disparador:"
    end
  end

  test 'query retries without filter when filtered result returns no results' do
    call_count = 0
    real_answer = "Here are the torque values: 10 Nm. [1]"
    open_hit = authorized_retrieve("Torque documentado: 10 Nm.", uri: "s3://bucket/manual.pdf")

    with_mock_bedrock_client do |client|
      client.generation_script = [ real_answer ]
      client.define_singleton_method(:retrieve) do |params|
        call_count += 1
        filter = params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
        if filter.to_s.include?("s3://bucket/junction_box.pdf")
          ::OpenStruct.new(retrieval_results: [])
        else
          open_hit
        end
      end

      own_pin_uri!('s3://bucket/junction_box.pdf')
      own_pin_uri!('s3://bucket/manual.pdf')
      service = BedrockRagService.new(account: @account)
      result = service.query('dame los torques', entity_s3_uris: [ 's3://bucket/junction_box.pdf' ])

      assert_equal 2, call_count, "Expected 2 calls: one with filter, one without"
      assert_equal :procedure_application, result[:applicability_violation]
      assert_equal :value_code, result[:applicability_violation_basis]
      assert_includes result[:answer], "no está confirmada"
      assert_not_includes result[:answer], "10 Nm"
      assert_empty result[:citations]
    end
  end

  test 'forced pinned query never retries globally when filtered result has no evidence' do
    call_count = 0

    with_mock_bedrock_client do |client|
      client.generation_script = [ "Orientación de Danebo: sin manual aplicable en este foco." ]
      client.define_singleton_method(:retrieve) do |_params|
        call_count += 1
        ::OpenStruct.new(retrieval_results: [])
      end

      service = BedrockRagService.new(account: @account)
      own_pin_uri!("s3://bucket/manual.pdf")
      result = service.query(
        "dame el procedimiento inexistente",
        entity_s3_uris: [ "s3://bucket/manual.pdf" ],
        force_entity_filter: true,
        response_locale: :es
      )

      assert_equal 1, call_count
      assert_includes client.generation_prompts.last, "Do not release the pin."
      assert_includes result[:answer], I18n.t("rag.pinned_focus_empty", locale: :es)
      assert_includes result[:answer], I18n.t("rag.empty_search_notice", locale: :es)
      assert_includes result[:answer], "Orientación de Danebo"
      assert_not_includes result[:answer], "DATA_NOT_AVAILABLE"
    end
  end

  test 'episode inherited T3 canned keeps both entity URIs and never opens rag_global' do
    elemont = "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/Montacargas 2N Temporizado-1 (1).pdf"
    cea15   = "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/manual-cea15p.pdf"
    retrieve_count = 0
    retrieve_filters = []

    with_mock_bedrock_client do |client|
      client.define_singleton_method(:retrieve) do |params|
        retrieve_count += 1
        retrieve_filters << params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
        ::OpenStruct.new(retrieval_results: [])
      end

      own_pin_uri!(elemont)
      own_pin_uri!(cea15)
      result = BedrockRagService.new(account: @account).query(
        "Elemont Montacargas Hidraulico Modelo MH",
        entity_s3_uris: [ elemont, cea15 ],
        force_entity_filter: true,
        auto_scope_filter: true,
        response_locale: :es,
        include_diagnostics: true
      )

      assert_equal 1, retrieve_count, "force_entity_filter must not open a second retrieve"
      assert_equal 1, retrieve_filters.size
      retrieve_filters.each do |filter|
        assert filter_contains?(filter, "original_source_uri", elemont)
        assert filter_contains?(filter, "original_source_uri", cea15)
        assert_not filter_contains?(filter, "account_id", @account.id.to_s)
      end
      assert_equal false, result.dig(:diagnostics, :canned_no_results)
      assert_not_includes result[:answer], "DATA_NOT_AVAILABLE"
    end
  end

  test 'aurora cold retry on a forced episode scope keeps both entity URIs' do
    elemont = "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/Montacargas 2N Temporizado-1 (1).pdf"
    cea15   = "s3://multimodal-source-destination/bulk_uploads/1/2026-08-31/manual-cea15p.pdf"
    attempts = 0
    rag_filters = []
    orig_sleep = Bedrock::AuroraColdStartRetry.method(:sleep_for)
    Bedrock::AuroraColdStartRetry.define_singleton_method(:sleep_for) { |_seconds| }

    with_mock_bedrock_client do |client|
      client.define_singleton_method(:retrieve) do |params|
        attempts += 1
        rag_filters << params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
        if attempts == 1
          raise Aws::BedrockAgentRuntime::Errors::ServiceError.new(
            nil,
            "The Aurora DB instance db-X is resuming after being auto-paused."
          )
        end

        ::OpenStruct.new(retrieval_results: [])
      end

      own_pin_uri!(elemont)
      own_pin_uri!(cea15)
      BedrockRagService.new(account: @account).query(
        "Elemont Montacargas Hidraulico Modelo MH",
        entity_s3_uris: [ elemont, cea15 ],
        force_entity_filter: true,
        auto_scope_filter: true,
        response_locale: :es
      )

      assert_equal 2, attempts
      rag_filters.each do |filter|
        assert filter_contains?(filter, "original_source_uri", elemont)
        assert filter_contains?(filter, "original_source_uri", cea15)
        assert_not filter_contains?(filter, "account_id", @account.id.to_s)
      end
    end
  ensure
    Bedrock::AuroraColdStartRetry.define_singleton_method(:sleep_for, orig_sleep)
  end

  # F2 — a canned "Sorry" response with no native citations but a successful
  # Retrieve fallback is a generation/parse failure, not an empty knowledge base.
  test 'flags a canned Sorry response when fallback retrieval found evidence' do
    own_pin_uri!("s3://bucket/manual.pdf")
    canned_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: "Sorry, I am unable to assist you with this request."),
      citations: [],
      session_id: TEST_SESSION_ID
    )
    retrieved_result = ::OpenStruct.new(
      content: ::OpenStruct.new(text: "Documented content that was retrieved."),
      location: ::OpenStruct.new(
        s3_location: ::OpenStruct.new(uri: "s3://bucket/manual.pdf")
      ),
      metadata: { "canonical_name" => "Manual", "account_id" => @account.id.to_s }
    )

    with_captured_quality_log do
      with_mock_bedrock_client(mock_retrieve_and_generate_response: canned_response) do |client|
        client.retrieve_response = ::OpenStruct.new(retrieval_results: [ retrieved_result ])
        result = BedrockRagService.new(account: @account).query('que es EC2', include_diagnostics: true)

        assert result[:diagnostics][:canned_no_results]
        assert result[:diagnostics][:canned_with_retrieval]
        assert_equal 0, result[:diagnostics][:raw_cited_references]
        assert_equal 1, result[:diagnostics][:safety_evidence_chunks].size
        # Evidence was retrieved, so this is not "the manual lacks the datum".
        # Blind resend loops (Fase 4 hallazgo 4); ask for the missing identifier.
        assert_includes result[:answer], "No pude redactar la respuesta a esta consulta"
        assert_includes result[:answer], "código exacto"
        assert_not_includes result[:answer], "Vuelve a enviar la consulta"
        assert_not_includes result[:answer], "No se encontró información"
      end
    end

    quality = captured_quality_payload
    assert_equal true, quality["canned_no_results"]
    assert_equal true, quality["canned_with_retrieval"]
    assert_equal "retrieve_chunks", quality["evidence_mode"]
  end

  test "canned-with-retrieval English copy asks for identifiers instead of a blind retry" do
    own_pin_uri!("s3://bucket/manual.pdf")
    canned_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: "Sorry, I am unable to assist you with this request."),
      citations: [],
      session_id: TEST_SESSION_ID
    )
    retrieved_result = ::OpenStruct.new(
      content: ::OpenStruct.new(text: "Documented content that was retrieved."),
      location: ::OpenStruct.new(
        s3_location: ::OpenStruct.new(uri: "s3://bucket/manual.pdf")
      ),
      metadata: { "canonical_name" => "Manual", "account_id" => @account.id.to_s }
    )

    with_mock_bedrock_client(mock_retrieve_and_generate_response: canned_response) do |client|
      client.retrieve_response = ::OpenStruct.new(retrieval_results: [ retrieved_result ])
      result = BedrockRagService.new(account: @account).query(
        "what is EC2",
        include_diagnostics: true,
        response_locale: :en
      )

      assert result[:diagnostics][:canned_with_retrieval]
      assert_includes result[:answer], "I could not compose an answer to this query"
      assert_includes result[:answer], "exact display or nameplate code"
      assert_not_includes result[:answer], "Send the query again"
      assert_not_includes result[:answer], "No information was found"
    end
  end

  test 'does not flag genuine no-results when fallback retrieval is empty' do
    canned_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: "Sorry, I am unable to assist you with this request."),
      citations: [],
      session_id: TEST_SESSION_ID
    )

    with_captured_quality_log do
      with_mock_bedrock_client(mock_retrieve_and_generate_response: canned_response) do
        result = BedrockRagService.new(account: @account).query('que es EC2', include_diagnostics: true)

        assert_not result[:diagnostics][:canned_no_results]
        assert_not result[:diagnostics][:canned_with_retrieval]
        assert_empty result[:diagnostics][:safety_evidence_chunks]
        assert_includes result[:answer], "No pude redactar la respuesta"
      end
    end

    quality = captured_quality_payload
    assert_equal false, quality["canned_no_results"]
    assert_equal false, quality["canned_with_retrieval"]
    assert_equal "none", quality["evidence_mode"]
  end

  test 'builds deterministic doc_refs from native citation metadata' do
    own_pin_uri!("s3://bucket/manual.pdf")
    citation = ::OpenStruct.new(
      generated_response_part: ::OpenStruct.new(
        text_response_part: ::OpenStruct.new(
          span: ::OpenStruct.new(start: 0, end: "Par documentado: 25 Nm.".length)
        )
      ),
      retrieved_references: [
        ::OpenStruct.new(
          content: ::OpenStruct.new(text: "Par documentado: 25 Nm."),
          location: ::OpenStruct.new(
            s3_location: ::OpenStruct.new(uri: "s3://bucket/chunks/manual-1.txt")
          ),
          metadata: {
            "canonical_name" => "Manual SEGURIDADES",
            "aliases" => [ "SEGURIDADES", "Manual 1.1-1" ],
            "original_source_uri" => "s3://bucket/manual.pdf",
            "doc_type" => "manual",
            "account_id" => @account.id.to_s
          }
        )
      ]
    )
    response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: "Par documentado: 25 Nm."),
      citations: [ citation ],
      session_id: TEST_SESSION_ID
    )

    with_mock_bedrock_client(mock_retrieve_and_generate_response: response) do
      result = BedrockRagService.new(account: @account).query("¿Cuál es el par?")

      assert_equal [
        {
          "source_uri" => "s3://bucket/manual.pdf",
          "canonical_name" => "Manual SEGURIDADES",
          "aliases" => [ "SEGURIDADES", "Manual 1.1-1" ],
          "doc_type" => "manual"
        }
      ], result[:doc_refs]
    end
  end

  # ===== detect_language_from_question =====
  # Heuristic must survive accent-less Spanish typed in the field (gloves, mobile keyboards).

  test 'detect_language_from_question: accent/ñ/inverted punctuation → :es' do
    assert_equal :es, BedrockRagService.detect_language_from_question('¿Cuánto tarda?')
    assert_equal :es, BedrockRagService.detect_language_from_question('modernización')
    assert_equal :es, BedrockRagService.detect_language_from_question('año')
  end

  test 'detect_language_from_question: long accent-less Spanish query → :es (regression)' do
    # Real user query that was previously misclassified as English because:
    # - no diacritics
    # - "cuanto" without tilde not in old keyword list
    # - length (94) exceeded the old 80-char cutoff for short-verb heuristic
    q = 'si deseo hacer una integracoon entre ellos guiame paso a paso y cuanto tiempo puede tardar ?'
    assert_equal :es, BedrockRagService.detect_language_from_question(q)
  end

  test 'detect_language_from_question: short accent-less Spanish → :es when >=2 tokens' do
    assert_equal :es, BedrockRagService.detect_language_from_question('dame los torques')
    assert_equal :es, BedrockRagService.detect_language_from_question('como instalar esto')
    assert_equal :es, BedrockRagService.detect_language_from_question('cuanto tiempo tarda')
  end

  test 'detect_language_from_question: English queries → :en' do
    assert_equal :en, BedrockRagService.detect_language_from_question('How do I install this?')
    assert_equal :en, BedrockRagService.detect_language_from_question('What is the torque specification for the brake?')
    assert_equal :en, BedrockRagService.detect_language_from_question('Show me the maintenance procedure')
  end

  test 'detect_language_from_question: single-hit Spanish word in English context stays :en' do
    # "entre" and "sobre" exist as loan-words in English; a single match must not flip locale.
    assert_equal :en, BedrockRagService.detect_language_from_question('tell me about entre nous philosophy')
  end

  test 'detect_language_from_question: blank falls back to I18n.default_locale, not ambient session locale' do
    I18n.with_locale(:es) do
      assert_equal :es, BedrockRagService.detect_language_from_question('')
      assert_equal :es, BedrockRagService.detect_language_from_question(nil)
    end

    # Regression: a session locale switched to :en (LocaleSwitchable) must not leak
    # into the blank-question default — policy is Spanish-by-default regardless of
    # the auth-time locale switcher.
    I18n.with_locale(:en) do
      assert_equal :es, BedrockRagService.detect_language_from_question('')
      assert_equal :es, BedrockRagService.detect_language_from_question(nil)
    end
  end

  test 'detect_language_from_question: no clear Spanish or English signal defaults to :es' do
    # Product change (TOC multi + UI plan): a bare manual name with no diacritics
    # and no function-word evidence either way must default to Spanish, not
    # silently fall back to English.
    assert_equal :es, BedrockRagService.detect_language_from_question('Manual Plataforma Tijera')
    assert_equal :es, BedrockRagService.detect_language_from_question('Orona 3G')
  end

  test 'strong_spanish_evidence? matches the same cases as detect_language_from_question :es' do
    assert BedrockRagService.strong_spanish_evidence?('¿Cuánto tarda?')
    assert BedrockRagService.strong_spanish_evidence?('como instalar esto')
    assert_not BedrockRagService.strong_spanish_evidence?('Manual Plataforma Tijera')
  end

  test 'strong_english_evidence? requires at least 2 distinct function-word tokens' do
    assert BedrockRagService.strong_english_evidence?('How do I install this?')
    assert BedrockRagService.strong_english_evidence?('Show me the maintenance procedure')
    assert_not BedrockRagService.strong_english_evidence?('Manual Plataforma Tijera')
    assert_not BedrockRagService.strong_english_evidence?('tell') # single token, below threshold
  end

  # --- Token tracking: counting deferred to TrackBedrockQueryJob ---

  test 'query enqueues TrackBedrockQueryJob with LocalTokenizer-estimated tokens and logs RAG_REGRESSION' do
    log_output = StringIO.new
    capture_logger = ActiveSupport::Logger.new(log_output)
    Rails.logger.broadcast_to(capture_logger)

    with_mock_bedrock_client do
      jobs_before = ActiveJob::Base.queue_adapter.enqueued_jobs.size

      svc = BedrockRagService.new(account: @account)
      svc.query('test question')

      track_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs[jobs_before..].select do |j|
        j[:job] == TrackBedrockQueryJob
      end

      assert_equal 1, track_jobs.size, 'TrackBedrockQueryJob must be enqueued exactly once'
      args = track_jobs.first[:args].first
      assert_kind_of Integer, args['input_tokens'],  'input_tokens must be precomputed via LocalTokenizer'
      assert_kind_of Integer, args['output_tokens'], 'output_tokens must be precomputed via LocalTokenizer'
      assert_nil args['prompt_text'],  'prompt_text must NOT be in job args'
      assert_nil args['answer_text'],  'answer_text must NOT be in job args'
      assert_equal 'provider_usage', args['token_source']
      assert_equal 'query', args['source'], 'source must be "query"'

      line = log_output.string.lines.find { |l| l.include?("[RAG_REGRESSION]") }
      assert line, "RAG_REGRESSION must be logged from the service"
      payload = JSON.parse(line.split("[RAG_REGRESSION] ", 2).last)
      assert_equal 'prompt_template_plus_observed_chunks', payload['input_token_basis']
      assert_equal 'retrieve_chunks', payload['observed_chunk_basis']
    end
  ensure
    Rails.logger.stop_broadcasting_to(capture_logger) if capture_logger
  end

  test 'query returns clean visible answer and logs DOC_REFS metadata via RAG_REGRESSION' do
    KbDocument.create!(
      s3_key: "s3://bucket/manual.pdf",
      display_name: "Manual",
      aliases: [],
      account: @account
    )

    raw_answer = <<~ANSWER.strip
      The documented value is 13.
      <DOC_REFS>[{"source_uri":"s3://bucket/manual.pdf","canonical_name":"Manual","aliases":[],"doc_type":"manual"}]</DOC_REFS>
    ANSWER
    citation = ::OpenStruct.new(
      retrieved_references: [
        ::OpenStruct.new(
          content: ::OpenStruct.new(text: "Documented value: 13"),
          location: ::OpenStruct.new(
            s3_location: ::OpenStruct.new(uri: "s3://bucket/chunks/manual-1.txt")
          ),
          metadata: {
            "canonical_name" => "Manual",
            "doc_sha256" => "sha-manual",
            "ingestion_path" => "manual_batch_v1",
            "original_source_uri" => "s3://bucket/manual.pdf",
            "account_id" => @account.id.to_s
          }
        )
      ]
    )
    response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: raw_answer),
      citations: [ citation ],
      session_id: TEST_SESSION_ID
    )

    log_output = StringIO.new
    capture_logger = ActiveSupport::Logger.new(log_output)
    Rails.logger.broadcast_to(capture_logger)

    with_mock_bedrock_client(mock_retrieve_and_generate_response: response) do
      jobs_before = ActiveJob::Base.queue_adapter.enqueued_jobs.size
      result = BedrockRagService.new(account: @account).query("What is the documented value?")
      job = ActiveJob::Base.queue_adapter.enqueued_jobs[jobs_before..].find do |candidate|
        candidate[:job] == TrackBedrockQueryJob
      end
      args = job[:args].first

      assert_equal "The documented value is 13.", result[:answer]
      assert_kind_of Integer, args['input_tokens']
      assert_kind_of Integer, args['output_tokens']
      assert_equal 'provider_usage', args['token_source']
      assert_nil args['answer_text'],  'answer_text must not be in job args'
      assert_nil args['prompt_text'],  'prompt_text must not be in job args'

      line = log_output.string.lines.find { |l| l.include?("[RAG_REGRESSION]") }
      assert line, "RAG_REGRESSION must be logged"
      payload = JSON.parse(line.split("[RAG_REGRESSION] ", 2).last)
      assert_equal true,            payload["doc_refs_present"]
      assert_equal true,            payload["doc_refs_valid"]
      assert_equal "sha-manual",    payload.dig("observed_chunks", 0, "doc_sha256")
      assert_equal "manual_batch_v1", payload.dig("observed_chunks", 0, "ingestion_path")
    end
  ensure
    Rails.logger.stop_broadcasting_to(capture_logger) if capture_logger
  end

  # ===== [RAG_QUALITY] evidence telemetry =====

  test 'RAG_QUALITY logs guidance without cited evidence and still records retrieved source uris' do
    KbDocument.create!(s3_key: "s3://bucket/manual.pdf", display_name: "Manual", aliases: [], account: @account)

    raw_answer = <<~ANSWER.strip
      The documented value is 13. [1]
      <DOC_REFS>[{"source_uri":"s3://bucket/manual.pdf","canonical_name":"Manual","aliases":[],"doc_type":"manual"}]</DOC_REFS>
    ANSWER
    citation = ::OpenStruct.new(
      retrieved_references: [
        ::OpenStruct.new(
          content: ::OpenStruct.new(text: "Documented value: 13"),
          location: ::OpenStruct.new(
            s3_location: ::OpenStruct.new(uri: "s3://bucket/chunks/manual-1.txt")
          ),
          metadata: {
            "canonical_name" => "Manual",
            "doc_sha256" => "sha-manual",
            "ingestion_path" => "manual_batch_v1",
            "original_source_uri" => "s3://bucket/manual.pdf",
            "account_id" => @account.id.to_s
          }
        )
      ]
    )
    response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: raw_answer),
      citations: [ citation ],
      session_id: TEST_SESSION_ID
    )

    with_captured_quality_log do
      with_mock_bedrock_client(mock_retrieve_and_generate_response: response) do
        BedrockRagService.new(account: @account).query("What is the documented value?")
      end
    end

    payload = captured_quality_payload
    assert_equal false, payload["evidence_present"]
    assert_equal "retrieve_chunks", payload["evidence_mode"]
    assert_equal 1, payload["doc_refs_count"]
    assert_includes payload["retrieved_source_uris"], "s3://bucket/chunks/manual-1.txt"
  end

  test 'RAG_QUALITY separates fallback retrieval context from native attribution under a pin' do
    KbDocument.create!(s3_key: "s3://bucket/manual.pdf", display_name: "Manual", aliases: [], account: @account)
    doc_refs_answer = "Par de apriete: 25 Nm.\n<DOC_REFS>[{\"source_uri\":\"s3://bucket/manual.pdf\",\"canonical_name\":\"Manual\",\"aliases\":[],\"doc_type\":\"manual\"}]</DOC_REFS>"
    no_citation_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: doc_refs_answer),
      citations: [],
      session_id: TEST_SESSION_ID
    )
    retrieved_result = ::OpenStruct.new(
      content: ::OpenStruct.new(text: "Par de apriete documentado: 25 Nm."),
      location: ::OpenStruct.new(
        s3_location: ::OpenStruct.new(uri: "s3://bucket/chunks/manual-1.txt")
      ),
      metadata: {
        "canonical_name" => "Manual",
        "original_source_uri" => "s3://bucket/manual.pdf",
        "account_id" => @account.id.to_s
      }
    )

    with_captured_quality_log do
      with_mock_bedrock_client(mock_retrieve_and_generate_response: no_citation_response) do |client|
        client.retrieve_response = ::OpenStruct.new(retrieval_results: [ retrieved_result ])
        BedrockRagService.new(account: @account).query(
          'torque del freno',
          entity_s3_uris:      [ 's3://bucket/manual.pdf' ],
          force_entity_filter: true
        )
      end
    end

    payload = captured_quality_payload
    assert_equal false, payload["evidence_present"]
    assert_equal true, payload["retrieval_context_present"]
    assert_equal "retrieve_chunks", payload["evidence_mode"]
    assert_equal 1, payload["doc_refs_count"]
    assert_includes payload["retrieved_source_uris"], "s3://bucket/chunks/manual-1.txt"
  end

  test 'RAG_QUALITY logs evidence_present false and evidence_mode none when no citations or doc_refs are returned' do
    with_captured_quality_log do
      with_mock_bedrock_client(mock_retrieve_and_generate_response: fake_response('S3 is object storage.')) do
        BedrockRagService.new(account: @account).query('What is S3?')
      end
    end

    payload = captured_quality_payload
    assert_equal false, payload["evidence_present"]
    assert_equal "none", payload["evidence_mode"]
    assert_equal 0, payload["doc_refs_count"]
    assert_equal [], payload["retrieved_source_uris"]
  end

  test 'query does NOT call AnthropicTokenCounter.count_query (no network API call on request path)' do
    called = false
    orig = AnthropicTokenCounter.method(:count_query)
    AnthropicTokenCounter.define_singleton_method(:count_query) do |**kwargs|
      called = true
      orig.call(**kwargs)
    end

    with_mock_bedrock_client do
      svc = BedrockRagService.new(account: @account)
      svc.query('test question')
    end

    assert_not called, 'BedrockRagService must use LocalTokenizer, not the count_query API endpoint'
  ensure
    AnthropicTokenCounter.define_singleton_method(:count_query) { |**kwargs| orig.call(**kwargs) }
  end

  test 'web_delivery_channel_directive favors concise field answers' do
    svc = BedrockRagService.allocate
    out = svc.send(:web_delivery_channel_directive)
    assert_match(/under 300 words/, out)
    assert_match(/Do not repeat the conclusion/, out)
    assert_match(/preserve every retrieved fact/, out)
    assert_not_includes out, "numbered lists"
    assert_includes out, "short paragraphs"
  end

  test 'exhaustive queries override the web answer length target' do
    svc = BedrockRagService.allocate
    out = svc.send(
      :load_generation_prompt_with_locale,
      'Enumera todas las pruebas de funcionamiento antes de operar',
      response_locale: :es,
      output_channel: :web
    )

    assert_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
    assert_match(/the 300-word target\s+does not apply/, out)
    assert_match(/paragraph count must equal the ledger count/, out)
    assert_match(/Associate each result only with the numbered action/, out)
    assert_match(/keep left\/right, forward\/reverse/, out)
    assert_match(/ground\/platform controls as\s+separate paragraphs/, out)
    assert_match(/Begin immediately with the first paragraph/, out)
    assert_match(/say so in one clause; do not print\s+DATA_NOT_AVAILABLE/, out)
    assert_includes out, 'Do not name or invent a counterpart'
    assert_not_includes out, '# DELIVERY CHANNEL'
    assert out.index('# FINAL LANGUAGE REMINDER') < out.index('# EXHAUSTIVE COMPLETENESS OVERRIDE')
  end

  test 'focused queries do not receive the exhaustive completeness override' do
    svc = BedrockRagService.allocate
    out = svc.send(
      :load_generation_prompt_with_locale,
      '¿Cómo pruebo el freno?',
      response_locale: :es,
      output_channel: :web
    )

    assert_not_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
  end

  # CG-D19: the technician reads prose on every path. The directives keep
  # their evidence rules (ledger, no borrowed result, same-fragment pairing)
  # and drop the field labels.
  STOP_WORK_LABELS = [ 'Precauciones e inspecciones', 'Detención obligatoria', 'Disparador:', 'Acción obligatoria:' ].freeze
  EXHAUSTIVE_LABELS = [ '`Prueba:', '`Acción:', '`Resultado esperado:' ].freeze

  test 'exhaustive query without stop-work asks for one prose paragraph per test' do
    question = 'Enumera todas las pruebas de funcionamiento antes de operar'
    svc = BedrockRagService.allocate
    assert_nil svc.send(:query_safety_directive, question)
    assert svc.send(:query_completeness_directive, question).present?

    out = generation_prompt(question)

    assert_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
    assert_match(/one short paragraph per documented test, with no\s+headings, field labels, bullets, or numbering/, out)
    assert_match(/the paragraph count must equal the ledger count/, out)
    assert_match(/Never borrow a result from a\s+preceding or following action/, out)
    assert_includes out, 'The entire visible response must consist only of those paragraphs'
    EXHAUSTIVE_LABELS.each { |label| assert_not_includes out, label }
    assert_not_includes out, '# STOP-WORK EVIDENCE OVERRIDE'
    assert_not_includes out, '# EXHAUSTIVE STOP-WORK COVERAGE'
  end

  test 'stop-work query without exhaustive intent asks for prose that keeps precautions apart' do
    question = '¿Cuándo debo detener el trabajo?'
    svc = BedrockRagService.allocate
    assert svc.send(:query_safety_directive, question).present?
    assert_nil svc.send(:query_completeness_directive, question)

    out = generation_prompt(question)

    assert_includes out, '# STOP-WORK EVIDENCE OVERRIDE'
    assert_match(/Answer in running prose.*with no headings, field labels, bullets, or numbering/m, out)
    assert_match(/say the finding\s+as a precaution, never as a stop condition/, out)
    assert_match(/Both must come from the same retrieved evidence fragment/, out)
    STOP_WORK_LABELS.each { |label| assert_not_includes out, label }
    assert_not_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
    assert_not_includes out, '# EXHAUSTIVE STOP-WORK COVERAGE'
    assert_not_includes out, 'The entire visible response must consist only of those paragraphs'
  end

  test 'exhaustive stop-work query without a pin uses the stop-work prose and completeness only as coverage' do
    question = 'Dame la lista completa de comprobaciones que obligan a detener el trabajo.'
    svc = BedrockRagService.allocate
    raw_completeness = svc.send(:query_completeness_directive, question)

    assert svc.send(:query_safety_directive, question).present?
    assert raw_completeness.present?
    assert RagRetrievalProfile.new(question: question).exhaustive_query?
    assert_includes raw_completeness, 'The entire visible response must consist only of those paragraphs'

    out = generation_prompt(question)

    assert_includes out, '# STOP-WORK EVIDENCE OVERRIDE'
    assert_not_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
    assert_not_includes out, 'The entire visible response must consist only of those paragraphs'
    assert_not_includes out, 'one short paragraph per documented test'
    assert_includes out, '# EXHAUSTIVE STOP-WORK COVERAGE'
    assert_match(/include every documented\s+stop-relevant\s+condition/, out)
    assert_match(/Never invent an expected result/, out)
    assert_match(/Never copy a result from a\s+neighboring action/, out)
    assert_match(/Both must come from the same retrieved evidence fragment/, out)
    assert_match(/never promotes a precaution/, out)
    (STOP_WORK_LABELS + EXHAUSTIVE_LABELS).each { |label| assert_not_includes out, label }
    assert_not_includes out, '# DELIVERY CHANNEL'
  end

  test 'literal label rules stay in force on an ordinary schematic question' do
    out = generation_prompt('En el esquema, ¿qué función identifica cada etiqueta?')

    assert_literal_label_rules out
    assert_not_includes out, '# STOP-WORK EVIDENCE OVERRIDE'
    assert_not_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
  end

  test 'literal label rules stay in force when the completeness override also applies' do
    out = generation_prompt('Dame la lista completa de las funciones de las etiquetas del esquema')

    assert_includes out, '# EXHAUSTIVE COMPLETENESS OVERRIDE'
    assert_literal_label_rules out
  end

  test 'literal label rules stay in force when the stop-work override also applies' do
    out = generation_prompt('¿Cuándo debo detener el trabajo si una etiqueta del esquema no identifica su función?')

    assert_includes out, '# STOP-WORK EVIDENCE OVERRIDE'
    assert_literal_label_rules out
  end

  test 'query returns the resolved scope and filter actually applied' do
    with_mock_bedrock_client do
      own_pin_uri!('s3://bucket/manual.pdf')
      result = BedrockRagService.new(account: @account).query(
        '¿Cómo pruebo el freno?',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ],
        entity_sources: [ 'document' ],
        force_entity_filter: true
      )
      trace = result[:retrieval_trace]

      assert_equal [ 's3://bucket/manual.pdf' ], trace[:resolved_scope_s3_uris]
      assert_equal [ 's3://bucket/manual.pdf' ], trace[:applied_filter_s3_uris]
      assert_equal true, trace[:force_entity_filter]
      assert_equal 3, trace.dig(:vector_search_configuration, 'number_of_results')
      assert_match(/\A[0-9a-f]{64}\z/, trace[:vector_search_configuration_sha256])
    end
  end

  test 'retrieve preflight shares the production vector configuration builder' do
    with_mock_bedrock_client do |client|
      client.retrieve_response = ::OpenStruct.new(
        retrieval_results: [
          ::OpenStruct.new(
            content: ::OpenStruct.new(text: 'Prueba documentada'),
            score: 0.9,
            metadata: { 'original_source_uri' => 's3://bucket/manual.pdf', 'account_id' => @account.id.to_s },
            location: ::OpenStruct.new(
              s3_location: ::OpenStruct.new(uri: 's3://bucket/chunks/manual-1.txt')
            )
          )
        ]
      )
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/manual.pdf')
      result = service.retrieve_chunks(
        'Enumera todas las pruebas de funcionamiento',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ],
        entity_sources: [ 'document' ],
        force_entity_filter: true,
        number_of_results: 15
      )
      applied = client.last_retrieve_params.dig(
        :retrieval_configuration,
        :vector_search_configuration
      )
      production = service.build_vector_search_configuration(
        question: 'Enumera todas las pruebas de funcionamiento',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ],
        entity_sources: [ 'document' ],
        number_of_results: 15
      )

      assert_equal production, applied
      assert_equal applied.deep_stringify_keys,
                   result.dig(:retrieval_trace, :vector_search_configuration)
      assert_equal Digest::SHA256.hexdigest('Prueba documentada'),
                   result.dig(:chunks, 0, :chunk_sha256)
    end
  end

  test 'retrieve_chunks logs a kb_retrieve PILOT_USAGE line and never enqueues TrackBedrockQueryJob' do
    log_output = StringIO.new
    capture_logger = ActiveSupport::Logger.new(log_output)
    Rails.logger.broadcast_to(capture_logger)

    with_mock_bedrock_client do |client|
      client.retrieve_response = ::OpenStruct.new(
        retrieval_results: [
          ::OpenStruct.new(
            content: ::OpenStruct.new(text: 'Prueba documentada'),
            score: 0.9,
            metadata: { 'original_source_uri' => 's3://bucket/manual.pdf', 'account_id' => @account.id.to_s },
            location: ::OpenStruct.new(s3_location: ::OpenStruct.new(uri: 's3://bucket/chunks/manual-1.txt'))
          )
        ]
      )
      jobs_before = ActiveJob::Base.queue_adapter.enqueued_jobs.size
      service = BedrockRagService.new(account: @account)
      own_pin_uri!('s3://bucket/manual.pdf')

      service.retrieve_chunks(
        'Enumera todas las pruebas de funcionamiento',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ],
        force_entity_filter: true,
        account_id: @account.id,
        correlation_id: 'corr-1'
      )

      track_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs[jobs_before..].select { |j| j[:job] == TrackBedrockQueryJob }
      assert_empty track_jobs, 'retrieve_chunks must never enqueue TrackBedrockQueryJob'

      line = log_output.string.lines.find { |l| l.include?("[PILOT_USAGE]") && l.include?('"event":"kb_retrieve"') }
      assert line, "kb_retrieve PILOT_USAGE line must be logged"
      payload = JSON.parse(line.split("[PILOT_USAGE] ", 2).last)
      assert_equal @account.id, payload["account_id"]
      assert_equal "corr-1", payload["correlation_id"]
      assert_equal 1, payload["results_count"]
      assert_equal "ok", payload["result"]
      assert_equal true, payload["filter_applied"]
      assert_equal "Enumera todas las pruebas de funcionamiento", payload["retrieval_query_text"]
      assert_equal Digest::SHA256.hexdigest("Enumera todas las pruebas de funcionamiento"), payload["retrieval_query_sha"]
      assert_equal 1, payload["effective_k"]
      assert payload["requested_k"].is_a?(Integer)
      assert payload["search_type"].present?
      assert_equal 16, payload["filter_fingerprint"].length
      assert_equal "retrieve_only", payload["route_taken"]
      assert_not payload.key?("user_id")
      assert_not payload.key?("conversation_session_id")
    end
  ensure
    Rails.logger.stop_broadcasting_to(capture_logger) if capture_logger
  end

  test "retrieve_chunks keeps the caller user and session on the same kb_retrieve event" do
    log_output = StringIO.new
    capture_logger = ActiveSupport::Logger.new(log_output)
    Rails.logger.broadcast_to(capture_logger)

    with_mock_bedrock_client do |client|
      client.retrieve_response = ::OpenStruct.new(retrieval_results: [])
      service = BedrockRagService.new(account: @account)
      service.retrieve_chunks(
        "nivelacion",
        account_id: @account.id,
        user_id: users(:one).id,
        conversation_session_id: 44,
        correlation_id: "query:attr"
      )
    end

    line = log_output.string.lines.find { |entry| entry.include?('"event":"kb_retrieve"') }
    payload = JSON.parse(line.split("[PILOT_USAGE] ", 2).last)
    assert_equal @account.id, payload["account_id"]
    assert_equal users(:one).id, payload["user_id"]
    assert_equal 44, payload["conversation_session_id"]
    assert_equal "query:attr", payload["correlation_id"]
  ensure
    Rails.logger.stop_broadcasting_to(capture_logger) if capture_logger
  end

  test 'vector configuration always includes account filter without pins' do
    service = BedrockRagService.new(account: @account)
    config = service.build_vector_search_configuration(question: "What is S3?")

    assert_account_filter config[:filter]
  end

  test 'vector configuration scopes a pinned document to that document alone' do
    service = BedrockRagService.new(account: @account)
    own_pin_uri!("s3://bucket/manual.pdf")
    config = service.build_vector_search_configuration(
      question: "What is this manual?",
      entity_s3_uris: [ "s3://bucket/manual.pdf" ]
    )

    assert filter_contains?(config[:filter], "original_source_uri", "s3://bucket/manual.pdf")
    assert_not filter_contains?(config[:filter], "account_id", @account.id.to_s)
    assert_no_filter_key config[:filter], "page_number"
  end

  # ── Fase 1 (ciclo 4, N10): page-pin filter ──

  test 'page-pin filter is absent when the flag is off, even naming a page' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => nil) do
      service = BedrockRagService.new(account: @account)
      config = service.build_vector_search_configuration(question: 'Qué dice la página 46?')

      assert_no_filter_key config[:filter], 'page_number'
    end
  end

  test 'page-pin filter is absent by default (flag unset) when a page is named' do
    service = BedrockRagService.new(account: @account)
    config = service.build_vector_search_configuration(question: 'Qué dice la página 46?')

    assert_no_filter_key config[:filter], 'page_number'
  end

  test 'a named page does not pin retrieval even when the page flag is on' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)
      config = service.build_vector_search_configuration(question: 'Qué dice la página 46?')

      assert_no_filter_key config[:filter], 'page_number'
      assert_account_filter config[:filter]
    end
  end

  test 'pág. and page mentions do not pin retrieval' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)

      assert_no_filter_key service.build_vector_search_configuration(question: 'ver pág. 92')[:filter], 'page_number'
      assert_no_filter_key service.build_vector_search_configuration(question: 'see page 7 for details')[:filter], 'page_number'
    end
  end

  test 'page-pin filter is absent when the question names more than one page' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)
      config = service.build_vector_search_configuration(
        question: 'compara la página 46 con la página 79'
      )

      assert_no_filter_key config[:filter], 'page_number'
    end
  end

  test 'a pinned document stays that document when the question also names a page' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      own_pin_uri!('s3://bucket/manual.pdf')
      service = BedrockRagService.new(account: @account)
      config = service.build_vector_search_configuration(
        question: 'página 46',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ]
      )

      assert filter_contains?(config[:filter], 'original_source_uri', 's3://bucket/manual.pdf')
      assert_no_filter_key config[:filter], 'page_number'
      assert_not filter_contains?(config[:filter], 'account_id', @account.id.to_s)
    end
  end

  test 'apply_page_filter: false suppresses the page-pin filter even with the flag on' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      service = BedrockRagService.new(account: @account)
      config = service.build_vector_search_configuration(
        question: 'página 46', apply_page_filter: false
      )

      assert_no_filter_key config[:filter], 'page_number'
    end
  end

  test 'retrieve_chunks and query share the page-pin filter via build_vector_search_configuration' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      with_mock_bedrock_client do |client|
        client.retrieve_response = ::OpenStruct.new(retrieval_results: [])
        service = BedrockRagService.new(account: @account)
        service.retrieve_chunks('página 46')

        assert_no_filter_key(
          client.last_retrieve_params.dig(:retrieval_configuration, :vector_search_configuration, :filter),
          'page_number'
        )
      end
    end
  end

  test 'a named page does not open a second call when the document pin is forced' do
    with_env_vars('RAG_PAGE_PIN_ENABLED' => 'true') do
      with_mock_bedrock_client do |client|
        call_filters = []
        client.define_singleton_method(:retrieve) do |params|
          call_filters << params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
          ::OpenStruct.new(retrieval_results: [])
        end

        own_pin_uri!('s3://bucket/manual.pdf')
        BedrockRagService.new(account: @account).query(
          'Qué dice la página 46?',
          entity_s3_uris: [ 's3://bucket/manual.pdf' ],
          force_entity_filter: true
        )

        assert_equal 1, call_filters.size
        assert_no_filter_key call_filters.first, 'page_number'
        assert filter_contains?(call_filters.first, 'original_source_uri', 's3://bucket/manual.pdf')
      end
    end
  end

  test 'filtered retry preserves account filter when document filter is stripped' do
    with_mock_bedrock_client do |client|
      call_filters = []
      client.define_singleton_method(:retrieve) do |params|
        call_filters << params.dig(:retrieval_configuration, :vector_search_configuration, :filter)
        ::OpenStruct.new(retrieval_results: [])
      end

      own_pin_uri!('s3://bucket/manual.pdf')
      BedrockRagService.new(account: @account).query(
        'torque del freno',
        entity_s3_uris: [ 's3://bucket/manual.pdf' ]
      )

      assert_equal 2, call_filters.size
      assert filter_contains?(call_filters.first, "original_source_uri", "s3://bucket/manual.pdf")
      assert_not filter_contains?(call_filters.first, "account_id", @account.id.to_s)
      assert_account_filter call_filters.second
      assert filter_contains?(call_filters.second, "account_id", accounts(:pilot).id.to_s)
      assert filter_contains?(call_filters.second, "manual_corpus", "general")
      assert_no_filter_key call_filters.second, "original_source_uri"
      assert_no_filter_key call_filters.second, "x-amz-bedrock-kb-source-uri"
    end
  end

  test 'custom_config cannot widen the account filter' do
    with_mock_bedrock_client do |client|
      result = BedrockRagService.new(account: @account).query(
        "What is S3?",
        custom_config: {
          retrieval_configuration: {
            vector_search_configuration: {
              filter: { equals: { key: "account_id", value: accounts(:climb).id.to_s } }
            }
          }
        }
      )

      assert_equal BedrockRagService::DENY_RETRIEVAL, result[:retrieval]
      assert_nil client.last_retrieve_and_generate_params
    end
  end

  test 'extract_doc_refs discards source_uri outside current account' do
    own_doc = KbDocument.create!(
      s3_key: "own.pdf",
      display_name: "Own",
      aliases: [],
      account: @account
    )
    other_doc = KbDocument.create!(
      s3_key: "other.pdf",
      display_name: "Other",
      aliases: [],
      account: accounts(:climb)
    )
    answer = <<~ANSWER
      Answer.
      <DOC_REFS>[
        {"source_uri":"#{own_doc.canonical_uri}","canonical_name":"Own","aliases":[],"doc_type":"manual"},
        {"source_uri":"#{other_doc.canonical_uri}","canonical_name":"Other","aliases":[],"doc_type":"manual"}
      ]</DOC_REFS>
    ANSWER

    result = BedrockRagService.new(account: @account).send(:extract_doc_refs, answer)

    assert_equal [ "Own" ], result[:doc_refs].pluck("canonical_name")
  end

  test 'extract_doc_refs preserves blank source_uri for fallback resolution' do
    answer = <<~ANSWER
      Answer.
      <DOC_REFS>[
        {"source_uri":"","canonical_name":"Manual","aliases":["PDCM"],"doc_type":"manual"}
      ]</DOC_REFS>
    ANSWER

    result = BedrockRagService.new(account: @account).send(:extract_doc_refs, answer)

    assert_equal [ "Manual" ], result[:doc_refs].pluck("canonical_name")
    assert_equal "", result[:doc_refs].first["source_uri"]
    assert_equal [ "PDCM" ], result[:doc_refs].first["aliases"]
  end

  # ── Gate 9R I0: one row per billable invocation, filtered + global correlated ──

  def generation_prompt(question)
    BedrockRagService.allocate.send(
      :load_generation_prompt_with_locale,
      question,
      response_locale: :es,
      output_channel: :web
    )
  end

  def assert_literal_label_rules(prompt)
    assert_includes prompt, '# LITERAL LABEL RULES'
    assert_includes prompt, '`<IDENTIFICADOR>: identificador visible; función: DATA_NOT_AVAILABLE`'
    assert_includes prompt, 'The completeness and stop-work overrides do not remove or invalidate this safe form.'
  end

  def own_pin_uri!(uri, account: @account)
    KbDocument.create!(account: account, s3_key: uri, display_name: File.basename(uri.to_s), aliases: [])
  end

  def uri_key_clauses(filter)
    found = []
    walk = lambda do |node|
      case node
      when Hash
        clause = node[:equals] || node[:in]
        found << clause if clause && BedrockRagService::URI_METADATA_KEYS.include?(clause[:key])
        node.each_value { |value| walk.call(value) }
      when Array
        node.each { |value| walk.call(value) }
      end
    end
    walk.call(filter)
    found
  end

  def assert_bedrock_filter(node, depth: 1)
    list = node[:or_all] || node[:and_all] if node.is_a?(Hash)
    return unless list

    assert_operator depth, :<=, 2, node.inspect
    assert_includes 2..5, list.size, node.inspect
    list.each { |child| assert_bedrock_filter(child, depth: depth + 1) }
  end

  def assert_account_filter(filter)
    assert filter_contains?(filter, "account_id", @account.id.to_s),
           "expected account_id=#{@account.id} filter in #{filter.inspect}"
  end

  def assert_filter_key(filter, key)
    assert filter_key_present?(filter, key), "expected #{key} filter in #{filter.inspect}"
  end

  def assert_no_filter_key(filter, key)
    assert_not filter_key_present?(filter, key), "did not expect #{key} filter in #{filter.inspect}"
  end

  def filter_contains?(node, key, value)
    case node
    when Hash
      equals = node[:equals] || node["equals"]
      return true if equals && (equals[:key] || equals["key"]).to_s == key &&
                     (equals[:value] || equals["value"]).to_s == value

      included = node[:in] || node["in"]
      if included && (included[:key] || included["key"]).to_s == key
        values = Array(included[:value] || included["value"]).map(&:to_s)
        return true if values.include?(value.to_s)
      end

      node.any? { |_k, v| filter_contains?(v, key, value) }
    when Array
      node.any? { |v| filter_contains?(v, key, value) }
    else
      false
    end
  end

  def filter_key_present?(node, key)
    case node
    when Hash
      equals = node[:equals] || node["equals"]
      return true if equals && (equals[:key] || equals["key"]).to_s == key

      included = node[:in] || node["in"]
      return true if included && (included[:key] || included["key"]).to_s == key

      node.any? { |_k, v| filter_key_present?(v, key) }
    when Array
      node.any? { |v| filter_key_present?(v, key) }
    else
      false
    end
  end

  # Unlike filter_contains?/filter_key_present?, returns the raw (untyped)
  # value so callers can assert on its class (E2: page_number must stay
  # Integer, never a String) instead of a stringified comparison.
  def find_filter_value(node, key)
    case node
    when Hash
      equals = node[:equals] || node["equals"]
      if equals && (equals[:key] || equals["key"]).to_s == key
        return equals[:value] || equals["value"]
      end

      node.each_value do |value|
        found = find_filter_value(value, key)
        return found unless found.nil?
      end
      nil
    when Array
      node.each do |value|
        found = find_filter_value(value, key)
        return found unless found.nil?
      end
      nil
    end
  end

  # Captures Rails.logger output for the duration of the block and stores the
  # last [RAG_QUALITY] line so callers can assert on its JSON payload.
  def with_captured_quality_log
    log_output = StringIO.new
    capture_logger = ActiveSupport::Logger.new(log_output)
    Rails.logger.broadcast_to(capture_logger)
    yield
    @quality_log_output = log_output
  ensure
    Rails.logger.stop_broadcasting_to(capture_logger) if capture_logger
  end

  def captured_quality_payload
    line = @quality_log_output.string.lines.find { |l| l.include?("[RAG_QUALITY]") }
    assert line, "[RAG_QUALITY] must be logged"
    JSON.parse(line.split("[RAG_QUALITY] ", 2).last)
  end

  def capture_tracking_jobs
    captured = []
    original = TrackBedrockQueryJob.method(:perform_later)
    TrackBedrockQueryJob.define_singleton_method(:perform_later) { |**kwargs| captured << kwargs }
    yield
    captured
  ensure
    restore_perform_later(TrackBedrockQueryJob)
  end

  test "query propagates attribution to tracking and RAG_QUALITY" do
    jobs = nil

    with_mock_bedrock_client do
      with_captured_quality_log do
        jobs = capture_tracking_jobs do
          BedrockRagService.new(account: @account).query(
            "What is documented?",
            account_id: @account.id,
            user_id: 77,
            conversation_session_id: 88
          )
        end
      end
    end

    tracked = jobs.find { |job| job[:source] == "query" }
    assert_equal @account.id, tracked[:account_id]
    assert_equal 77, tracked[:user_id]
    assert_equal 88, tracked[:conversation_session_id]

    quality = captured_quality_payload
    assert_equal @account.id, quality["account_id"]
    assert_equal 77, quality["user_id"]
    assert_equal 88, quality["conversation_session_id"]
    assert_match(/\Aquery:/, quality["correlation_id"])
  end

  test 'filtered no-results fallback leaves two correlated rows: rag_filtered then rag_global' do
    bedrock_sorry = "Sorry, I am unable to assist you with this request."

    hit = authorized_retrieve("Torque documentado: 25 Nm.")
    with_mock_bedrock_client do |client|
      call_count = 0
      client.generation_script = [ bedrock_sorry, "Documented torque: 25 Nm." ]
      client.define_singleton_method(:retrieve) do |_params|
        call_count += 1
        hit
      end

      captured = capture_tracking_jobs do
        own_pin_uri!('s3://bucket/manual.pdf')
        BedrockRagService.new(account: @account).query('torque del freno', entity_s3_uris: [ 's3://bucket/manual.pdf' ])
      end

      assert_equal 1, call_count, 'non-reference guidance does not open-corpus retry'
      assert_equal 1, captured.size, 'one BedrockQuery row for the guidance generation'

      filtered = captured.first
      assert_equal 'rag_filtered', filtered[:route]
      assert_equal 1,              filtered[:attempt]

      assert filtered[:correlation_id].to_s.start_with?('query:'), 'correlation must use the query: scheme'
      assert_equal 3000, filtered[:max_tokens]
      assert_kind_of Integer, filtered[:input_tokens],  'filtered row must have precomputed input_tokens'
      assert_kind_of Integer, filtered[:output_tokens], 'filtered row must have precomputed output_tokens'
      assert_equal 'provider_usage', filtered[:token_source]
    end
  end

  test 'single filtered query leaves one rag_filtered row with attempt 1' do
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer('Par de apriete: 25 Nm.')) do
      captured = capture_tracking_jobs do
        own_pin_uri!('s3://bucket/manual.pdf')
        BedrockRagService.new(account: @account).query('torque del freno', entity_s3_uris: [ 's3://bucket/manual.pdf' ])
      end

      assert_equal 1, captured.size
      assert_equal 'rag_filtered', captured.first[:route]
      assert_equal 1,              captured.first[:attempt]
      assert captured.first[:correlation_id].to_s.start_with?('query:')
    end
  end

  test 'unfiltered query (no entities) leaves one rag_global row' do
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer('S3 is object storage.')) do
      captured = capture_tracking_jobs do
        BedrockRagService.new(account: @account).query('What is S3?')
      end

      assert_equal 1, captured.size
      assert_equal 'rag_global', captured.first[:route]
      assert_equal 1,            captured.first[:attempt]
    end
  end

  # Fase 1 (plan_tracking_piloto_2026-08-04.md): the correlation_id must be
  # coined once by the caller (RagController#ask) and honored here, not
  # re-minted internally — otherwise an interaction that fails before Bedrock
  # is unreconstructable (H3).
  test 'query honors an externally supplied correlation_id instead of minting its own' do
    captured = nil

    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer('S3 is object storage.')) do
      with_captured_quality_log do
        captured = capture_tracking_jobs do
          BedrockRagService.new(account: @account).query('What is S3?', correlation_id: 'query:external-fixed-id')
        end
      end
    end

    assert_equal 1, captured.size
    assert_equal 'query:external-fixed-id', captured.first[:correlation_id]

    quality = captured_quality_payload
    assert_equal 'query:external-fixed-id', quality['correlation_id']
  end

  test 'query mints its own correlation_id when the caller passes none (unchanged behavior)' do
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer('S3 is object storage.')) do
      captured = capture_tracking_jobs do
        BedrockRagService.new(account: @account).query('What is S3?')
      end

      assert_equal 1, captured.size
      assert captured.first[:correlation_id].to_s.start_with?('query:')
      assert_not_equal 'query:external-fixed-id', captured.first[:correlation_id]
    end
  end

  test 'filtered technical answer without citations uses fallback chunks for existence validation' do
    KbDocument.create!(
      s3_key: "s3://bucket/manual.pdf",
      display_name: "Manual",
      aliases: [],
      account: @account
    )
    doc_refs_answer = "Par de apriete: 25 Nm.\n<DOC_REFS>[{\"source_uri\":\"s3://bucket/manual.pdf\",\"canonical_name\":\"Manual\",\"aliases\":[],\"doc_type\":\"manual\"}]</DOC_REFS>"
    no_citation_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: doc_refs_answer),
      citations: [],
      session_id: TEST_SESSION_ID
    )
    retrieved_result = ::OpenStruct.new(
      content: ::OpenStruct.new(text: "Par de apriete documentado: 25 Nm."),
      location: ::OpenStruct.new(
        s3_location: ::OpenStruct.new(uri: "s3://bucket/chunks/manual-1.txt")
      ),
      metadata: {
        "canonical_name" => "Manual",
        "original_source_uri" => "s3://bucket/manual.pdf",
        "account_id" => @account.id.to_s
      }
    )

    with_mock_bedrock_client(mock_retrieve_and_generate_response: no_citation_response) do |client|
      retrieve_called = false
      client.define_singleton_method(:retrieve) do |params|
        retrieve_called = true
        @last_retrieve_params = params
        ::OpenStruct.new(retrieval_results: [ retrieved_result ])
      end

      result = BedrockRagService.new(account: @account).query(
        'torque del freno',
        entity_s3_uris:      [ 's3://bucket/manual.pdf' ],
        force_entity_filter: true,
        response_locale: :es
      )

      assert retrieve_called
      assert_empty result[:citations]
      assert_equal :procedure_application, result[:applicability_violation]
      assert_equal :value_code, result[:applicability_violation_basis]
      assert_includes result[:answer], "no está confirmada"
      assert_not_includes result[:answer], "25 Nm"
      assert_equal [ "Manual" ], result[:doc_refs].pluck("canonical_name")
    end
  end

  test 'unfiltered query with doc_refs but no inline citations calls Retrieve API for source_uri resolution' do
    KbDocument.create!(
      s3_key: "s3://bucket/manual.pdf",
      display_name: "Manual",
      aliases: [],
      account: @account
    )
    doc_refs_answer = "Answer.\n<DOC_REFS>[{\"source_uri\":\"s3://bucket/manual.pdf\",\"canonical_name\":\"Manual\",\"aliases\":[],\"doc_type\":\"manual\"}]</DOC_REFS>"
    no_citation_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: doc_refs_answer),
      citations: [],
      session_id: TEST_SESSION_ID
    )

    with_mock_bedrock_client(mock_retrieve_and_generate_response: no_citation_response) do |client|
      retrieve_called = false
      client.define_singleton_method(:retrieve) do |_params|
        retrieve_called = true
        ::OpenStruct.new(retrieval_results: [])
      end

      BedrockRagService.new(account: @account).query('What is the torque?')  # no entity_s3_uris

      assert retrieve_called, 'Retrieve API must be called when no entity filter is applied'
    end
  end

  test 'unfiltered query with blank-source doc_refs uses Retrieve fallback for observed chunks' do
    own_pin_uri!("s3://bucket/manual.pdf")
    doc_refs_answer = "Answer.\n<DOC_REFS>[{\"source_uri\":\"\",\"canonical_name\":\"Manual\",\"aliases\":[\"PDCM\"],\"doc_type\":\"manual\"}]</DOC_REFS>"
    no_citation_response = ::OpenStruct.new(
      output: ::OpenStruct.new(text: doc_refs_answer),
      citations: [],
      session_id: TEST_SESSION_ID
    )
    retrieved_result = ::OpenStruct.new(
      content: ::OpenStruct.new(text: "Relevant chunk text"),
      location: ::OpenStruct.new(
        s3_location: ::OpenStruct.new(uri: "s3://bucket/bulk_chunks/manual/chunk_1.txt")
      ),
      metadata: {
        "account_id" => @account.id.to_s,
        "original_source_uri" => "s3://bucket/manual.pdf",
        "canonical_name" => "Manual"
      },
      score: 0.9
    )

    with_mock_bedrock_client(mock_retrieve_and_generate_response: no_citation_response) do |client|
      retrieve_filter = nil
      client.define_singleton_method(:retrieve) do |params|
        retrieve_filter = params.dig(
          :retrieval_configuration,
          :vector_search_configuration,
          :filter
        )
        ::OpenStruct.new(retrieval_results: [ retrieved_result ])
      end

      result = BedrockRagService.new(account: @account).query("What is the torque?")

      assert_account_filter retrieve_filter
      assert_equal [ "Manual" ], result[:doc_refs].pluck("canonical_name")
      assert_equal 1, result[:retrieved_citations].size
      assert_equal "s3://bucket/manual.pdf",
                   result[:retrieved_citations].first.dig(:metadata, "original_source_uri")
    end
  end

  test 'query runtime clamps oversized custom retrieval and output budgets to contractual limits' do
    service = BedrockRagService.allocate
    config = {
      retrieval_configuration: {
        vector_search_configuration: { number_of_results: 999 }
      },
      generation_configuration: {
        inference_config: {
          text_inference_config: { max_tokens: 99_999 }
        }
      }
    }

    bounded = service.send(:enforce_query_contractual_limits, config)

    assert_equal ContractualLimits::QUERY[:max_top_k],
                 bounded.dig(:retrieval_configuration, :vector_search_configuration, :number_of_results)
    assert_equal ContractualLimits::QUERY[:max_output_tokens],
                 bounded.dig(:generation_configuration, :inference_config, :text_inference_config, :max_tokens)
    assert_equal 999,
                 config.dig(:retrieval_configuration, :vector_search_configuration, :number_of_results),
                 'the caller config must not be mutated'
  end

  # ===== Failure semantics (Gate B) =====

  test 'query renders the internal absence marker when answer leads with prose absence' do
    prose_absence = 'La documentación recuperada no contiene información sobre el torque de apriete de -PBCM -J26.'
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer(prose_absence)) do
      service = BedrockRagService.new(account: @account)
      result = nil
      with_known_generation_scope do
        result = service.query(
          '¿Cuál es el torque de apriete de -PBCM -J26?',
          response_locale: :es,
          equipment_identity: known_manual_identity
        )
      end
      assert_not_includes result[:answer], 'DATA_NOT_AVAILABLE'
      assert_includes result[:answer], I18n.t("rag.data_not_available", locale: :es)
    end
  end

  test 'query renders one user-facing absence phrase when a marker is already present' do
    already_marked = 'El par de apriete: DATA_NOT_AVAILABLE en la documentación recuperada.'
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer(already_marked)) do
      service = BedrockRagService.new(account: @account)
      result = nil
      with_known_generation_scope do
        result = service.query(
          '¿Cuál es el torque?',
          response_locale: :es,
          equipment_identity: known_manual_identity
        )
      end
      assert_not_includes result[:answer], "DATA_NOT_AVAILABLE"
      assert_equal 1, result[:answer].scan(I18n.t("rag.data_not_available", locale: :es)).size
    end
  end

  test 'query does not append marker to a grounded affirmative answer' do
    grounded = 'El número de plano del posicionamiento tipo 3 es 0471226, zona +CC, función =PS.'
    with_mock_bedrock_client(mock_retrieve_and_generate_response: cited_answer(grounded, body: grounded)) do
      service = BedrockRagService.new(account: @account)
      result = service.query('¿Cuál es el número de plano?', response_locale: :es)
      assert_not_includes result[:answer], 'DATA_NOT_AVAILABLE'
    end
  end
end
