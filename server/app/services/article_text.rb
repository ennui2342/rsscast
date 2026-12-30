# Measures an article: how long it is, how much of it is code, and the passages Claude judges
# it by.
class ArticleText
  PASSAGE_WORDS = 120

  attr_reader :word_count, :code_word_count, :image_count, :opening, :middle, :ending

  def initialize(html)
    document = Nokogiri::HTML5.fragment(html, max_tree_depth: -1)
    document.css("script, style, noscript, template").remove
    @image_count = document.css("img").size
    code = document.css("pre")
    @code_word_count = code.sum { |block| block.text.split.size }
    code.remove
    # Without this, "one</p><p>two" reads as one word.
    document.traverse { |node| node.add_next_sibling(document.document.create_text_node(" ")) if node.element? && node.parent }

    words = document.text.split
    @word_count = words.size
    @opening = words.first(PASSAGE_WORDS).join(" ")
    @ending = words.last(PASSAGE_WORDS).join(" ")
    # Nothing to add when the opening already covers most of it.
    @middle = words.size > PASSAGE_WORDS * 3 ? words[words.size / 2, PASSAGE_WORDS].join(" ") : ""
  end

  def code_share
    total = word_count + code_word_count
    total.zero? ? 0 : code_word_count.fdiv(total)
  end
end
