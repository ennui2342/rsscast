# One hourly fetch from FreshRSS.
class Collection < ApplicationRecord
  ALERT_AFTER = 3
  STALE_AFTER = 3.hours

  def self.last_success_at = where(succeeded: true).maximum(:finished_at)

  def self.failing?
    recent = order(id: :desc).limit(ALERT_AFTER).pluck(:succeeded)
    recent.size == ALERT_AFTER && recent.none?
  end
end
