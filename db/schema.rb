# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_04_140000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "accounts", force: :cascade do |t|
    t.string "slug", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "display_name", null: false
    t.boolean "branded", default: false, null: false
    t.string "certifier_name"
    t.string "certifier_minvu_role"
    t.string "certifier_logo_s3_key"
    t.string "certifier_logo_content_type"
    t.integer "certifier_logo_byte_size"
    t.string "certifier_logo_sha256"
    t.bigint "certifier_settings_user_id"
    t.boolean "danebo_controlled", default: false, null: false
    t.jsonb "whatsapp_contacts", default: [], null: false
    t.jsonb "whatsapp_notices", default: {}, null: false
    t.index [ "certifier_settings_user_id" ], name: "idx_accounts_certifier_settings_user"
    t.index [ "slug" ], name: "index_accounts_on_slug", unique: true
    t.check_constraint "jsonb_typeof(whatsapp_contacts) = 'array'::text", name: "chk_accounts_whatsapp_contacts_array"
    t.check_constraint "jsonb_typeof(whatsapp_notices) = 'object'::text", name: "chk_accounts_whatsapp_notices_object"
  end

  create_table "bedrock_daily_costs", force: :cascade do |t|
    t.date "utc_date", null: false
    t.string "model_id", null: false
    t.integer "invocation_count", default: 0, null: false
    t.bigint "input_tokens", default: 0, null: false
    t.bigint "output_tokens", default: 0, null: false
    t.bigint "cache_read_tokens", default: 0, null: false
    t.bigint "cache_write_tokens", default: 0, null: false
    t.decimal "cost_usd", precision: 20, scale: 6, default: "0.0", null: false
    t.datetime "reconciled_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "utc_date", "model_id" ], name: "index_bedrock_daily_costs_on_utc_date_and_model_id", unique: true
    t.index [ "utc_date" ], name: "index_bedrock_daily_costs_on_utc_date"
  end

  create_table "bedrock_queries", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "input_tokens"
    t.integer "latency_ms"
    t.string "model_id"
    t.integer "output_tokens"
    t.datetime "updated_at", null: false
    t.text "user_query"
    t.string "source", default: "query", null: false
    t.integer "cache_read_tokens"
    t.integer "cache_creation_tokens"
    t.string "route"
    t.integer "attempt"
    t.integer "max_tokens"
    t.string "stop_reason"
    t.string "correlation_id"
    t.string "token_source"
    t.bigint "account_id"
    t.bigint "user_id"
    t.bigint "conversation_session_id"
    t.index [ "account_id", "user_id", "created_at" ], name: "index_bedrock_queries_on_account_id_and_user_id_and_created_at"
    t.index [ "correlation_id" ], name: "index_bedrock_queries_on_correlation_id"
    t.index [ "source", "created_at" ], name: "index_bedrock_queries_on_source_and_created_at"
  end

  create_table "bulk_upload_assets", force: :cascade do |t|
    t.bigint "bulk_upload_id", null: false
    t.bigint "kb_document_id"
    t.string "custom_id", null: false
    t.string "sha256", null: false
    t.string "s3_key"
    t.string "chunks_s3_prefix"
    t.string "filename", null: false
    t.string "content_type"
    t.string "status", default: "pending", null: false
    t.string "canonical_name"
    t.jsonb "aliases", default: [], null: false
    t.integer "chunks_count"
    t.integer "claude_input_tokens"
    t.integer "claude_output_tokens"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "batch_custom_ids", default: [], null: false
    t.string "ingestion_path"
    t.boolean "office_origin", default: false, null: false
    t.string "ingestion_contract_version"
    t.jsonb "dropped_field_records", default: [], null: false
    t.index [ "bulk_upload_id", "custom_id" ], name: "index_bulk_upload_assets_on_bulk_upload_id_and_custom_id"
    t.index [ "bulk_upload_id" ], name: "index_bulk_upload_assets_on_bulk_upload_id"
    t.index [ "custom_id" ], name: "index_bulk_upload_assets_on_custom_id", unique: true
    t.index [ "kb_document_id" ], name: "index_bulk_upload_assets_on_kb_document_id"
    t.index [ "status" ], name: "index_bulk_upload_assets_on_status"
  end

  create_table "bulk_uploads", force: :cascade do |t|
    t.bigint "user_id"
    t.string "status", default: "pending", null: false
    t.string "claude_batch_id"
    t.string "sha256", null: false
    t.string "original_filename", null: false
    t.integer "asset_count", default: 0, null: false
    t.string "bedrock_ingestion_job_id"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "claude_batch_ids", default: [], null: false
    t.index [ "sha256" ], name: "index_bulk_uploads_on_sha256", unique: true
    t.index [ "status" ], name: "index_bulk_uploads_on_status"
    t.index [ "user_id" ], name: "index_bulk_uploads_on_user_id"
  end

  create_table "certification_reports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "status", default: "en_progreso", null: false
    t.string "building_name", null: false
    t.string "commune"
    t.string "street"
    t.string "street_number"
    t.string "property_use"
    t.date "municipal_reception_date"
    t.string "internal_number"
    t.date "inspection_date"
    t.string "maintenance_company"
    t.string "maintenance_technician"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "inspector_name"
    t.date "report_date"
    t.string "normative_reference"
    t.string "result"
    t.text "result_note"
    t.index [ "account_id", "user_id", "created_at" ], name: "idx_certification_reports_account_user_recent"
    t.index [ "account_id" ], name: "index_certification_reports_on_account_id"
  end

  create_table "conversation_sessions", force: :cascade do |t|
    t.string "identifier", null: false
    t.string "channel", default: "web", null: false
    t.bigint "user_id"
    t.jsonb "active_entities", default: {}, null: false
    t.jsonb "conversation_history", default: [], null: false
    t.jsonb "current_procedure", default: {}, null: false
    t.string "session_status", default: "active", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "account_id", null: false
    t.jsonb "active_episode", default: {}, null: false
    t.jsonb "document_focus", default: [], null: false
    t.jsonb "case_evidence", default: {}, null: false
    t.index [ "account_id", "identifier", "channel" ], name: "idx_conversation_sessions_account_id_channel", unique: true
    t.index [ "account_id" ], name: "index_conversation_sessions_on_account_id"
    t.index [ "active_entities" ], name: "index_conversation_sessions_on_active_entities", using: :gin
    t.index [ "conversation_history" ], name: "index_conversation_sessions_on_conversation_history", using: :gin
    t.index [ "expires_at" ], name: "index_conversation_sessions_on_expires_at"
    t.index [ "user_id" ], name: "index_conversation_sessions_on_user_id"
  end

  create_table "cost_metrics", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.text "metadata", default: "{}"
    t.integer "metric_type", null: false
    t.datetime "updated_at", null: false
    t.decimal "value", precision: 20, scale: 6, null: false
    t.index [ "date", "metric_type" ], name: "index_cost_metrics_on_date_and_metric_type", unique: true
    t.index [ "date" ], name: "index_cost_metrics_on_date"
  end

  create_table "field_cases", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "creation_key"
    t.string "episode_id", null: false
    t.string "mode", default: "resumable", null: false
    t.string "title", limit: 300
    t.datetime "opened_at", null: false
    t.datetime "last_activity_at", null: false
    t.integer "schema_version", default: 1, null: false
    t.integer "state_revision", default: 0, null: false
    t.integer "last_sequence", default: 0, null: false
    t.jsonb "technical_state", default: {}, null: false
    t.jsonb "document_focus", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "account_id", "user_id", "creation_key" ], name: "idx_field_cases_creation_key", unique: true, where: "(creation_key IS NOT NULL)"
    t.index [ "account_id", "user_id", "episode_id" ], name: "idx_field_cases_episode", unique: true
    t.index [ "account_id", "user_id", "last_activity_at", "id" ], name: "idx_field_cases_list", order: { last_activity_at: :desc, id: :desc }
    t.index [ "account_id" ], name: "index_field_cases_on_account_id"
    t.index [ "user_id" ], name: "index_field_cases_on_user_id"
    t.check_constraint "creation_key IS NULL OR creation_key::text ~ '^[A-Za-z0-9_-]{1,64}$'::text", name: "chk_field_cases_creation_key"
    t.check_constraint "episode_id::text ~ '^ep_[0-9a-f]{16}$'::text", name: "chk_field_cases_episode_id"
    t.check_constraint "jsonb_typeof(document_focus) = 'array'::text", name: "chk_field_cases_focus_array"
    t.check_constraint "jsonb_typeof(technical_state) = 'object'::text", name: "chk_field_cases_state_object"
    t.check_constraint "last_sequence >= 0", name: "chk_field_cases_last_sequence"
    t.check_constraint "mode::text = ANY (ARRAY['resumable'::character varying, 'read_only'::character varying]::text[])", name: "chk_field_cases_mode"
    t.check_constraint "schema_version >= 1", name: "chk_field_cases_schema_version"
    t.check_constraint "state_revision >= 0", name: "chk_field_cases_state_revision"
  end

  create_table "field_companion_traces", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.bigint "conversation_session_id"
    t.string "episode_id"
    t.string "correlation_id"
    t.string "request_id"
    t.string "job_id"
    t.integer "attempt"
    t.string "kind", null: false
    t.string "provenance", default: "observed", null: false
    t.string "idempotency_key", null: false
    t.string "content_sha256"
    t.string "deployed_version"
    t.datetime "occurred_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "account_id", "occurred_at" ], name: "index_field_companion_traces_on_account_id_and_occurred_at"
    t.index [ "conversation_session_id", "occurred_at" ], name: "idx_field_companion_traces_on_session_and_occurred_at"
    t.index [ "correlation_id" ], name: "index_field_companion_traces_on_correlation_id"
    t.index [ "idempotency_key" ], name: "index_field_companion_traces_on_idempotency_key", unique: true
  end

  create_table "field_photos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.bigint "conversation_session_id"
    t.string "sha256", null: false
    t.string "s3_key_original", null: false
    t.string "content_type", null: false
    t.integer "byte_size", null: false
    t.binary "thumbnail_data"
    t.string "thumbnail_content_type"
    t.integer "thumbnail_width"
    t.integer "thumbnail_height"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "visual_observation"
    t.string "storage_scope", default: "", null: false
    t.index [ "account_id", "sha256", "storage_scope" ], name: "index_field_photos_on_account_id_and_sha256_and_storage_scope", unique: true
    t.index [ "account_id" ], name: "index_field_photos_on_account_id"
    t.index [ "created_at" ], name: "index_field_photos_on_created_at"
  end

  create_table "field_turns", force: :cascade do |t|
    t.bigint "field_case_id", null: false
    t.integer "sequence", null: false
    t.string "client_submission_id", null: false
    t.string "input_digest", null: false
    t.string "correlation_id", null: false
    t.string "kind", null: false
    t.text "message", default: "", null: false
    t.bigint "field_photo_id"
    t.jsonb "attachment", default: {}, null: false
    t.string "locale"
    t.string "status", null: false
    t.string "phase", null: false
    t.integer "attempt", default: 1, null: false
    t.string "execution_token", null: false
    t.datetime "lease_expires_at"
    t.integer "base_state_revision", null: false
    t.integer "result_state_revision"
    t.jsonb "response"
    t.text "prompt_reply"
    t.jsonb "checkpoint"
    t.string "failure_stage"
    t.string "failure_code"
    t.datetime "admitted_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "correlation_id" ], name: "idx_field_turns_correlation", unique: true
    t.index [ "field_case_id", "client_submission_id" ], name: "idx_field_turns_case_submission", unique: true
    t.index [ "field_case_id", "sequence" ], name: "idx_field_turns_case_sequence", unique: true
    t.index [ "field_case_id" ], name: "idx_field_turns_one_pending", unique: true, where: "((status)::text = 'pending'::text)"
    t.index [ "field_photo_id" ], name: "index_field_turns_on_field_photo_id"
    t.index [ "lease_expires_at" ], name: "idx_field_turns_pending_lease", where: "((status)::text = 'pending'::text)"
    t.check_constraint "attempt > 0", name: "chk_field_turns_attempt"
    t.check_constraint "base_state_revision >= 0", name: "chk_field_turns_base_revision"
    t.check_constraint "char_length(message) <= 8000", name: "chk_field_turns_message_cap"
    t.check_constraint "checkpoint IS NULL OR jsonb_typeof(checkpoint) = 'object'::text", name: "chk_field_turns_checkpoint"
    t.check_constraint "client_submission_id::text ~ '^[A-Za-z0-9_-]{1,64}$'::text", name: "chk_field_turns_submission_id"
    t.check_constraint "correlation_id::text ~ '^(query|photo):[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'::text", name: "chk_field_turns_correlation"
    t.check_constraint "execution_token::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'::text", name: "chk_field_turns_token"
    t.check_constraint "failure_code IS NULL OR failure_code::text ~ '^[a-z][a-z0-9_]{0,39}$'::text", name: "chk_field_turns_failure_code"
    t.check_constraint "failure_stage IS NULL OR failure_stage::text ~ '^[a-z][a-z0-9_]{0,39}$'::text", name: "chk_field_turns_failure_stage"
    t.check_constraint "input_digest::text ~ '^[0-9a-f]{64}$'::text", name: "chk_field_turns_digest"
    t.check_constraint "jsonb_typeof(attachment) = 'object'::text", name: "chk_field_turns_attachment"
    t.check_constraint "kind::text = ANY (ARRAY['text'::character varying, 'photo'::character varying]::text[])", name: "chk_field_turns_kind"
    t.check_constraint "locale IS NULL OR char_length(locale::text) <= 16", name: "chk_field_turns_locale"
    t.check_constraint "phase::text = ANY (ARRAY['queued'::character varying, 'interpreting'::character varying, 'vision'::character varying, 'technical'::character varying, 'published'::character varying, 'failed'::character varying, 'imported'::character varying]::text[])", name: "chk_field_turns_phase"
    t.check_constraint "prompt_reply IS NULL OR char_length(prompt_reply) <= 16000", name: "chk_field_turns_prompt_reply"
    t.check_constraint "response IS NULL OR jsonb_typeof(response) = 'object'::text", name: "chk_field_turns_response_object"
    t.check_constraint "result_state_revision IS NULL OR result_state_revision > base_state_revision", name: "chk_field_turns_result_revision"
    t.check_constraint "sequence > 0", name: "chk_field_turns_sequence"
    t.check_constraint "status::text <> 'completed'::text OR response IS NOT NULL AND COALESCE(char_length(response ->> 'published_text'::text), 0) > 0", name: "chk_field_turns_completed_response"
    t.check_constraint "status::text <> 'failed'::text OR failure_code IS NOT NULL", name: "chk_field_turns_failed_code"
    t.check_constraint "status::text <> 'pending'::text OR response IS NULL AND completed_at IS NULL AND failure_code IS NULL", name: "chk_field_turns_pending_open"
    t.check_constraint "status::text = 'pending'::text OR completed_at IS NOT NULL", name: "chk_field_turns_terminal_time"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'completed'::character varying, 'failed'::character varying, 'historical_partial'::character varying]::text[])", name: "chk_field_turns_status"
  end

  create_table "inspection_findings", force: :cascade do |t|
    t.bigint "certification_report_id", null: false
    t.bigint "account_id", null: false
    t.text "body", null: false
    t.string "location"
    t.bigint "field_photo_id"
    t.integer "position", default: 0, null: false
    t.integer "inspection_item"
    t.string "nch2840_box"
    t.string "norm_point"
    t.string "severity"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "voice_dictation_id"
    t.bigint "report_equipment_id"
    t.index [ "account_id" ], name: "index_inspection_findings_on_account_id"
    t.index [ "certification_report_id", "position" ], name: "idx_inspection_findings_report_position"
    t.index [ "field_photo_id" ], name: "index_inspection_findings_on_field_photo_id"
    t.index [ "report_equipment_id" ], name: "idx_inspection_findings_report_equipment"
    t.index [ "voice_dictation_id" ], name: "idx_inspection_findings_voice_dictation", unique: true
  end

  create_table "kb_document_thumbnails", force: :cascade do |t|
    t.bigint "kb_document_id", null: false
    t.binary "data", null: false
    t.string "content_type", default: "image/jpeg", null: false
    t.integer "width"
    t.integer "height"
    t.integer "byte_size"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "kb_document_id" ], name: "index_kb_document_thumbnails_on_kb_document_id", unique: true
  end

  create_table "kb_documents", force: :cascade do |t|
    t.string "s3_key", null: false
    t.string "display_name"
    t.jsonb "aliases", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "size_bytes"
    t.bigint "account_id", null: false
    t.uuid "document_uid", null: false
    t.string "knowledge_scope", default: "tenant_private", null: false
    t.index "lower((aliases)::text) gin_trgm_ops", name: "idx_kb_documents_aliases_text_trgm", using: :gin
    t.index "lower((display_name)::text) gin_trgm_ops", name: "idx_kb_documents_display_name_trgm", using: :gin
    t.index [ "account_id", "document_uid" ], name: "idx_kb_documents_account_document_uid", unique: true
    t.index [ "account_id", "s3_key" ], name: "idx_kb_documents_account_s3_key", unique: true
    t.index [ "account_id" ], name: "index_kb_documents_on_account_id"
    t.index [ "document_uid" ], name: "idx_kb_documents_document_uid"
    t.index [ "id" ], name: "idx_kb_documents_danebo_general", where: "((knowledge_scope)::text = 'danebo_general'::text)"
    t.index [ "s3_key" ], name: "idx_kb_documents_s3_key"
    t.check_constraint "knowledge_scope::text = ANY (ARRAY['tenant_private'::character varying, 'danebo_general'::character varying]::text[])", name: "chk_kb_documents_knowledge_scope"
  end

  create_table "knowledge_scope_changes", force: :cascade do |t|
    t.bigint "kb_document_id", null: false
    t.string "from_scope", null: false
    t.string "to_scope", null: false
    t.string "actor", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.index [ "kb_document_id" ], name: "index_knowledge_scope_changes_on_kb_document_id"
    t.check_constraint "from_scope::text = ANY (ARRAY['tenant_private'::character varying, 'danebo_general'::character varying]::text[])", name: "chk_knowledge_scope_changes_from_scope"
    t.check_constraint "to_scope::text = ANY (ARRAY['tenant_private'::character varying, 'danebo_general'::character varying]::text[])", name: "chk_knowledge_scope_changes_to_scope"
  end

  create_table "pilot_events", force: :cascade do |t|
    t.string "event", null: false
    t.string "correlation_id"
    t.bigint "account_id"
    t.bigint "user_id"
    t.bigint "conversation_session_id"
    t.datetime "occurred_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "correlation_id" ], name: "index_pilot_events_on_correlation_id"
    t.index [ "event", "occurred_at" ], name: "index_pilot_events_on_event_and_occurred_at"
    t.index [ "occurred_at" ], name: "index_pilot_events_on_occurred_at"
  end

  create_table "report_equipments", force: :cascade do |t|
    t.bigint "certification_report_id", null: false
    t.bigint "account_id", null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.string "machine_room"
    t.string "drive_type"
    t.string "door_type"
    t.integer "boardings_count"
    t.integer "landings_count"
    t.string "traction_cables"
    t.decimal "speed_mps", precision: 6, scale: 3
    t.integer "rated_load_kg"
    t.integer "capacity_persons"
    t.date "last_maintenance_date"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "account_id" ], name: "index_report_equipments_on_account_id"
    t.index [ "certification_report_id", "position" ], name: "idx_report_equipments_report_position"
  end

  create_table "technician_documents", force: :cascade do |t|
    t.string "identifier", null: false
    t.string "channel", default: "web", null: false
    t.string "canonical_name", null: false
    t.jsonb "aliases", default: [], null: false
    t.string "wa_filename"
    t.string "source_uri"
    t.string "doc_type"
    t.integer "interaction_count", default: 1, null: false
    t.datetime "last_used_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "first_answer_summary"
    t.bigint "account_id", null: false
    t.index "account_id, lower((canonical_name)::text)", name: "idx_tech_docs_account_canonical_icase", unique: true
    t.index [ "last_used_at" ], name: "idx_tech_docs_recent_global"
    t.index [ "source_uri" ], name: "idx_tech_docs_source_uri", where: "((source_uri IS NOT NULL) AND ((source_uri)::text <> ''::text))"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.datetime "updated_at", null: false
    t.bigint "account_id", null: false
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at"
    t.datetime "last_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.index [ "account_id" ], name: "index_users_on_account_id"
    t.index [ "email" ], name: "index_users_on_email", unique: true
    t.index [ "reset_password_token" ], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "voice_dictations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "certification_report_id"
    t.string "s3_key_audio"
    t.string "sha256", null: false
    t.string "content_type", null: false
    t.integer "byte_size"
    t.integer "duration_seconds"
    t.string "provider"
    t.string "status", default: "pending", null: false
    t.text "transcript_raw"
    t.text "transcript_edited"
    t.datetime "confirmed_at"
    t.decimal "cost_estimate_usd", precision: 10, scale: 6
    t.string "transcription_claim_id"
    t.datetime "transcribing_since"
    t.datetime "audio_purged_at"
    t.string "failure_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "account_id", "certification_report_id", "sha256" ], name: "idx_voice_dictations_account_report_sha", unique: true, nulls_not_distinct: true
    t.index [ "account_id" ], name: "index_voice_dictations_on_account_id"
    t.index [ "certification_report_id", "status" ], name: "idx_voice_dictations_report_status"
    t.index [ "status", "created_at" ], name: "idx_voice_dictations_status_created"
    t.index [ "user_id" ], name: "index_voice_dictations_on_user_id"
  end

  create_table "web_manual_batches", force: :cascade do |t|
    t.string "s3_key", null: false
    t.string "filename", null: false
    t.string "sha256", null: false
    t.string "content_type", default: "application/pdf", null: false
    t.string "ingestion_contract_version", null: false
    t.string "claude_batch_id"
    t.string "status", default: "pending", null: false
    t.jsonb "page_customs", default: {}, null: false
    t.jsonb "kept_pages", default: [], null: false
    t.integer "total_pages"
    t.bigint "kb_document_id"
    t.bigint "conv_session_id"
    t.string "locale"
    t.string "canonical_name"
    t.jsonb "aliases", default: [], null: false
    t.integer "chunks_count"
    t.string "chunks_s3_prefix"
    t.text "error_message"
    t.datetime "submitted_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "urgent_status"
    t.jsonb "urgent_pages", default: [], null: false
    t.string "urgent_chunks_s3_prefix"
    t.text "urgent_error_message"
    t.datetime "urgent_started_at"
    t.datetime "urgent_completed_at"
    t.bigint "account_id", null: false
    t.jsonb "claude_batch_ids", default: [], null: false
    t.jsonb "page_topology_edges", default: {}, null: false
    t.index [ "account_id", "sha256", "s3_key", "ingestion_contract_version" ], name: "idx_web_manual_batches_account_contract", unique: true
    t.index [ "account_id" ], name: "index_web_manual_batches_on_account_id"
    t.index [ "claude_batch_id" ], name: "index_web_manual_batches_on_claude_batch_id", unique: true
    t.index [ "conv_session_id" ], name: "index_web_manual_batches_on_conv_session_id"
    t.index [ "kb_document_id" ], name: "index_web_manual_batches_on_kb_document_id"
    t.index [ "status" ], name: "index_web_manual_batches_on_status"
    t.index [ "urgent_status" ], name: "index_web_manual_batches_on_urgent_status"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'submitting'::character varying, 'submitted'::character varying, 'submission_unknown'::character varying, 'in_progress'::character varying, 'parsing'::character varying, 'parsed'::character varying, 'syncing'::character varying, 'complete'::character varying, 'failed'::character varying]::text[])", name: "chk_web_manual_batches_status"
  end

  create_table "whatsapp_cache_hits", force: :cascade do |t|
    t.string "recipient", null: false
    t.string "route", null: false
    t.integer "tokens_saved_estimate"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "recipient", "created_at" ], name: "index_whatsapp_cache_hits_on_recipient_and_created_at"
    t.index [ "route", "created_at" ], name: "index_whatsapp_cache_hits_on_route_and_created_at"
  end

  create_table "whatsapp_notice_deliveries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "field_case_id", null: false
    t.string "event", null: false
    t.string "recipient", null: false
    t.string "status", default: "pending", null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index [ "account_id" ], name: "index_whatsapp_notice_deliveries_on_account_id"
    t.index [ "field_case_id", "event", "recipient" ], name: "idx_whatsapp_notice_deliveries_once", unique: true
    t.check_constraint "event::text ~ '^[a-z][a-z0-9_]{0,40}$'::text", name: "chk_whatsapp_notice_deliveries_event"
    t.check_constraint "recipient::text ~ '^\\+[1-9][0-9]{7,14}$'::text", name: "chk_whatsapp_notice_deliveries_recipient"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'sent'::character varying, 'failed'::character varying]::text[])", name: "chk_whatsapp_notice_deliveries_status"
  end

  add_foreign_key "accounts", "users", column: "certifier_settings_user_id", on_delete: :nullify
  add_foreign_key "certification_reports", "accounts"
  add_foreign_key "field_cases", "accounts"
  add_foreign_key "field_cases", "users"
  add_foreign_key "field_photos", "accounts"
  add_foreign_key "field_turns", "field_cases", on_delete: :cascade
  add_foreign_key "field_turns", "field_photos", on_delete: :nullify
  add_foreign_key "inspection_findings", "accounts"
  add_foreign_key "inspection_findings", "certification_reports"
  add_foreign_key "inspection_findings", "field_photos"
  add_foreign_key "inspection_findings", "report_equipments"
  add_foreign_key "inspection_findings", "voice_dictations"
  add_foreign_key "knowledge_scope_changes", "kb_documents"
  add_foreign_key "report_equipments", "accounts"
  add_foreign_key "report_equipments", "certification_reports"
  add_foreign_key "technician_documents", "accounts", name: "fk_td_account"
  add_foreign_key "voice_dictations", "accounts"
  add_foreign_key "voice_dictations", "certification_reports"
  add_foreign_key "whatsapp_notice_deliveries", "accounts"
  add_foreign_key "whatsapp_notice_deliveries", "field_cases", on_delete: :cascade
end
