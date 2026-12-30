# Brings in new unread articles from the sources rsscast has been given, and notices those that
# have been read or starred in the meantime. It changes nothing in FreshRSS.
class Collector
  Result = Data.define(:added, :set_aside, :left, :unmatched)

  def initialize(client) = @client = client

  def run
    @added = @set_aside = @left = 0
    subscriptions = @client.subscriptions
    # A feed with its own brief keeps it, even inside a category that has another.
    covered, unmatched = Source.enabled.order(:kind, :id).map { |source| [ source, source.covers(subscriptions) ] }.partition { |_, feeds| feeds.any? }
    @source_for = covered.each_with_object({}) { |(source, feeds), map| feeds.each { |feed| map[feed.id] = source } }

    unread = covered.flat_map { |source, feeds| @client.unread_ids(source.stream(feeds)) }.uniq
    starred = unread.any? ? @client.starred_ids : []
    wanted = unread - starred

    update_known(wanted, starred, covered.map(&:first))
    add_new(wanted - Article.where(freshrss_id: wanted).pluck(:freshrss_id))
    Result.new(added: @added, set_aside: @set_aside, left: @left, unmatched: unmatched.map(&:first))
  end

  private

  # Only for sources that were actually fetched: a category that has been renamed says nothing
  # about whether its articles were read.
  def update_known(wanted, starred, sources)
    Article.candidates.where(source: sources).where.not(freshrss_id: wanted).find_each do |article|
      article.leave!(starred.include?(article.freshrss_id) ? "starred" : "read")
      @left += 1
    end
    Article.where(state: "left", freshrss_id: wanted).find_each(&:return!)
  end

  def add_new(ids)
    @client.items(ids) { |items| items.each { |item| add(item) } }
  end

  def add(item)
    source = @source_for[item.feed_id] or return
    text = ArticleText.new(item.html)
    url = tidy(item.url)
    reason = duplicate?(url) ? "duplicate" : PreFilter.reason(text, min_words: source.min_words)

    Article.create!(
      freshrss_id: item.id, source:, feed_title: item.feed_title, title: item.title.presence || "Untitled",
      author: item.author, url:, published_at: item.published_at, html: item.html,
      opening: text.opening, middle: text.middle, word_count: text.word_count, image_count: text.image_count,
      state: reason ? "set_aside" : "candidate", state_reason: reason
    )
    @added += 1
    @set_aside += 1 if reason
  end

  # Some feeds publish a post at its http address and again at its https one.
  def duplicate?(url)
    url && Article.exists?(url: %w[http https].map { |scheme| url.sub(/\Ahttps?/, scheme) })
  end

  # The same post often arrives with different tracking parameters.
  def tidy(url)
    uri = URI(url.to_s)
    return unless uri.is_a?(URI::HTTP)
    uri.fragment = nil
    kept = URI.decode_www_form(uri.query.to_s).reject { |name, _| name.start_with?("utm_") }
    uri.query = kept.any? ? URI.encode_www_form(kept) : nil
    uri.to_s
  rescue URI::InvalidURIError, ArgumentError
    nil
  end
end
