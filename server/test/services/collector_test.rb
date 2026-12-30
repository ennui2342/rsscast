require "test_helper"

class CollectorTest < ActiveSupport::TestCase
  setup do
    @fake = FakeFreshRss.new
    @fake.feed(1, title: "Example Weekly", category: "gardening")
    @fake.feed(2, title: "Example Monthly", category: "gardening")
    @fake.feed(3, title: "Private Letters", category: "other")
    source
  end

  def collect = with_fresh_rss(@fake) { Collector.new(FreshRss.from_env).run }

  test "brings in unread articles from its own sources, and no others" do
    @fake.entry(1, feed: 1)
    @fake.entry(2, feed: 3)
    @fake.entry(3, feed: 2).read = true
    @fake.entry(4, feed: 2).starred = true
    assert_equal 1, collect.added
    assert_equal [ 1 ], Article.pluck(:freshrss_id)
    assert_equal [ "Example Weekly", "candidate", 700 ], Article.first.slice(:feed_title, :state, :word_count).values
  end

  test "keeps what it sets aside, with the reason" do
    @fake.entry(1, feed: 1, html: Factory.prose(100))
    @fake.entry(2, feed: 1, url: "https://example.com/same?utm_source=rss")
    @fake.entry(3, feed: 2, url: "https://example.com/same#top")
    result = collect
    assert_equal [ 3, 2 ], [ result.added, result.set_aside ]
    assert_equal [ nil, "duplicate", "too_short" ], Article.order(:state_reason).pluck(:state_reason).sort_by(&:to_s)
  end

  test "the same post at its http and https addresses is taken once, and keeps its address" do
    @fake.entry(1, feed: 1, url: "http://example.com/same/")
    @fake.entry(2, feed: 1, url: "https://example.com/same/")
    collect
    assert_equal [ [ "candidate", nil ], [ "set_aside", "duplicate" ] ], Article.pluck(:state, :state_reason).sort
    assert_equal %w[http https], Article.pluck(:url).map { |url| URI(url).scheme }.sort
  end

  test "an article heard on the phone stays heard while it's still unread in FreshRSS" do
    @fake.entry(1, feed: 1)
    collect
    entry = queued(Article.first)
    entry.article.heard!("finished")
    collect
    assert_equal [ "heard", 0 ], [ Article.first.state, QueueEntry.waiting.count ]
  end

  test "a feed with its own brief keeps it inside a category with another" do
    own = source(kind: "feed", name: "https://example.com/2.xml", brief: "Only essays", min_words: 900)
    @fake.entry(1, feed: 1)
    @fake.entry(2, feed: 2)
    collect
    assert_equal [ source, own ], Article.order(:freshrss_id).map(&:source)
    assert_equal "too_short", Article.find_by(freshrss_id: 2).state_reason
  end

  test "asks for an article only once" do
    @fake.entry(1, feed: 1)
    collect
    before = @fake.requests.size
    assert_equal 0, collect.added
    assert_not_includes @fake.requests.drop(before), [ "POST", "/api/greader.php/reader/api/0/stream/items/contents" ]
  end

  test "an article read or starred elsewhere leaves the queue, and comes back if that's undone" do
    3.times { |i| @fake.entry(i + 1, feed: 1) }
    collect
    read, starred, kept = Article.order(:freshrss_id).to_a
    run = NightRun.start!(worker_version: "1")
    select!(run, read, starred, kept)
    [ read, starred, kept ].each { |a| queued(a, run:) }

    @fake[1].read = true
    @fake[2].starred = true
    assert_equal 2, collect.left
    assert_equal [ kept ], QueueEntry.waiting.map(&:article)
    assert_equal %w[read starred], [ read, starred ].map { |a| a.reload.state_reason }

    @fake[1].read = false
    collect
    assert_equal [ read, kept ], QueueEntry.waiting.in_order.map(&:article)
  end

  test "a renamed category is reported, and its articles aren't taken as read" do
    @fake.entry(1, feed: 1)
    collect
    @fake.rename_category("gardening", "gardens")
    result = collect
    assert_equal [ source ], result.unmatched
    assert_equal "candidate", Article.first.state
  end

  test "a source that's switched off is left alone" do
    @fake.entry(1, feed: 1)
    source.update!(enabled: false)
    collect
    assert_equal 0, Article.count
  end
end
