require "minitest/autorun"
require "webmock/minitest"
require "tmpdir"
require_relative "../lib/rsscast"

include Rsscast

# All the text here is invented: this repository is public.
module Invented
  LOG = ->(_) { }

  # Answers in turn, and remembers what it was asked.
  class FakeClaude
    attr_reader :asked

    def initialize(*answers)
      @answers, @asked = answers, []
    end

    def ask(system:, input:, schema:)
      @asked << { system:, input: }
      answer = @answers.shift or raise Claude::Error, "nothing left to say"
      answer = answer.call(input) if answer.is_a?(Proc)
      raise answer if answer.is_a?(Exception)
      Claude::Answer.new(data: answer, model: "test", tokens: 1)
    end
  end

  # A third of a second of sound for each word.
  class FakeVoice
    attr_reader :said

    def initialize = (@said, @lock = [], Mutex.new)
    def lanes = 2
    def wait_until_ready = nil

    def speak(voice, text)
      @lock.synchronize { @said << [ voice, text ] }
      "\1\0".b * (text.split.size * Voice::RATE / 3)
    end
  end

  def prose(words = 120) = Array.new(words) { |i| %w[the garden wall holds warmth long after dusk][i % 8] }.join(" ")
  def document(html, **) = Document.new(html, **)
  def summary(document) = document.blocks.map { |block| [ block.kind, block.text || block.src || block.html ] }
  def labels(quotes: [], speakers: [], clutter: []) = { "quotes" => quotes, "speakers" => speakers, "clutter" => clutter }
  def part(from, to, speaker) = { "from" => from, "to" => to, "speaker" => speaker }

  def script(html, data = nil, **rest)
    doc = document(html)
    Script.new(doc, Labels.new(doc, data), title: "On walls", author: "A. Writer", feed: "Example Weekly", **rest)
  end

  def spoken(script) = script.says.map { |say| [ say.voice, say.text ] }
end

class Minitest::Test
  include Invented
end
