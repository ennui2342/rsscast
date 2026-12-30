class HealthController < ApplicationController
  def ready
    failed = { database: -> { ApplicationRecord.connection.select_value("SELECT 1") },
               jobs: -> { SolidQueue::Job.connection.select_value("SELECT 1") },
               storage: -> { PackageStore.writable? } }.reject { |_, check| works?(check) }.keys
    render json: { ready: failed.empty?, failed: }, status: failed.empty? ? :ok : :service_unavailable
  end

  private

  def works?(check)
    check.call
  rescue ActiveRecord::ActiveRecordError
    false
  end
end
