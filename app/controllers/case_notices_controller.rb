# frozen_string_literal: true

# Any signed-in user of the host account can edit that account's notice numbers and text.
class CaseNoticesController < ApplicationController
  before_action :authenticate_user!

  def show
    @account = current_account
    assign_form(opening_notice(@account))
  end

  def update
    @account = current_account
    current = opening_notice(@account)
    current["enabled"] = ActiveModel::Type::Boolean.new.cast(notice_params[:enabled])
    current["body"] = notice_params[:body].to_s
    notices = @account.whatsapp_notices.deep_dup
    notices = {} unless notices.is_a?(Hash)
    notices["case_opened"] = current
    @account.whatsapp_contacts = notice_params[:contacts]
    @account.whatsapp_notices = notices
    if @account.save
      redirect_to case_notice_path, notice: t("case_notices.saved")
    else
      assign_form(current, contacts: notice_params[:contacts].to_s)
      render :show, status: :unprocessable_entity
    end
  end

  private

  def notice_params
    params.fetch(:case_notice, {}).permit(:enabled, :body, :contacts)
  end

  def opening_notice(account)
    entry = account.whatsapp_notices["case_opened"]
    entry = {} unless entry.is_a?(Hash)
    entry.deep_dup
  end

  def assign_form(notice, contacts: nil)
    @enabled = notice["enabled"] == true
    @body = notice["body"].presence || FieldCases::WhatsappNotice::OPENING_BODY
    @contacts = contacts.nil? ? @account.whatsapp_contacts.join("\n") : contacts
  end
end
