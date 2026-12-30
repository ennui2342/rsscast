class QueueEntry < ApplicationRecord
  belongs_to :article
  # None once its files have been pruned, which only happens after it has left.
  belongs_to :package, optional: true

  scope :waiting, -> { where(left_at: nil) }
  scope :in_order, -> { order(Arel.sql("rank ASC NULLS LAST"), :created_at, :id) }

  def self.depth = waiting.joins(:package).sum("packages.duration_ms").to_i.fdiv(1000).seconds
  def self.target = Rails.configuration.x.daily_audio * Rails.configuration.x.queue_days

  def waiting? = left_at.nil?

  def leave!(reason) = update!(left_at: Time.current, left_reason: reason)

  # With its files pruned there's nothing to come back to: it's then an ordinary candidate.
  def return! = package ? update!(left_at: nil, left_reason: nil) : destroy!
end
