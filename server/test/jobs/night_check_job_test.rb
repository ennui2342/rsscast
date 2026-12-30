require "test_helper"

class NightCheckJobTest < ActiveSupport::TestCase
  # 04:50 in London, in winter and in summer time.
  NIGHTS = [ Time.utc(2027, 1, 15, 4, 50), Time.utc(2027, 7, 15, 3, 50) ].freeze

  def alerts = alerts_during { NightCheckJob.perform_now }

  def good_night(minutes: 100, at: Time.current)
    run = NightRun.start!(worker_version: "1")
    queued(article, run:, minutes:)
    run.update!(status: "finished", finished_at: at - 2.hours)
    Collection.create!(succeeded: true, finished_at: at - 1.hour)
  end

  test "is quiet after a good night" do
    NIGHTS.each do |night|
      travel_to(night) do
        good_night
        assert_empty alerts
      end
    end
  end

  test "expects no nights until the first one, but does expect collection" do
    assert_equal %w[collection-stale], alerts
    NightRun.start!(worker_version: "1")
    assert_equal %w[night-run-missing queue-low collection-stale], alerts
  end

  test "last night's run doesn't count, nor one that failed or never finished" do
    travel_to(NIGHTS.first) do
      good_night(at: 1.day.ago)
      Collection.create!(succeeded: true, finished_at: 1.hour.ago)
      assert_equal %w[night-run-missing], alerts
      run = NightRun.start!(worker_version: "1")
      assert_equal %w[night-run-missing], alerts
      run.finish!(status: "failed", error: "it broke")
      assert_equal %w[night-run-missing], alerts
    end
  end

  test "notices less than a day's audio, not counting what has left" do
    travel_to(NIGHTS.first) do
      good_night(minutes: 89)
      assert_equal %w[queue-low], alerts
      queued(article, run: NightRun.last, minutes: 60)
      assert_empty alerts
      Article.first.leave!("read")
      assert_equal %w[queue-low], alerts
    end
  end
end
