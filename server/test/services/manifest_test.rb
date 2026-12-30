require "test_helper"

class ManifestTest < ActiveSupport::TestCase
  def errors(**changes) = Manifest.new(example_manifest(**changes)).errors
  def item_errors(item) = errors(items: [ { "kind" => "text", "t" => 0, "text" => "A" }, item ])

  test "the example in the design is valid" do
    assert_empty errors
    assert_equal %w[1.jpg], Manifest.new(example_manifest).images
    assert_equal %w[section text image quote show], example_manifest["items"].pluck("kind")
  end

  test "everything the design lists is needed" do
    %w[schema id title feed description duration_ms items].each do |key|
      assert_predicate Manifest.new(example_manifest.except(key)).errors, :any?, "#{key} can be left out"
    end
    assert_empty Manifest.new(example_manifest.except("author", "url")).errors
    assert_predicate errors(schema: 2), :any?
    assert_predicate errors(url: "javascript:alert(1)"), :any?
    [ nil, [], "text" ].each { |data| assert_predicate Manifest.new(data).errors, :any? }
  end

  test "times are whole numbers, in order, and before the end" do
    text = { "kind" => "text", "text" => "A" }
    assert_empty errors(items: [ text.merge("t" => 0), text.merge("t" => 0), text.merge("t" => 5) ])
    assert_match "before the one ahead", errors(items: [ text.merge("t" => 9), text.merge("t" => 5) ]).join
    assert_match "after the end", errors(items: [ text.merge("t" => 10**9) ]).join
    [ nil, -1, 1.5, "3" ].each { |t| assert_predicate errors(items: [ text.merge("t" => t) ]), :any?, t.inspect }
  end

  test "an unknown kind is allowed, so new ones don't break old versions" do
    assert_empty item_errors("kind" => "map", "t" => 5, "place" => "Nowhere")
  end

  test "each kind has what the app needs" do
    [ { "kind" => "section" }, { "kind" => "quote", "speaker" => "J" }, { "kind" => "image" }, { "kind" => "show" }, {} ].each do |item|
      assert_predicate item_errors(item.merge("t" => 5)), :any?, item.inspect
    end
    assert_empty item_errors("kind" => "quote", "t" => 5, "text" => "B")
    assert_match "nothing is read", errors(items: [ { "kind" => "section", "t" => 0, "text" => "A" } ]).join
  end

  test "image names can't point anywhere else" do
    %w[../1.jpg /etc/1.jpg a/b.jpg .jpg 1.svg 1.jpg.html audio.ogg].push("1.jpg\n").each do |file|
      assert_predicate item_errors("kind" => "image", "t" => 5, "file" => file), :any?, file.inspect
    end
  end

  test "shown HTML is only plain tables and code" do
    assert_empty item_errors("kind" => "show", "t" => 5, "html" => "<table><tr><td colspan='2'>1</td></tr></table><pre><code>x</code></pre>")
    [ "<script>x</script>", "<img src=x onerror=y>", "<td onclick='x'>", "<table style='x'></table>", "<a href='x'>y</a>", "<iframe></iframe>",
      "<table><tr><td onclick='x'>1</td></tr></table>" ].each do |html|
      next if Nokogiri::HTML5.fragment(html).css("*").empty? # the parser already drops a stray <td>
      assert_predicate item_errors("kind" => "show", "t" => 5, "html" => html), :any?, html
    end
  end
end
