# Notices a night that didn't happen. The night worker reports its own failures, but can't
# report that it never started.
class NightCheckJob < ApplicationJob
  def perform
    # Nothing to miss until the night worker has been set up.
    check_night if NightRun.exists?

    last_success = Collection.last_success_at
    if last_success.nil? || last_success < Collection::STALE_AFTER.ago
      Alert.raise_signal("collection-stale", "nothing has been collected since #{last_success ? at(last_success) : 'the start'}")
    end
  end

  private

  def check_night
    unless NightRun.finished_today?
      last = NightRun.order(:id).last
      Alert.raise_signal("night-run-missing", "no night run finished tonight. The last started #{at(last.created_at)} and is #{last.status}")
    end

    if (depth = QueueEntry.depth) < Rails.configuration.x.daily_audio
      Alert.raise_signal("queue-low", "the queue holds #{(depth / 60).round} minutes of audio, less than a day's")
    end
  end

  def at(time) = time.in_time_zone.strftime("%-d %B %H:%M")
end
