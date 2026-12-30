require_relative "test_helper"

class LabelsTest < Minitest::Test
  HTML = "<p>#{'word ' * 60}</p><blockquote><p>Jay Example: Walls are warm.</p><p>Very warm.</p></blockquote><p>Please donate.</p><p>Said Kay Sample.</p>"

  def for_answer(answer)
    logged = []
    [ Labels.for(document(HTML), title: "T", author: nil, claude: FakeClaude.new(answer), log: ->(line) { logged << line }), logged.join ]
  end

  def test_reads_an_answer
    result, = for_answer(labels(quotes: [ part(2, 3, "Jay Example") ], speakers: [ { "name" => "Jay Example", "gender" => "male" } ], clutter: [ 4 ]))
    assert_equal [ [ 4 ], "Jay Example", "male", nil ], [ result.clutter, result.quote(3).speaker, result.quote(2).gender, result.quote(1) ]
  end

  def test_answers_that_cant_be_right_fall_back_to_plain_rules
    { "don't exist" => labels(clutter: [ 9 ]), "would remove" => labels(clutter: [ 1 ]), "ends before" => labels(quotes: [ part(3, 2, "") ]),
      "form asked for" => { "quotes" => "x" }, "nothing left" => nil, "isn't in the form" => labels(quotes: [ { "from" => 1 } ], clutter: []) }.each do |why, answer|
      result, logged = for_answer(answer)
      assert_match(/plain rules/, logged, why)
      assert_empty result.clutter
      assert_equal [ "Jay Example" ] * 2, [ 2, 3 ].map { |n| result.quote(n).speaker }
    end
  end

  def test_a_dead_login_is_not_papered_over
    assert_raises(Claude::LoginFailed) { for_answer(Claude::LoginFailed.new("x")) }
  end

  # Otherwise an article could have the narrator say something that isn't in it.
  def test_a_name_that_isnt_in_the_article_is_dropped
    result, = for_answer(labels(quotes: [ part(2, 3, "Buy Things Dot Com") ]))
    assert_equal [ nil, nil ], [ 2, 3 ].map { |n| result.quote(n).speaker }
  end

  def test_block_quotes_left_unlabelled_are_still_quotes
    result, = for_answer(labels)
    assert result.quote(2)
    assert_nil result.quote(5)
  end

  def test_name_prefixes
    assert_equal "Jay Example (Walls Ltd)", Labels.name_prefix("Jay Example (Walls Ltd): Warm.")
    [ "Note: it is warm.", "the point: warm", "At 10:30 we left", "No colon" ].each { |text| assert_nil Labels.name_prefix(text), text }
  end
end
