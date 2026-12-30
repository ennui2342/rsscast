# A FreshRSS category or feed rsscast has been given. Nothing outside these is ever fetched.
class Source < ApplicationRecord
  has_many :articles, dependent: :restrict_with_error

  validates :kind, inclusion: { in: %w[category feed] }
  validates :name, presence: true, uniqueness: { scope: :kind }
  validates :brief, presence: true
  validates :min_words, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :enabled, -> { where(enabled: true) }

  # The feeds this covers, from FreshRSS's subscription list. A feed is named by its address
  # or its FreshRSS id ("feed/12").
  def covers(subscriptions)
    subscriptions.select do |feed|
      kind == "category" ? feed.category == name : [ feed.id, feed.url ].include?(name)
    end
  end

  def stream(feeds)
    kind == "category" ? "user/-/label/#{name}" : feeds.first.id
  end
end
