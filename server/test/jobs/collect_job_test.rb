require "test_helper"

class CollectJobTest < ActiveSupport::TestCase
  setup do
    @fake = FakeFreshRss.new
    @fake.feed(1, title: "Example Weekly", category: "gardening")
    source
  end

  test "records what it did" do
    @fake.entry(1, feed: 1)
    @fake.entry(2, feed: 1, html: "")
    with_fresh_rss(@fake) { CollectJob.perform_now }
    assert_equal [ true, 2, 1, 0 ], Collection.sole.slice(:succeeded, :added, :set_aside, :left).values
  end

  test "alerts on the third failure in a row, not before" do
    @fake.down = true
    with_fresh_rss(@fake) do
      assert_empty alerts_during { 2.times { CollectJob.perform_now } }
      assert_equal %w[collection-failing], alerts_during { CollectJob.perform_now }
      @fake.down = false
      assert_empty alerts_during { CollectJob.perform_now }
    end
    assert_match "503", Collection.first.error
  end

  test "alerts when a source matches nothing" do
    source(name: "misspelt")
    assert_equal %w[source-missing], alerts_during { with_fresh_rss(@fake) { CollectJob.perform_now } }
  end

  test "a bug is recorded and still raised" do
    Collector.stub(:new, ->(*) { raise "a bug" }) do
      with_fresh_rss(@fake) { assert_raises(RuntimeError) { CollectJob.perform_now } }
    end
    assert_match "a bug", Collection.sole.error
  end
end
