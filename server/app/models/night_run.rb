class NightRun < ApplicationRecord
  # superseded: a later run started while this one was still marked as running, so it had died.
  STATUSES = %w[running finished failed superseded].freeze

  has_many :selections, dependent: :destroy
  has_many :packages, dependent: :restrict_with_error

  validates :status, inclusion: { in: STATUSES }

  def self.start!(worker_version:)
    transaction do
      where(status: "running").update_all(status: "superseded", finished_at: Time.current)
      create!(worker_version:)
    end
  end

  def self.finished_today?
    where(status: "finished", finished_at: Time.zone.now.beginning_of_day..).exists?
  end

  def running? = status == "running"

  def selection = selections.order(:id).last

  def finish!(status:, error: nil, skipped: [])
    transaction do
      update!(status:, error:, skipped:, finished_at: Time.current)
      skipped.each { |skip| Article.find_by(id: skip["article_id"])&.voicing_failed!(skip["reason"]) }
    end
  end
end
