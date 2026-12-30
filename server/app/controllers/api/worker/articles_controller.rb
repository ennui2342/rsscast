class Api::Worker::ArticlesController < Api::Worker::BaseController
  def show
    article = Article.selectable.find(params[:id])
    render json: article.slice(:id, :title, :author, :url, :published_at, :html).merge(feed: article.feed_title)
  end
end
