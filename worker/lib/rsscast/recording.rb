require "open3"

module Rsscast
  # Speaks a script into one Ogg Opus file and notes when each item starts.
  class Recording
    class Error < StandardError; end
    class OutOfTime < StandardError; end

    # Slower or faster than any real reading, so something went wrong.
    PLAUSIBLE_WPM = 80..320

    attr_reader :items, :duration_ms

    def initialize(script, voice:, path:, time_left: -> { true })
      @script, @voice, @path, @time_left = script, voice, path, time_left
      @items = []
      @bytes = 0
    end

    def make!
      raw = "#{@path}.pcm"
      File.open(raw, "wb") { |file| write(file) }
      @duration_ms = @bytes / Voice::BYTES_PER_MS
      check_pace
      encode(raw)
      self
    ensure
      File.delete(raw) if raw && File.exist?(raw)
    end

    private

    def write(file)
      # A batch at a time, spoken in parallel, so little sound is held in memory.
      @script.steps.each_slice(@voice.lanes * 16) do |steps|
        raise OutOfTime unless @time_left.call
        sounds = speak(steps.grep(Script::Say))
        steps.each do |step|
          case step
          when Script::Mark then @items << { "kind" => step.item[:kind], "t" => @bytes / Voice::BYTES_PER_MS }.merge(step.item.transform_keys(&:to_s))
          when Script::Pause then @bytes += file.write("\0" * (step.ms * Voice::BYTES_PER_MS))
          when Script::Say then @bytes += file.write(sounds.fetch(step))
          end
        end
      end
    end

    def speak(says)
      waiting = Queue.new
      says.uniq.each { |say| waiting << say }
      waiting.close
      sounds = {}
      lock = Mutex.new
      threads = Array.new(@voice.lanes) do
        Thread.new do
          Thread.current.report_on_exception = false
          while (say = waiting.pop)
            sound = @voice.speak(say.voice, say.text)
            lock.synchronize { sounds[say] = sound }
          end
        end
      end
      threads.each(&:value)
      sounds
    ensure
      threads&.each(&:kill)
    end

    def check_pace
      silence = @script.steps.grep(Script::Pause).sum(&:ms)
      minutes = (@duration_ms - silence) / 60_000.0
      pace = minutes.positive? ? @script.words / minutes : 0
      raise Error, "it came out at #{pace.round} words a minute" if @script.words > 50 && !PLAUSIBLE_WPM.cover?(pace)
    end

    def encode(raw)
      _, err, status = Open3.capture3("ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "s16le", "-ar", Voice::RATE.to_s, "-ac", "1", "-i", raw,
        "-c:a", "libopus", "-b:a", "32k", "-application", "voip", "-map_metadata", "-1", "-f", "ogg", @path)
      raise Error, "ffmpeg failed: #{err[0, 200]}" unless status.success?
    end
  end
end
