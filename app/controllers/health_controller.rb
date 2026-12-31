require "sidekiq/api"

class HealthController < ApplicationController
  def live
    render json: { status: "ok" }, status: :ok
  end

  def ready
    checks = { database: database_ready?, redis: redis_ready? }

    if checks.values.all?
      render json: { status: "ok", checks: checks }, status: :ok
    else
      render json: { status: "unavailable", checks: checks }, status: :service_unavailable
    end
  end

  # Separate from `ready`: without Sidekiq the API still serves requests, but
  # unanswered orders stop being cancelled, so an external monitor watches it.
  def jobs
    if jobs_running?
      render json: { status: "ok" }, status: :ok
    else
      render json: { status: "unavailable" }, status: :service_unavailable
    end
  end

  private

  def jobs_running?
    Sidekiq::ProcessSet.new.any?
  rescue StandardError
    false
  end

  def database_ready?
    ActiveRecord::Base.connection.select_value("SELECT 1") == 1
  rescue StandardError
    false
  end

  def redis_ready?
    Sidekiq.redis(&:ping) == "PONG"
  rescue StandardError
    false
  end
end
