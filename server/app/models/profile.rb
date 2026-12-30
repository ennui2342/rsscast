# What the listener is interested in, in their own words.
class Profile < ApplicationRecord
  validates :body, presence: true

  def self.current = order(:id).last
end
