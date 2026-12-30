require "digest"

module Rsscast
  # A voice for each person quoted. It's worked out from their name and the feed, so the same
  # person sounds the same in every article without anything being stored.
  class Voices
    NARRATOR = "bf_emma"
    FEMALE = %w[af_heart bf_isabella af_bella].freeze
    MALE = %w[bm_george bm_fable am_michael am_fenrir].freeze
    UNNAMED = "bm_george"

    def initialize(feed)
      @feed = feed
      @voices = {}
    end

    def for(speaker, gender)
      return UNNAMED unless speaker
      @voices[key(speaker)] ||= begin
        pool = { "female" => FEMALE, "male" => MALE }.fetch(gender, FEMALE + MALE)
        pool[Digest::SHA256.hexdigest("#{@feed}\n#{key(speaker)}")[0, 8].hex % pool.size]
      end
    end

    private

    def key(speaker) = speaker.downcase.delete_prefix("@").strip
  end
end
