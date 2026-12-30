require "test_helper"
require "fugit"

# Batch jobs stay inside the cluster's 02:00-05:00 window, in winter and summer time, and every
# scheduled job really runs.
class RecurringScheduleTest < ActiveSupport::TestCase
  HOURLY = %w[collect mark_read clear_finished_jobs].freeze
  TASKS = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production").freeze

  test "every nightly job runs once a night between 02:00 and 04:55" do
    TASKS.except(*HOURLY).each do |name, task|
      [ Time.utc(2027, 1, 15), Time.utc(2027, 7, 15) ].each do |day|
        cron = Fugit.parse(task["schedule"])
        runs = [ cron.next_time(day).to_t ]
        runs << cron.next_time(runs.last).to_t while runs.last < day + 1.day
        times = runs[..-2].map { |t| t.in_time_zone("Europe/London").strftime("%H:%M") }
        assert_equal 1, times.size, name
        assert times.first.between?("02:00", "04:55"), "#{name} runs at #{times.first}"
      end
    end
  end

  test "the night check comes after the worker's hard stop at 04:45" do
    assert_equal "50 4 * * * Europe/London", TASKS["night_check"]["schedule"]
  end

  test "Solid Queue accepts every task" do
    TASKS.each do |name, task|
      recurring = SolidQueue::RecurringTask.from_configuration(name, **task.symbolize_keys)
      assert_predicate recurring, :valid?, "#{name}: #{recurring.errors.full_messages.to_sentence}"
    end
  end

  test "every scheduled job runs" do
    with_fresh_rss { TASKS.each_value { |task| task["class"] ? task["class"].constantize.perform_now : eval(task["command"]) } }
    assert_predicate Collection.sole, :succeeded?
  end
end
