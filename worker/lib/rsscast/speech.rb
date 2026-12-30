module Rsscast
  # The only changes ever made to an article's words on their way to the voice, so that symbols
  # can be said. The app shows the original.
  module Speech
    EMOJI = /[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200B}-\u{200D}\u{2060}\u{FEFF}]/

    CHANGES = [
      [ EMOJI, "" ],
      [ %r{https?://(?:www\.)?([\w.-]+\w)[^\s?)\]]*(\?\S*)?}, '\1' ],                      # a web address: just the site
      [ %r{\(\$([\d.,]+)/\$([\d.,]+)\)}, '($\1 and $\2)' ],
      [ /(?<![\w&])#(?=\d)/, "number " ],
      [ /(?<!\S)@(?=\w)/, "" ],
      [ /\s*(?:→|->|=>)\s*/, " to " ],
      [ /\[(?:…|\.\.\.)\]/, "…" ],
      [ /[*_]{2,}|(?<!\S)[*_](?=\w)|(?<=\w)[*_](?!\S)/, "" ],
      [ /\s+/, " " ]
    ].freeze

    def self.speakable(text)
      text = CHANGES.reduce(text) { |result, (from, to)| result.gsub(from, to) }.strip
      return "" unless text.match?(/[[:alnum:]]/)
      text.match?(/[.!?:;”"’')…]\z/) ? text : "#{text}."
    end
  end
end
