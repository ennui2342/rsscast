# Something that happened on the phone. It makes up the id, so sending an event twice is harmless.
class ListeningEvent < ApplicationRecord
  class Invalid < StandardError; end

  # removed: taken out of the queue by hand, which says nothing about taste.
  KINDS = %w[finished skipped removed].freeze
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  MAX = 1_000

  belongs_to :article

  # `events` is a list of {id, kind, package_id, at, position_ms}. Any mistake rejects all of it.
  # Returns the ids of those whose package is no longer known, which the phone can forget.
  def self.record!(events)
    raise Invalid, "events must be a list of up to #{MAX}" unless events.is_a?(Array) && events.size <= MAX
    events.each_with_index do |event, i|
      mistake = mistake_in(event)
      raise Invalid, "event #{i}: #{mistake}" if mistake
    end

    transaction do
      packages = Package.where(id: events.pluck("package_id")).includes(:article).index_by(&:id)
      known, unknown = events.partition { |event| packages.key?(event["package_id"].downcase) }
      known.sort_by { |event| Time.iso8601(event["at"]) }.each { |event| record(event, packages[event["package_id"].downcase]) }
      unknown.pluck("id")
    end
  end

  def self.record(event, package)
    new = insert({ id: event["id"], kind: event["kind"], article_id: package.article_id, package_id: package.id,
      position_ms: event["position_ms"], happened_at: Time.iso8601(event["at"]) }, unique_by: :id)
    package.article.heard!(event["kind"]) if new.any?
  end

  def self.mistake_in(event)
    return "not an object" unless event.is_a?(Hash)
    if !uuid?(event["id"]) then "id must be a UUID"
    elsif !uuid?(event["package_id"]) then "package_id must be a UUID"
    elsif KINDS.exclude?(event["kind"]) then "kind must be one of #{KINDS.join(', ')}"
    elsif !event["position_ms"].is_a?(Integer) || !event["position_ms"].between?(0, 2**31 - 1) then "position_ms must be a whole number from 0"
    elsif !time?(event["at"]) then "at must be an ISO 8601 time"
    end
  end

  def self.uuid?(value) = value.is_a?(String) && value.match?(UUID)

  def self.time?(value)
    value.is_a?(String) && Time.iso8601(value).present?
  rescue ArgumentError
    false
  end
  private_class_method :record, :mistake_in, :uuid?, :time?
end
