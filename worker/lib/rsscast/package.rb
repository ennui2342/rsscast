require "securerandom"

module Rsscast
  # One article made ready to play: see "The package" in docs/design.md.
  class Package
    class Unsuitable < StandardError; end

    attr_reader :manifest, :audio, :images, :words

    def initialize(article, description, directory:, claude:, voice:, log:, pictures: Pictures, time_left: -> { true })
      @article, @description, @directory = article, description, directory
      @claude, @voice, @log, @pictures, @time_left = claude, voice, log, pictures, time_left
    end

    def make!
      title, author, feed, url = @article.values_at("title", "author", "feed", "url")
      document = Document.new(@article["html"], url:)
      raise Unsuitable, "there's nothing to read" if document.words < 50
      labels = Labels.for(document, title:, author:, claude: @claude, log: @log)
      names = @pictures.new(@directory, log: @log).fetch(document.blocks.reject { |block| labels.clutter.include?(block.n) })
      script = Script.new(document, labels, title:, author:, feed:, images: names)
      @words = script.words
      @audio = File.join(@directory, "audio.ogg")
      recording = Recording.new(script, voice: @voice, path: @audio, time_left: @time_left).make!

      @images = names.values.uniq.to_h { |name| [ name, File.join(@directory, name) ] }
      @manifest = { "schema" => Night::MANIFEST_SCHEMA, "id" => SecureRandom.uuid, "title" => title, "author" => author, "feed" => feed, "url" => url,
        "description" => @description, "duration_ms" => recording.duration_ms, "items" => recording.items }.compact
      self
    end
  end
end
