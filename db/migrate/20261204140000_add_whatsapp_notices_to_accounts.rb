# frozen_string_literal: true

# Outbound WhatsApp notices for an account. The chat webhook stays unmounted.
# Contacts are E.164 numbers. Notices are one template per event name.
# Deliveries keep one send per case, event and number.
class AddWhatsappNoticesToAccounts < ActiveRecord::Migration[8.1]
  def change
    change_table :accounts, bulk: true do |t|
      t.jsonb :whatsapp_contacts, null: false, default: []
      t.jsonb :whatsapp_notices, null: false, default: {}
    end

    add_check_constraint :accounts, "jsonb_typeof(whatsapp_contacts) = 'array'",
      name: "chk_accounts_whatsapp_contacts_array"
    add_check_constraint :accounts, "jsonb_typeof(whatsapp_notices) = 'object'",
      name: "chk_accounts_whatsapp_notices_object"

    create_table :whatsapp_notice_deliveries do |t|
      t.references :account, null: false, foreign_key: true
      t.references :field_case, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :event, null: false
      t.string :recipient, null: false
      t.string :status, null: false, default: "pending"
      t.string :error
      t.timestamps
    end

    add_index :whatsapp_notice_deliveries, [ :field_case_id, :event, :recipient ],
      unique: true, name: "idx_whatsapp_notice_deliveries_once"

    add_check_constraint :whatsapp_notice_deliveries,
      "status IN ('pending', 'sent', 'failed')",
      name: "chk_whatsapp_notice_deliveries_status"
    add_check_constraint :whatsapp_notice_deliveries,
      "event ~ '^[a-z][a-z0-9_]{0,40}$'",
      name: "chk_whatsapp_notice_deliveries_event"
    add_check_constraint :whatsapp_notice_deliveries,
      "recipient ~ '^\\+[1-9][0-9]{7,14}$'",
      name: "chk_whatsapp_notice_deliveries_recipient"
  end
end
