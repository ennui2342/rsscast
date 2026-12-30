require "nokogiri"
require "uri"

module Rsscast
  # An article's HTML as a list of numbered blocks, in order. The words are never changed here.
  class Document
    # kind: section, text, image or show. `quoted` is true inside a blockquote.
    Block = Data.define(:n, :kind, :text, :quoted, :src, :html)

    SKIPPED = %w[script style noscript template iframe object embed button form input select nav svg audio video figcaption].freeze
    # Widgets that Substack, WordPress and others leave in their feeds, and footnotes.
    WIDGET = /(\A|[\s_-])(subscription-widget|subscribe|button-wrapper|share-dialog|sharedaddy|jp-relatedposts|footnotes?|captioned-button)([\s_-]|\z)/i
    BLOCKS = %w[address article aside blockquote center dd details div dl dt figure footer header hr li main ol p section summary ul td th tr tbody thead tfoot caption].freeze
    HEADINGS = %w[h1 h2 h3 h4 h5 h6].freeze
    SHOWN_TAGS = %w[table caption colgroup col thead tbody tfoot tr th td pre code br p b strong i em].freeze
    MAX_SHOWN = 60_000

    CONTENTS = /\A(table of )?contents:?\z/i
    CLUTTER = /\A(Thumbnail by|Subscribe( now)?\z|Share\z|Leave a comment\z|Read more\z|Listen to this post:?\z|Log in to listen\z|\[\d+\]\z)|is a reader-supported publication|\AIf you enjoyed this .{0,40}support my work/i

    attr_reader :blocks

    def initialize(html, url: nil)
      @url = url
      @blocks = []
      @text = +""
      # Nokogiri refuses absurdly deep nesting, which costs this article rather than the night.
      walk(Nokogiri::HTML5.fragment(html, max_tree_depth: 400), false)
      flush(false)
      @blocks = without_clutter.each_with_index.map { |block, i| block.with(n: i + 1) }
    end

    def words = blocks.sum { |block| spoken?(block) ? block.text.split.size : 0 }

    private

    def spoken?(block) = %i[section text].include?(block.kind)

    def walk(node, quoted)
      node.children.each do |child|
        if child.text? then @text << child.text.gsub(/\s+/, " ")
        elsif child.element? then element(child, quoted)
        end
      end
    end

    def element(node, quoted)
      name = node.name
      return if SKIPPED.include?(name) || node["class"].to_s.match?(WIDGET) || footnote_mark?(node)

      if name == "br" then @text << "\n"
      elsif name == "img" then image(node, quoted)
      elsif HEADINGS.include?(name) then heading(node, quoted)
      elsif name == "pre" || data_table?(node) then show(node, quoted)
      elsif name == "blockquote" || BLOCKS.include?(name) || name == "table"
        flush(quoted)
        walk(node, quoted || name == "blockquote")
        flush(quoted || name == "blockquote")
      else walk(node, quoted)
      end
    end

    # "[3]" or "3", linking to a note further down.
    def footnote_mark?(node)
      return false unless %w[sup a].include?(node.name) && node.text.strip.match?(/\A\[?\d{1,3}\]?\z/)
      link = node.name == "a" ? node : node.at_css("a")
      link && link["href"].to_s.include?("#")
    end

    # A single column, or a table with pictures, is there for the layout: its contents are read.
    def data_table?(node)
      node.name == "table" && node.at_css("img").nil? && node.css("tr").any? { |row| row.element_children.size > 1 }
    end

    def heading(node, quoted)
      flush(quoted)
      images = node.css("img").to_a
      text = squish(node.text)
      add(quoted ? :text : :section, text:, quoted:) unless text.empty?
      images.each { |each| image(each, quoted) }
    end

    def image(node, quoted)
      flush(quoted)
      src = [ node["src"], node["data-src"] ].find { |value| value && !value.empty? && !value.start_with?("data:") } or return
      return if [ node["width"], node["height"] ].any? { |size| size && size.to_i.between?(1, 40) }
      src = URI.join(@url || src, src.strip.gsub(" ", "%20")).to_s
      add(:image, src:, quoted:)
    rescue URI::Error
      nil
    end

    def show(node, quoted)
      flush(quoted)
      html = plain(node)
      add(:show, html:, quoted:) if node.text.match?(/\S/) && html.size <= MAX_SHOWN
    end

    # Plain tables and code: every other tag is replaced by what's in it.
    def plain(node)
      return CGI.escapeHTML(node.text) if node.text?
      return "" unless node.element? && !%w[script style].include?(node.name)
      inside = node.children.map { |child| plain(child) }.join
      return inside unless SHOWN_TAGS.include?(node.name)
      return "<#{node.name}>" if %w[br col].include?(node.name)
      spans = %w[colspan rowspan].filter_map { |name| %( #{name}="#{node[name].to_i}") if node[name].to_i.between?(2, 100) }
      "<#{node.name}#{spans.join}>#{inside}</#{node.name}>"
    end

    def flush(quoted)
      # One line break is only layout; two make a paragraph.
      @text.split(/\n\s*\n/).map { |part| squish(part) }.each { |part| add(:text, text: part, quoted:) if part.match?(/[[:alnum:]]/) }
      @text = +""
    end

    def add(kind, text: nil, quoted: false, src: nil, html: nil) = @blocks << Block.new(n: 0, kind:, text:, quoted:, src:, html:)
    def squish(text) = text.gsub(/[[:space:]\u200b]+/, " ").strip

    # What plain rules can tell isn't part of the article, and headings left with nothing under them.
    def without_clutter
      in_contents = false
      kept = @blocks.reject do |block|
        in_contents = block.text.match?(CONTENTS) if block.kind == :section || (block.kind == :text && block.text.match?(CONTENTS))
        in_contents || (block.kind == :text && block.text.match?(CLUTTER))
      end
      Document.without_empty_sections(kept)
    end

    def self.without_empty_sections(blocks)
      blocks.each_with_index.reject { |block, i| block.kind == :section && (blocks[i + 1].nil?) }.map(&:first)
    end
  end
end
