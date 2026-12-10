# frozen_string_literal: true

# Create and read a technician's cases. Chat submissions enter via RagController.
class FieldCasesController < ApplicationController
  include AuthenticationConcern

  before_action :private_history
  include FieldCaseHistoryGuard

  def index
    render_result FieldCases::Read.list(
      account: current_account,
      user: current_user,
      cursor: params[:cursor],
      limit: params[:limit]
    )
  end

  def show
    render_result FieldCases::Read.fetch(
      account: current_account,
      user: current_user,
      field_case_id: params[:id],
      after_sequence: params[:after_sequence],
      limit: params[:limit]
    )
  end

  def report
    result = FieldCases::TechnicalReport.call(
      account: current_account, user: current_user, field_case_id: params[:id]
    )
    return render_result(result) unless result.ok?

    send_data result.payload.fetch("bytes"),
      filename: result.payload.fetch("filename"),
      type: "application/pdf",
      disposition: "attachment"
  end

  def turn
    render_result FieldCases::Read.turn(
      account: current_account,
      user: current_user,
      field_case_id: params[:id],
      turn_id: params[:turn_id]
    )
  end

  def submission
    render_result FieldCases::Read.new(account: current_account, user: current_user).submission(
      field_case_id: params[:field_case_id], creation_key: params[:creation_key],
      client_submission_id: params[:client_submission_id]
    )
  end

  def transcribe
    result = FieldCases::Transcribe.call(
      account: current_account, user: current_user, field_case_id: params[:field_case_id],
      audio: params[:audio], duration_ms: params[:duration_ms]
    )
    case result.status
    when :unavailable
      render json: { "error" => result.error }, status: :service_unavailable
    when :provider_error
      render json: { "error" => result.error }, status: :bad_gateway
    else
      render_result(result)
    end
  end

  def voice_playback
    result = FieldCases::Read.turn(account: current_account, user: current_user, field_case_id: params[:id], turn_id: params[:turn_id])
    return render_result(result) unless result.ok?

    saved = FieldCases::VoicePlayback.record(result.turn,
      id: params[:playback_id], trigger: params[:trigger], status: params[:status])
    head(saved ? :no_content : :unprocessable_entity)
  end

  def retry_photo
    result = FieldCases::PhotoTurn.retry(
      account: current_account, user: current_user, field_case_id: params[:id], turn_id: params[:turn_id]
    )
    if result.ok? || result.lost?
      render json: { turn: FieldCases::Presenter.turn_hash(result.turn) }
    else
      render_result(result)
    end
  end

  def create
    if params.key?(:document_focus) || params.key?(:pins)
      return render json: { "error" => "pins_not_accepted" }, status: :unprocessable_entity
    end

    result = FieldCases::Create.call(
      account: current_account,
      user: current_user,
      creation_key: params[:creation_key]
    )
    render_result result, success: result.created? ? :created : :ok
  end

  def clear_document_focus
    result = FieldCases::Pins.call(
      account: current_account, user: current_user, field_case_id: params[:id], pins: []
    )
    return render_result(result) unless result.ok?

    render json: { focus_ids: result.field_case.document_focus.pluck("kb_document_id") }
  end

  private

  def private_history
    response.set_header("Cache-Control", "private, no-store")
  end

  def render_result(result, success: :ok)
    return head :not_found if result.disabled? || result.not_found?
    return render json: { "error" => result.error.to_s }, status: :unprocessable_entity if result.invalid?
    return render json: { "error" => result.error.to_s }, status: :conflict if result.conflict? || result.lost?

    render json: result.payload, status: success
  end
end
