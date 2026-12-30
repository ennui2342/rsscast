# Marks in FreshRSS what was finished or skipped on the phone: at once, and hourly for any that
# FreshRSS wasn't there for. Each article is marked once, so marking it unread again sticks.
class MarkReadJob < ApplicationJob
  LATE = 3.hours

  limits_concurrency to: 1, key: "mark_read", duration: 10.minutes

  def perform
    articles = Article.to_mark_read
    return if articles.empty?

    client = FreshRss.from_env
    starred, others = articles.partition { |article| (@starred ||= client.starred_ids).include?(article.freshrss_id) }
    # Never touched, even once heard.
    settle(starred, "starred")
    client.mark_read(others.map(&:freshrss_id)) if others.any?
    settle(others, "read")
  rescue FreshRss::Error => e
    Rails.logger.warn("[MarkRead] #{e.message}")
    late = articles.count { |article| article.updated_at < LATE.ago }
    Alert.raise_signal("mark-read-failing", "#{late} articles heard over #{LATE.in_hours.to_i} hours ago couldn't be marked read: #{e.class}") if late.positive?
  end

  private

  def settle(articles, how) = Article.where(id: articles).update_all(in_freshrss: how)
end
