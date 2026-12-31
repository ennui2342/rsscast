class Article < ApplicationRecord
  # candidate: may be selected, or is already in the queue.
  # set_aside: doesn't suit rsscast; left alone in FreshRSS.
  # left:      read or starred in FreshRSS by other means.
  # heard:     finished, skipped or removed on the phone.
  STATES = %w[candidate set_aside left heard].freeze
  CONSIDERED_FOR = 14.days
  MAX_FAILURES = 3

  belongs_to :source
  has_many :packages, dependent: :destroy
  has_one :queue_entry, dependent: :destroy

  validates :state, inclusion: { in: STATES }

  scope :candidates, -> { where(state: "candidate") }
  scope :queued, -> { where(id: QueueEntry.waiting.select(:article_id)) }

  # Finished or skipped, and not yet dealt with in FreshRSS. With them go copies of the same post
  # that were set aside as duplicates.
  def self.to_mark_read
    heard = where(state: "heard", in_freshrss: nil).to_a
    copies = where(state_reason: "duplicate", in_freshrss: nil).select { |copy| where(state: "heard", url: addresses(copy.url)).exists? }
    heard + copies
  end

  # A post's http and https addresses, since some feeds use both.
  def self.addresses(url) = %w[http https].map { |scheme| url.sub(/\Ahttps?/, scheme) }

  # What selection may choose from: everything in the queue, whose order can change, and
  # recent articles from sources still in use.
  def self.selectable
    queued.or(candidates.where(source_id: Source.enabled.select(:id), created_at: CONSIDERED_FOR.ago..))
  end

  def set_aside!(reason, detail = nil)
    update!(state: "set_aside", state_reason: reason, state_detail: detail)
  end

  def leave!(reason)
    transaction do
      update!(state: "left", state_reason: reason, state_detail: nil)
      queue_entry&.leave!(reason)
    end
  end

  # Final, whatever FreshRSS says. MarkReadJob marks it read there.
  def heard!(how)
    transaction do
      update!(state: "heard", state_reason: how, state_detail: nil)
      queue_entry&.leave!(how) if queue_entry&.waiting?
    end
  end

  # Marked unread or unstarred again.
  def return!
    transaction do
      update!(state: "candidate", state_reason: nil, state_detail: nil)
      queue_entry&.return!
    end
  end

  # One article going wrong costs that article, and not every night from then on.
  def voicing_failed!(reason)
    increment!(:failures)
    set_aside!("could_not_be_voiced", reason) if failures >= MAX_FAILURES && state == "candidate" && !queue_entry&.waiting?
  end
end
