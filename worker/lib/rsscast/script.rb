module Rsscast
  # An article as the voice will read it: a list of steps, each a pause, something to say, or a
  # mark in the timeline.
  class Script
    Say = Data.define(:voice, :text)
    Pause = Data.define(:ms)
    Mark = Data.define(:item)

    # Room for the app's chime before a picture or table.
    CHIME = 1_000

    attr_reader :steps

    # `images` maps an image block's number to its file name; those that couldn't be had are left out.
    def initialize(document, labels, title:, author:, feed:, images: {})
      @steps = []
      @labels = labels
      @voices = Voices.new(feed)
      @narrated = [ title, author ].compact.join(" ")
      blocks = document.blocks.reject { |block| labels.clutter.include?(block.n) }
      blocks = Document.without_empty_sections(blocks)

      mark(kind: "section", text: "Introduction") unless blocks.first&.kind == :section
      introduce(title, author, feed)
      blocks.each_with_index { |block, i| add(block, images, first: i.zero?) }
    end

    def says = steps.grep(Say)
    def words = says.sum { |say| say.text.split.size }

    private

    def introduce(title, author, feed)
      # With a heading right at the start, the title belongs to it: a timeline can't start late.
      @opening = steps.empty?
      say(Voices::NARRATOR, title)
      say(Voices::NARRATOR, [ ("By #{author}" if author), feed ].compact.uniq.join(", "))
      pause(800)
    end

    def add(block, images, first:)
      case block.kind
      when :section then section(block, first)
      when :image
        return unless images[block.n]
        mark(kind: "image", file: images[block.n])
        pause(CHIME)
      when :show
        mark(kind: "show", html: block.html)
        pause(CHIME)
      when :text
        quote = @labels.quote(block.n)
        quote ? quoted(block, quote) : narrated(block)
      end
    end

    def section(block, first)
      if first && @opening then steps.unshift(Mark.new({ kind: "section", text: block.text }))
      else
        pause(500)
        mark(kind: "section", text: block.text)
      end
      say(Voices::NARRATOR, block.text)
      pause(600)
      @last = nil
      @narrated = block.text
    end

    def narrated(block)
      pause(200) if @last
      mark(kind: "text", text: block.text)
      say(Voices::NARRATOR, block.text)
      pause(380)
      @last = nil
      @narrated = block.text
    end

    def quoted(block, quote)
      voice = @voices.for(quote.speaker, quote.gender)
      pause(200) if @last != quote.speaker || @last.nil?
      mark({ kind: "quote", text: block.text, speaker: quote.speaker }.compact)
      text = block.text
      if (prefix = Labels.name_prefix(text, quote.speaker))
        # The article's own "Name:", said by the narrator instead of the voice it introduces.
        text = text.sub(Labels::NAME_PREFIX, "")
        say(Voices::NARRATOR, prefix)
        pause(120)
      elsif quote.speaker && quote.speaker != @last && !just_named?(quote.speaker)
        say(Voices::NARRATOR, quote.speaker)
        pause(120)
      end
      say(voice, text)
      pause(380)
      @last = quote.speaker || ""
    end

    # "Dr Example put it this way:" has already said who's speaking.
    def just_named?(speaker) = @last.nil? && @narrated.to_s.downcase.include?(speaker.downcase.split.last)

    def mark(item) = steps << Mark.new(item)
    def pause(ms) = steps << Pause.new(ms)

    def say(voice, text)
      text = Speech.speakable(text.to_s)
      steps << Say.new(voice:, text:) unless text.empty?
    end
  end
end
