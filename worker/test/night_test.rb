require_relative "test_helper"

# A whole night against a stand-in server, with real audio encoding.
class NightTest < Minitest::Test
  class FakeServer
    attr_reader :uploads, :finished, :selection

    def initialize(articles, needed: 200_000, schema: 1, queued: [])
      @articles, @needed, @schema, @queued, @uploads = articles, needed, schema, queued, []
    end

    def version = { "version" => "1", "manifest_schema" => @schema }
    def start_run(_) = { "id" => 7 }
    def queue = { "queue" => { "needed_ms" => @needed, "target_ms" => 16_200_000 } }

    def candidates
      queue.merge("profile" => "P", "omitted" => 0, "candidates" => @articles.map { |id, html|
        { "id" => id, "title" => "Title #{id}", "feed" => "F", "brief" => "B", "word_count" => html.split.size, "queued" => @queued.include?(id), "opening" => "", "middle" => "" } })
    end

    def article(id) = { "id" => id, "title" => "Title #{id}", "author" => nil, "feed" => "F", "url" => "https://example.com/#{id}", "html" => @articles.fetch(id) }

    def select(_, selection)
      @selection = selection
      queue
    end

    def upload(run, article_id:, manifest:, audio:, images:)
      length = `ffprobe -v error -show_entries format=duration -of csv=p=0 #{audio}`.to_f * 1000
      @uploads << { run:, article_id:, manifest:, length:, images: images.transform_values { |path| File.size(path) } }
      @needed = [ @needed - manifest["duration_ms"], 0 ].max
      queue
    end

    def finish(run, **result) = @finished = result.merge(run:)
  end

  def night(server, *claude, voice: FakeVoice.new, minutes: 60)
    @log = []
    Night.new(server:, claude: FakeClaude.new(*claude), voice:, minutes:, log: ->(line) { @log << line }).run
  end

  def rank(*ids) = { "ranked" => ids.map { |id| { "id" => id, "description" => "About #{id}", "reason" => "Good" } }, "unsuitable" => [] }

  def test_makes_packages_in_order_until_the_queue_is_full
    # 400 words come to a little over 133 seconds, so two fill it.
    server = FakeServer.new((1..4).to_h { |id| [ id, "<p>#{prose(400)}</p>" ] })
    night(server, rank(3, 1, 2, 4), labels, labels)
    assert_equal [ 3, 1 ], server.uploads.map { |upload| upload[:article_id] }
    assert_equal [ "finished", [], 7 ], server.finished.values_at(:status, :skipped, :run)

    manifest = server.uploads.first[:manifest]
    assert_equal [ 1, "Title 3", "About 3", "https://example.com/3" ], manifest.values_at("schema", "title", "description", "url")
    assert_in_delta manifest["duration_ms"], server.uploads.first[:length], 100
    assert_equal [ [ "section", 0 ], [ "text", nil ] ], manifest["items"].map { |item| [ item["kind"], item["t"].zero? ? 0 : nil ] }
    refute manifest.key?("author")
  end

  def test_articles_already_queued_are_ranked_but_not_made_again
    server = FakeServer.new({ 1 => "<p>#{prose}</p>", 2 => "<p>#{prose}</p>" }, queued: [ 1 ])
    night(server, rank(1, 2), labels)
    assert_equal [ 2 ], server.uploads.map { |upload| upload[:article_id] }
  end

  def test_one_bad_article_costs_only_itself
    server = FakeServer.new({ 1 => "<p>Too little</p>", 2 => "<p>#{prose}</p>" })
    night(server, rank(1, 2), labels)
    assert_equal [ 2 ], server.uploads.map { |upload| upload[:article_id] }
    assert_equal [ "finished", 1 ], [ server.finished[:status], server.finished[:skipped].first[:article_id] ]
  end

  def test_a_night_where_nothing_works_has_failed
    broken = FakeVoice.new.tap { |voice| def voice.speak(*) = raise(Voice::Error, "no voice") }
    server = FakeServer.new({ 1 => "<p>#{prose}</p>" })
    assert_raises(Night::Failed) { night(server, rank(1), labels, voice: broken) }
    assert_equal [ "failed", [ { article_id: 1, reason: "Error: no voice" } ] ], server.finished.values_at(:status, :skipped)
  end

  def test_silence_where_there_should_be_speech_is_caught
    silent = FakeVoice.new.tap { |voice| def voice.speak(*) = "".b }
    server = FakeServer.new({ 1 => "<p>#{prose}</p>" })
    assert_raises(Night::Failed) { night(server, rank(1), labels, voice: silent) }
    assert_match "words a minute", server.finished[:skipped].first[:reason]
  end

  def test_an_article_too_long_for_the_time_left_waits_and_a_shorter_one_is_made
    server = FakeServer.new({ 1 => "<p>#{prose(4000)}</p>", 2 => "<p>#{prose(100)}</p>" })
    night(server, rank(1, 2), labels, minutes: 5)
    assert_equal [ 2 ], server.uploads.map { |upload| upload[:article_id] }
    assert_empty server.finished[:skipped]
  end

  def test_running_out_of_time_part_way_is_nobodys_fault
    times = [ 0, 0, 0 ]
    server = FakeServer.new({ 1 => "<p>#{prose}</p>" })
    Night.new(server:, claude: FakeClaude.new(rank(1), labels), voice: FakeVoice.new, minutes: 60, log: LOG, clock: -> { times.shift || 3_600 }).run
    assert_equal [ [], "finished", [] ], [ server.uploads, *server.finished.values_at(:status, :skipped) ]
  end

  def test_failures_before_any_article_are_reported
    server = FakeServer.new({ 1 => "<p>#{prose}</p>" })
    assert_raises(Claude::LoginFailed) { night(server, Claude::LoginFailed.new("dead")) }
    assert_equal "failed", server.finished[:status]
    assert_raises(Night::Failed) { night(FakeServer.new({}, schema: 2)) }
  end

  def test_an_empty_night_is_a_good_one
    server = FakeServer.new({})
    night(server)
    assert_equal "finished", server.finished[:status]
  end
end
