require "fileutils"
require "securerandom"
require "tmpdir"

module Rsscast
  # One night: choose, then make packages until the queue is full or time runs out.
  class Night
    MANIFEST_SCHEMA = 1
    # Minutes of work for each thousand words, to tell whether an article can be finished in time.
    # Starts cautious and is replaced by what tonight's articles really took.
    MINUTES_PER_THOUSAND_WORDS = 3.0

    class Failed < StandardError; end

    def initialize(server:, claude:, voice:, log:, minutes: 140, version: "dev", clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, pictures: Pictures)
      @server, @claude, @voice, @log, @version, @clock, @pictures = server, claude, voice, log, version, clock, pictures
      @deadline = clock.call + minutes * 60
      @pace = MINUTES_PER_THOUSAND_WORDS
      @made, @skipped = [], []
    end

    def run
      schema = @server.version["manifest_schema"]
      raise Failed, "the server wants package format #{schema}, and this makes #{MANIFEST_SCHEMA}" unless schema == MANIFEST_SCHEMA
      @run = @server.start_run(@version)["id"]
      work
      raise Failed, "none of the #{@skipped.size} articles tried could be made" if @made.empty? && @skipped.any?
      @server.finish(@run, status: "finished", skipped: @skipped)
      @log.call("finished: #{@made.size} made, #{@skipped.size} skipped, #{(@needed / 60_000.0).round} minutes still wanted")
    rescue StandardError => e
      report(e)
      raise
    end

    private

    def work
      offer = @server.candidates
      @needed = offer.dig("queue", "needed_ms")
      return @log.call("nothing to choose from") if offer["candidates"].empty?
      @log.call("#{offer['candidates'].size} candidates, #{offer['omitted']} more left out; #{@needed / 60_000} minutes wanted")

      selection = Selector.new(@claude, log: @log).select(offer, today: Time.now)
      @needed = @server.select(@run, selection).dig("queue", "needed_ms")
      queued = offer["candidates"].select { |candidate| candidate["queued"] }.map { |candidate| candidate["id"] }
      words = offer["candidates"].to_h { |candidate| [ candidate["id"], candidate["word_count"] ] }

      @voice.wait_until_ready if @needed.positive?
      selection[:answers].select { |answer| answer[:fits] && !queued.include?(answer[:article_id]) }.each do |answer|
        break unless @needed.positive?
        # Too long for the time left: a shorter one further down may still fit.
        next if words[answer[:article_id]] / 1000.0 * @pace * 60 > @deadline - @clock.call
        make(answer)
      end
    end

    def make(answer)
      id = answer[:article_id]
      began = @clock.call
      article = @server.article(id)
      Dir.mktmpdir do |directory|
        package = Package.new(article, answer[:description], directory:, claude: @claude, voice: @voice, log: @log, pictures: @pictures, time_left: -> { @clock.call < @deadline }).make!
        queue = @server.upload(@run, article_id: id, manifest: package.manifest, audio: package.audio, images: package.images)
        @needed = queue.dig("queue", "needed_ms")
        minutes = (@clock.call - began) / 60
        @pace = [ minutes / (package.words / 1000.0), 0.5 ].max if package.words.positive?
        @made << id
        @log.call("article #{id}: #{(package.manifest['duration_ms'] / 60_000.0).round(1)} minutes of audio in #{minutes.round(1)}")
      end
    rescue Recording::OutOfTime
      @log.call("article #{id}: stopped, out of time")
    rescue Claude::LoginFailed, Server::Unreachable
      raise
    rescue StandardError => e
      # One article costs only itself. The reason goes to the server, which gives up on the third night.
      @log.call("article #{id}: skipped, #{e.class}: #{e.message}")
      @skipped << { article_id: id, reason: "#{e.class.name.split('::').last}: #{e.message}"[0, 300] }
    end

    def report(error)
      @server.finish(@run, status: "failed", error: "#{error.class}: #{error.message}"[0, 500], skipped: @skipped) if @run
    rescue Server::Error => e
      @log.call("couldn't tell the server: #{e.message}")
    end
  end
end
