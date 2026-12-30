require "test_helper"

class MarkReadJobTest < ActiveSupport::TestCase
  setup do
    @fake = FakeFreshRss.new
    @fake.feed(1, title: "Example Weekly", category: "gardening")
    source
    @fake.entry(1, feed: 1, url: "http://example.com/same")
    @fake.entry(2, feed: 1, url: "https://example.com/same")
    @fake.entry(3, feed: 1)
    @fake.entry(4, feed: 1, html: Factory.prose(50))
    with_fresh_rss(@fake) { CollectJob.perform_now }
  end

  def mark = with_fresh_rss(@fake) { MarkReadJob.perform_now }
  def read = (1..4).select { |id| @fake[id].read }
  def original = Article.find_by!(state: "candidate", freshrss_id: [ 1, 2 ])

  test "marks what was heard, and its duplicate, and nothing else" do
    mark
    assert_empty read
    original.heard!("skipped")
    mark
    assert_equal [ 1, 2 ], read
  end

  test "marks each article once, so marking it unread again sticks" do
    original.heard!("finished")
    mark
    @fake[1].read = @fake[2].read = false
    mark
    assert_empty read
  end

  test "leaves starred articles alone" do
    original.heard!("finished")
    @fake[1].starred = @fake[2].starred = true
    mark
    assert_empty read
    assert_empty Article.to_mark_read
  end

  test "tries again if FreshRSS was away, and says so when it lasts" do
    original.heard!("finished")
    @fake.down = true
    assert_empty alerts_during { mark }
    travel(4.hours) { assert_equal %w[mark-read-failing], alerts_during { mark } }
    @fake.down = false
    mark
    assert_equal [ 1, 2 ], read
  end
end
