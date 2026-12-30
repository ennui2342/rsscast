class Api::App::QueueController < Api::BaseController
  self.roles = %i[app]

  def show
    entries = QueueEntry.waiting.in_order.includes(:article, :package)
    render json: {
      # When the queue was last made, so the phone can say how old it is.
      made_at: NightRun.where(status: "finished").maximum(:finished_at),
      entries: entries.map { |entry| describe(entry) }
    }
  end

  private

  def describe(entry)
    package, article = entry.package, entry.article
    { id: package.id, title: article.title, author: article.author, feed: article.feed_title, url: article.url,
      description: entry.description, duration_ms: package.duration_ms, bytes: package.bytes, files: package.files }
  end
end
