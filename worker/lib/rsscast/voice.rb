require "json"
require "net/http"

module Rsscast
  # The voice container: text in, sound out (worker/voice/server.py).
  class Voice
    class Error < StandardError; end
    class Unreachable < Error; end

    RATE = 24_000 # samples a second, 16-bit mono
    BYTES_PER_MS = RATE * 2 / 1000

    attr_reader :lanes

    # One more request at a time than it has processes, so that it never waits for the next.
    def initialize(url:, lanes: Integer(ENV.fetch("VOICE_PROCESSES", "1")) + 1)
      @url = URI("#{url}/speak")
      @lanes = lanes
    end

    def wait_until_ready(seconds: 180)
      give_up = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      begin
        request("af_heart", "Ready.")
      rescue Error
        raise if Process.clock_gettime(Process::CLOCK_MONOTONIC) > give_up
        sleep 2
        retry
      end
    end

    # It restarts if it runs out of memory, so one failure is given a second chance.
    def speak(voice, text)
      request(voice, text)
    rescue Unreachable
      wait_until_ready
      request(voice, text)
    end

    private

    def request(voice, text)
      response = Net::HTTP.start(@url.host, @url.port, open_timeout: 10, read_timeout: 600) do |http|
        http.post(@url.path, JSON.generate({ voice:, text: }), "Content-Type" => "application/json")
      end
      raise Error, "the voice answered #{response.code}: #{response.body.to_s[0, 200]}" unless response.is_a?(Net::HTTPSuccess)
      response.body.b
    rescue SystemCallError, SocketError, Timeout::Error, IOError => e
      raise Unreachable, "can't reach the voice (#{e.class})"
    end
  end
end
