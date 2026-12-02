# frozen_string_literal: true

# Tenant-facing usage dashboard. Shows LLM consumption estimates only — no shared
# infra metrics (Aurora, S3 bucket). See docs/DASHBOARD.md for scope and multi-tenant roadmap.
class DashboardController < ApplicationController
  include MetricsHelper

  before_action :authenticate_user!
  before_action :redirect_to_activity_dashboard_if_enabled, only: :index

  def index
    @current_metrics = current_metrics
    @monthly_totals = monthly_totals
    @chart_data = chart_data
    @kb_documents = KbDocument.where(account_id: current_account.id).order(created_at: :desc)
    @performance_metrics = performance_metrics
    @voice_usage = voice_usage
    @voice_user_labels = current_account.users.where(id: @voice_usage.dig(:monthly, :per_user).pluck(:user_id)).pluck(:id, :email).to_h
  end

  def metrics
    render json: {
      current: current_metrics,
      monthly: monthly_totals,
      voice: voice_usage,
      chart: chart_data,
      updated_at: Time.current.iso8601
    }
  end

  private

  # Real protection against an old bookmark/nav link landing on the
  # cost-in-USD dashboard once the query-volume page is live for the demo.
  # Flipping the ENV off restores this dashboard with zero deploy.
  def redirect_to_activity_dashboard_if_enabled
    redirect_to activity_path if ActivityDashboardFlag.enabled?
  end

  def chart_data
    DashboardCostChartService.new.call
  end

  def voice_usage
    today = Time.zone.today
    { today: VoiceUsageReport.call(range: today.all_day, account_id: current_account.id)[:total],
      monthly: VoiceUsageReport.call(range: today.in_time_zone.all_month, account_id: current_account.id) }
  end

  def performance_metrics
    today_chat = BedrockQuery.query.where(created_at: Date.current.all_day)

    {
      avg_latency: today_chat.average(:latency_ms)&.round(0) || 0,
      fastest_query: today_chat.minimum(:latency_ms) || 0,
      slowest_query: today_chat.maximum(:latency_ms) || 0,
      total_queries: today_chat.count
    }
  end
end
