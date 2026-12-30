class Api::Worker::CandidatesController < Api::Worker::BaseController
  LIMIT = 100

  # Everything in the queue, then the newest others. `omitted` says how many didn't fit.
  def index
    queued = Article.queued.includes(:source).to_a
    others = Article.selectable.where.not(id: queued).includes(:source).order(created_at: :desc, published_at: :desc, id: :desc)
    total = others.count
    others = others.limit([ LIMIT - queued.size, 0 ].max).to_a

    render json: {
      profile: Profile.current&.body,
      queue: queue_depth,
      omitted: total - others.size,
      candidates: queued.map { |article| candidate(article, true) } + others.map { |article| candidate(article, false) }
    }
  end

  private

  def candidate(article, queued)
    article.slice(:id, :title, :author, :published_at, :word_count, :image_count, :opening, :middle)
      .merge(feed: article.feed_title, brief: article.source.brief, queued:)
  end
end
