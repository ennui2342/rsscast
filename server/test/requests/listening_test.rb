require "test_helper"

# What the phone reports back.
class ListeningTest < ActionDispatch::IntegrationTest
  def event(package_id, kind = "finished", **rest)
    { id: SecureRandom.uuid, kind:, package_id:, position_ms: 3_500_000, at: "2027-01-15T08:30:00Z" }.merge(rest)
  end

  def send_events(*events) = post("/api/app/events", params: { events: }, as: :json, headers: PHONE)

  test "finished, skipped and removed posts leave the queue, making room for new ones" do
    finished, skipped, removed, waiting = Array.new(4) { queued(article) }
    before = QueueEntry.depth
    send_events event(finished.package_id), event(skipped.package_id, "skipped", position_ms: 0), event(removed.package_id, "removed", position_ms: 0)
    assert_equal [ 200, [] ], [ response.status, json["unknown"] ]
    assert_equal [ waiting ], QueueEntry.waiting.to_a
    assert_equal before - 3.hours, QueueEntry.depth
    assert_equal %w[finished skipped removed], [ finished, skipped, removed ].map { |entry| entry.reload.left_reason }

    get "/api/worker/candidates", headers: WORKER
    assert_equal [ waiting.article_id ], json["candidates"].pluck("id")
  end

  test "a post finished on the phone is marked read in FreshRSS straight away" do
    fake = FakeFreshRss.new
    fake.feed(1, title: "Example Weekly", category: "gardening")
    entry = queued(article)
    fake.entry(entry.article.freshrss_id, feed: 1)
    with_fresh_rss(fake) { perform_enqueued_jobs { send_events event(entry.package_id) } }
    assert fake[entry.article.freshrss_id].read
  end

  test "an event sent twice counts once" do
    sent = event(queued(article).package_id)
    2.times { send_events(sent); assert_response :ok }
    send_events sent, sent
    assert_response :ok
    assert_equal 1, ListeningEvent.count
  end

  test "a post read elsewhere while it was playing still counts as heard" do
    entry = queued(article)
    entry.article.leave!("read")
    send_events event(entry.package_id)
    assert_equal "heard", entry.article.reload.state
  end

  test "an event for a package that's gone doesn't hold up the others" do
    gone = event(SecureRandom.uuid)
    send_events gone, event(queued(article).package_id)
    assert_equal [ gone[:id] ], json["unknown"]
    assert_equal 1, ListeningEvent.count
  end

  test "a mistake is refused with the reason, and nothing is recorded" do
    id = queued(article).package_id
    [ { id: "x" }, { kind: "played" }, { at: "yesterday" }, { position_ms: -1 }, { position_ms: "1" }, { package_id: nil } ].each do |change|
      send_events event(id), event(id, **change)
      assert_equal [ 422, true ], [ response.status, json["error"].start_with?("event 1") ], change.inspect
    end
    post "/api/app/events", params: {}, as: :json, headers: PHONE
    assert_response :unprocessable_content
    assert_equal [ 0, 1 ], [ ListeningEvent.count, QueueEntry.waiting.count ]
  end
end
