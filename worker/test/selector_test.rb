require_relative "test_helper"

class SelectorTest < Minitest::Test
  def offer(count = 3)
    { "profile" => "Likes walls", "queue" => { "target_ms" => 16_200_000 }, "candidates" => (1..count).map { |id|
      { "id" => id, "title" => "Title #{id}", "feed" => "Example Weekly", "author" => nil, "published_at" => "2027-01-0#{id % 9 + 1}T00:00:00Z", "word_count" => 900,
        "opening" => "Opens", "middle" => "", "brief" => id == 1 ? "Essays" : "News", "queued" => false } } }
  end

  def select(*answers, offer: self.offer) = Selector.new(@claude = FakeClaude.new(*answers), log: LOG).select(offer, today: Time.new(2027, 1, 15))
  def yes(id, **rest) = { "id" => id, "description" => "About #{id}", "reason" => "Good" }.merge(rest.transform_keys(&:to_s))
  def no(id) = { "id" => id, "reason" => "A list" }

  def test_turns_two_lists_into_ranked_answers
    result = select({ "ranked" => [ yes(3), yes(1) ], "unsuitable" => [ no(2) ] })
    assert_equal [ [ 3, true, 1 ], [ 1, true, 2 ], [ 2, false, nil ] ], result[:answers].map { |a| a.values_at(:article_id, :fits, :rank) }
    assert_equal [ "3", "test" ], result.values_at(:prompt_version, :model)
    asked = @claude.asked.first
    assert_match "Friday 15 January 2027", asked[:system]
    assert_match "270 minutes", asked[:system]
    assert_match(/1\. Essays\n2\. News/, asked[:input])
  end

  def test_ignores_articles_it_made_up_and_repeats
    result = select({ "ranked" => [ yes(1), yes(99), yes(1), yes(2) ], "unsuitable" => [ no(2), no(3) ] })
    assert_equal [ 1, 2, 3 ], result[:answers].map { |a| a[:article_id] }
  end

  def test_parts_of_a_series_take_their_places_in_the_order_published
    ranked = { "ranked" => [ yes(4), yes(2), yes(3), yes(1), yes(5) ], "unsuitable" => [] }
    order = ->(series) { select(ranked.merge("series" => series), offer: offer(5))[:answers].map { |a| a[:article_id] } }
    assert_equal [ 1, 2, 3, 4, 5 ], order.([ [ 4, 1 ] ])
    assert_equal [ 1, 2, 3, 4, 5 ], order.([ [ 4, 1, 99 ], [ 5 ], "2", nil ])
    [ [], nil, "4, 1", [ [ 99 ] ] ].each { |nonsense| assert_equal [ 4, 2, 3, 1, 5 ], order.(nonsense) }
  end

  def test_tries_once_more_then_gives_up
    good = { "ranked" => [ yes(1), yes(2), yes(3) ], "unsuitable" => [] }
    assert_equal 3, select({ "ranked" => [ yes(1) ], "unsuitable" => [] }, good)[:answers].size
    assert_equal 3, select(Claude::Error.new("busy"), good)[:answers].size
    assert_raises(Selector::Invalid) { select({ "ranked" => [] }, { "ranked" => [ yes(1, description: " ") ], "unsuitable" => [ no(2), no(3) ] }) }
    assert_raises(Claude::LoginFailed) { select(Claude::LoginFailed.new("x"), good) }
  end

  def test_a_few_left_out_are_allowed
    result = select({ "ranked" => (1..19).map { |id| yes(id) }, "unsuitable" => [] }, offer: offer(20))
    assert_equal 19, result[:answers].size
  end
end
