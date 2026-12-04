# frozen_string_literal: true

require "test_helper"

class AccountNoticeContactsTest < ActiveSupport::TestCase
  setup { @account = accounts(:legacy) }

  test "keeps up to five numbers and drops blanks and duplicates" do
    @account.whatsapp_contacts = "+56911111111\n\n+56911111111, +56922222222"
    assert @account.valid?, @account.errors.full_messages
    assert_equal [ "+56911111111", "+56922222222" ], @account.whatsapp_contacts
  end

  test "rejects a sixth number and a number without the plus prefix" do
    @account.whatsapp_contacts = (1..6).map { |digit| "+5691111111#{digit}" }
    assert_not @account.valid?

    @account.whatsapp_contacts = [ "56911111111" ]
    assert_not @account.valid?
  end

  test "rejects an enabled notice with a blank body" do
    @account.whatsapp_notices = { "case_opened" => { "enabled" => true, "body" => "  " } }
    assert_not @account.valid?
    assert_includes @account.errors.full_messages.join, "Escribe el texto"
  end
end
