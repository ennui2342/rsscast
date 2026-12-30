# Sets aside what plainly can't be listened to, before Claude sees it. Returns why, or nil.
# Judging whether an article is any good is not its job.
class PreFilter
  CODE_SHARE = 0.3
  # A preview of a paid post can be long, so this counts at any length.
  PAID = /\bthis (post|article|episode) is for (paid|paying|premium) (subscribers|members)\b/i
  CUT_OFF = /\b(continue reading|read more|read the (full|rest)|read on|keep reading)\b|(\[…\]|\[\.\.\.\]|…|\.\.\.)\W*\z/i

  def self.reason(text, min_words:)
    return "empty" if text.word_count.zero? && text.code_word_count.zero?
    return "teaser" if text.ending.match?(PAID)
    return "code_heavy" if text.code_share > CODE_SHARE
    return if text.word_count >= min_words
    text.ending.match?(CUT_OFF) ? "teaser" : "too_short"
  end
end
