require "test_helper"

class SelectionTest < ActiveSupport::TestCase
  setup { @run = NightRun.start!(worker_version: "1") }

  def record(*answers) = Selection.record!(run: @run, prompt_version: "3", model: "test", answers:)

  test "keeps the whole answer, with the profile it was made with" do
    profile = Profile.create!(body: "Likes walls")
    selection = record(answer(article, 1))
    assert_equal [ profile, "3", "test", "Because" ], [ selection.profile, selection.prompt_version, selection.model, selection.answers.first["reason"] ]
  end

  test "sets aside what doesn't fit, with Claude's reason, and leaves the rest as candidates" do
    good, bad = article, article
    record(answer(good, 1), answer(bad, nil, reason: "A list"))
    assert_equal [ "candidate", nil ], good.reload.slice(:state, :state_reason).values
    assert_equal [ "set_aside", "does_not_fit", "A list" ], bad.reload.slice(:state, :state_reason, :state_detail).values
  end

  test "reorders the queue; a voiced article stays, even if it's left out or no longer fits" do
    a, b, c, d = Array.new(4) { |i| article(title: "Post #{i}") }
    select!(@run, a, b, c, d)
    [ a, b, c, d ].each { |each| queued(each, run: @run) }
    record(answer(d, 1), answer(b, 2, description: "New words"), answer(a, nil))
    assert_equal [ d, b, a, c ], QueueEntry.waiting.in_order.map(&:article)
    assert_equal "New words", b.queue_entry.reload.description
    assert_equal "candidate", a.reload.state
  end

  test "one mistake rejects all of it" do
    a, b = article, article
    { "an object" => [ "x" ], "article_id" => [ answer(a, 1).except("article_id") ], "fits must" => [ answer(a, 1, fits: "yes") ],
      "no reason" => [ answer(a, 1, reason: " ") ], "no description" => [ answer(a, 1, description: nil) ],
      "rank must" => [ answer(a, 0) ], "ranked but doesn't fit" => [ answer(a, 1, fits: false) ],
      "so rank" => [ answer(a, 1).merge("rank" => nil) ], "twice" => [ answer(a, 1), answer(a, 2) ],
      "share a rank" => [ answer(a, 1), answer(b, 1) ], "unknown articles: 0" => [ answer(a, 1), answer(a, 2, article_id: 0) ],
      "something in it" => [] }.each do |message, answers|
      assert_match message, assert_raises(Selection::Invalid) { record(*answers, *([ answer(b, nil) ] if message == "no reason")) }.message
    end
    assert_equal 0, Selection.count
    assert_equal "candidate", b.reload.state
  end

  test "an article that left in the meantime is passed by" do
    gone = article
    gone.leave!("read")
    record(answer(gone, nil))
    assert_equal "left", gone.reload.state
  end
end
