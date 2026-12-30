class CollectJob < ApplicationJob
  limits_concurrency to: 1, key: "collect", duration: 30.minutes

  def perform
    collection = Collection.create!
    result = Collector.new(FreshRss.from_env).run
    collection.update!(succeeded: true, finished_at: Time.current, added: result.added, set_aside: result.set_aside, left: result.left)
    if result.unmatched.any?
      Alert.raise_signal("source-missing", "FreshRSS has no match for source #{result.unmatched.map(&:id).join(', ')}, so nothing is collected from it")
    end
  rescue StandardError => e
    collection&.update!(finished_at: Time.current, error: "#{e.class}: #{e.message}".truncate(500))
    Alert.raise_signal("collection-failing", "#{Collection::ALERT_AFTER} collections in a row have failed. The last: #{e.class}") if Collection.failing?
    # FreshRSS being away is expected now and then. Anything else is a bug and should look like one.
    raise unless e.is_a?(FreshRss::Error)
    Rails.logger.warn("[Collect] #{e.message}")
  end
end
