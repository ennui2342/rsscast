require_relative "test_helper"

class DocumentTest < Minitest::Test
  def test_paragraphs_headings_quotes_and_images_in_order
    doc = document(<<~HTML, url: "https://example.com/a/b")
      <h2>Of <em>walls</em></h2><p>One <b>bold</b>
      claim.</p><blockquote><p>First.</p><p>Second.</p></blockquote>
      <figure><img src="/one.png" alt="x"><figcaption>A caption</figcaption></figure><ul><li>Item</li></ul>Loose text
    HTML
    assert_equal [ [ :section, "Of walls" ], [ :text, "One bold claim." ], [ :text, "First." ], [ :text, "Second." ],
      [ :image, "https://example.com/one.png" ], [ :text, "Item" ], [ :text, "Loose text" ] ], summary(doc)
    assert_equal [ 3, 4 ], doc.blocks.select(&:quoted).map(&:n)
    assert_equal (1..7).to_a, doc.blocks.map(&:n)
  end

  def test_line_breaks
    assert_equal [ [ :text, "One two" ], [ :text, "Three" ] ], summary(document("<p>One<br>two<br><br>Three</p>"))
  end

  def test_leaves_out_what_is_never_part_of_the_article
    doc = document(<<~HTML)
      <p>Kept.<sup><a href="#fn1">1</a></sup></p><script>x()</script><div class="subscription-widget-wrap"><p>Join us</p></div>
      <p>Subscribe now</p><h2>Table of Contents</h2><ol><li>Walls</li></ol><h2>Walls</h2><p>Also kept, in 1<sup>st</sup> place.</p>
      <div class="footnote"><p>A note</p></div><img src="https://example.com/t.gif" width="1" height="1"><h3>Nothing under this</h3>
    HTML
    assert_equal [ [ :text, "Kept." ], [ :section, "Walls" ], [ :text, "Also kept, in 1st place." ] ], summary(doc)
  end

  def test_tables_and_code_are_shown_as_plain_html
    doc = document(%(<table class="x" onclick="y()"><tr><td colspan="2" style="z">A &lt;b&gt;</td><td><a href="javascript:x">C</a><script>bad()</script></td></tr></table><pre><code class="ruby">a &amp;&amp; b</code></pre>))
    assert_equal [ [ :show, %(<table><tbody><tr><td colspan="2">A &lt;b&gt;</td><td>C</td></tr></tbody></table>) ], [ :show, "<pre><code>a &amp;&amp; b</code></pre>" ] ], summary(doc)
  end

  def test_a_table_used_for_layout_is_read
    assert_equal [ [ :text, "Read me" ] ], summary(document("<table><tr><td><p>Read me</p></td></tr></table>"))
  end

  def test_bad_image_addresses_are_dropped
    assert_empty document(%(<img><img src=""><img src="data:image/png;base64,xx"><img src="http://[bad">)).blocks
  end

  def test_very_deep_nesting
    nested = ->(depth) { document("#{'<div>' * depth}deep#{'</div>' * depth}").blocks.size }
    assert_equal 1, nested.(300)
    assert_raises(ArgumentError) { nested.(2000) }
  end
end
