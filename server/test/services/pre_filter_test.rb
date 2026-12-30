require "test_helper"

class PreFilterTest < ActiveSupport::TestCase
  def reason(html, min_words: 600) = PreFilter.reason(ArticleText.new(html), min_words:)

  test "long prose passes, and any length above the minimum is fine" do
    assert_nil reason(Factory.prose(600))
    assert_nil reason(Factory.prose(20_000))
  end

  test "says why the others are set aside" do
    assert_equal "empty", reason("")
    assert_equal "empty", reason("<img src='x.jpg'>")
    assert_equal "too_short", reason(Factory.prose(200))
    assert_equal "teaser", reason(Factory.prose(80) + "<a href='https://example.com'>Read more</a>")
    assert_equal "teaser", reason("<p>The walls were old and […]</p>")
    assert_equal "code_heavy", reason(Factory.prose(700) + "<pre>#{'let x = 1; ' * 200}</pre>")
  end

  test "a paid preview is a teaser however long it is" do
    assert_equal "teaser", reason(Factory.prose(1200) + "<p>This post is for paid subscribers</p>")
  end

  test "a long article that ends with a link to more is not a teaser" do
    assert_nil reason(Factory.prose(1200) + "<p>Read more of our essays.</p>")
  end

  test "each source sets its own minimum" do
    assert_equal "too_short", reason(Factory.prose(1000), min_words: 1500)
    assert_nil reason(Factory.prose(50), min_words: 0)
  end
end

class ArticleTextTest < ActiveSupport::TestCase
  test "counts words across paragraphs, without scripts, and takes a passage from the middle" do
    assert_equal 4, ArticleText.new("<p>one two</p><p>three<br>four</p><script>five()</script>").word_count
    text = ArticleText.new("<p>#{(1..1000).to_a.join(' ')}</p><img src=a><img src=b>")
    assert_equal 2, text.image_count
    assert text.opening.start_with?("1 2 3")
    assert text.middle.start_with?("501 502")
    assert_equal 120, text.middle.split.size
    assert_empty ArticleText.new(Factory.prose(300)).middle
  end

  test "copes with very deep nesting" do
    assert_equal 1, ArticleText.new("<div>" * 2000 + "deep").word_count
  end
end
