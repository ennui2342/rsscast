require "test_helper"

class FreshRssTest < ActiveSupport::TestCase
  test "logs in once and lists the subscriptions" do
    with_fresh_rss do |fake|
      fake.feed(1, title: "Example Weekly", category: "gardening")
      client = FreshRss.from_env
      2.times { assert_equal [ [ "feed/1", "gardening" ] ], client.subscriptions.map { |feed| [ feed.id, feed.category ] } }
      assert_equal 1, fake.requests.count([ "POST", "/api/greader.php/accounts/ClientLogin" ])
    end
  end

  test "a refused login and an outage are told apart, and neither shows the password" do
    with_fresh_rss do |fake|
      fake.password = "something else"
      error = assert_raises(FreshRss::LoginRefused) { FreshRss.from_env.subscriptions }
      assert_no_match FakeFreshRss::PASSWORD, error.message
      fake.down = true
      assert_raises(FreshRss::Unavailable) { FreshRss.from_env.subscriptions }
    end
    stub_request(:any, /unreachable\.test/).to_timeout
    assert_raises(FreshRss::Unavailable) { FreshRss.new(url: "https://unreachable.test", user: "a", password: "b").subscriptions }
  end

  test "follows every page of ids, even when the last page is exactly full" do
    with_fresh_rss do |fake|
      fake.feed(1, title: "Example Weekly", category: "long & winding")
      6.times { |i| fake.entry(100 + i, feed: 1) }
      fake[103].read = true
      [ 1, 2, 5, 1000 ].each do |size|
        stub_const(FreshRss, :IDS_PER_PAGE, size) do
          assert_equal [ 105, 104, 102, 101, 100 ], FreshRss.from_env.unread_ids("user/-/label/long & winding"), "#{size} a page"
        end
      end
    end
  end

  test "gives up, rather than loop for ever, if the pages never end" do
    with_fresh_rss do |fake|
      fake.feed(1, title: "Example Weekly", category: "gardening")
      5.times { |i| fake.entry(100 + i, feed: 1) }
      stub_const(FreshRss, :IDS_PER_PAGE, 1) do
        stub_const(FreshRss, :MAX_PAGES, 3) { assert_raises(FreshRss::Error) { FreshRss.from_env.unread_ids("feed/1") } }
      end
    end
  end

  test "titles get their ordinary symbols back" do
    with_fresh_rss do |fake|
      fake.feed(1, title: "Fruit ＆ Veg", category: "gardening")
      fake.entry(1, feed: 1, title: "Peas， beans／corn； why？ ＜＂ok＂＞ ＼o＾ it＇s")
      item = nil
      FreshRss.from_env.items([ 1 ]) { |items| item = items.first }
      assert_equal [ "Fruit & Veg", %q(Peas, beans/corn; why? <"ok"> \\o^ it's) ], [ item.feed_title, item.title ]
    end
  end

  test "reads articles in batches and turns their ids back into numbers" do
    with_fresh_rss do |fake|
      fake.feed(1, title: "Fruit &amp; Veg", category: "gardening")
      ids = Array.new(60) { |i| 1_790_000_000_000_000 + i }
      ids.each { |id| fake.entry(id, feed: 1, title: "Peas &amp; beans") }
      batches = []
      FreshRss.from_env.items(ids) { |items| batches << items }
      assert_equal [ 50, 10 ], batches.map(&:size)
      item = batches.first.first
      assert_equal [ ids.first, "feed/1", "Fruit & Veg", "Peas & beans" ], [ item.id, item.feed_id, item.feed_title, item.title ]
      assert_equal Encoding::UTF_8, item.html.encoding
    end
  end

  test "says which setting is missing" do
    with_fresh_rss do
      ENV["FRESHRSS_API_PASSWORD"] = nil
      assert_match "FRESHRSS_API_PASSWORD", assert_raises(FreshRss::Error) { FreshRss.from_env }.message
    end
  end
end
