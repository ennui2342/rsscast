# Test data. All of it is invented: this repository is public.
module Factory
  WORDS = %w[the garden wall holds warmth long after dusk and so a fig may ripen where none should].freeze

  def self.prose(words) = "<p>#{Array.new(words) { |i| WORDS[i % WORDS.size] }.join(' ')}.</p>"

  def with_fresh_rss(fake = FakeFreshRss.new)
    stub_request(:any, /\A#{FakeFreshRss::URL}/).to_rack(fake)
    old = ENV.to_h.slice("FRESHRSS_URL", "FRESHRSS_USER", "FRESHRSS_API_PASSWORD")
    ENV.update("FRESHRSS_URL" => FakeFreshRss::URL, "FRESHRSS_USER" => FakeFreshRss::USER, "FRESHRSS_API_PASSWORD" => FakeFreshRss::PASSWORD)
    yield fake
  ensure
    %w[FRESHRSS_URL FRESHRSS_USER FRESHRSS_API_PASSWORD].each { |name| ENV[name] = old&.fetch(name, nil) }
  end

  def source(name: "gardening", kind: "category", brief: "Long pieces about gardening.", **rest) =
    Source.find_or_create_by!(kind:, name:) { |s| s.assign_attributes(brief:, **rest) }

  def article(title: "On walls", **rest)
    @last_id = (@last_id || 1000) + 1
    Article.create!({ freshrss_id: @last_id, source: source, feed_title: "Example Weekly", title:, author: "A. Writer",
      url: "https://example.com/a/#{@last_id}", html: Factory.prose(700), opening: "It opens", middle: "It goes on",
      word_count: 700, image_count: 0 }.merge(rest))
  end

  def answer(article, rank, **rest)
    { "article_id" => article.id, "fits" => !rank.nil?, "rank" => rank, "description" => (rank && "About #{article.title}"), "reason" => "Because" }
      .merge(rest.stringify_keys)
  end

  def select!(run, *articles)
    Selection.record!(run:, prompt_version: "1", model: "test", answers: articles.each_with_index.map { |a, i| answer(a, i + 1) })
  end

  # The example in docs/design.md, with a full id where it has an ellipsis.
  def example_manifest(id: SecureRandom.uuid, **changes)
    text = File.read(File.expand_path("../../../docs/design.md", __dir__))[/^```json\n(.*?)^```/m, 1]
    JSON.parse(text).merge("id" => id).merge(changes.stringify_keys)
  end

  # Ogg pages with the right marks and position, and noise for sound.
  def ogg_opus(milliseconds, bytes: 2_000)
    page = ->(position, body) { "OggS".b + [ 0, 0, position, 1, 0, 0, 1, 255 ].pack("CCq<VVVCC") + body.b }
    page.(0, "OpusHead" + "\x01\x01") + page.(0, "x" * bytes) + page.(milliseconds * 48, "y" * 100)
  end

  def jpeg = "\xFF\xD8\xFF\xE0".b + "invented".b
  def tempfile(content) = Tempfile.new(binmode: true).tap { |file| file.write(content); file.flush }

  # An article that's already in the queue.
  def queued(article, run: NightRun.start!(worker_version: "1"), minutes: 60)
    select!(run, article) unless run.selection&.ranked(article)
    id = SecureRandom.uuid
    PackageStore.new(id:, run:, article:, manifest: example_manifest(id:, duration_ms: minutes * 60_000),
      audio: tempfile(ogg_opus(minutes * 60_000)), images: { "1.jpg" => tempfile(jpeg) }).save!
    article.reload.queue_entry
  end
end
