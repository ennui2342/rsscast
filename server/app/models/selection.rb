# Claude's answer for one night, kept whole with its prompt version and model so that a change
# can be replayed against it.
class Selection < ApplicationRecord
  class Invalid < StandardError; end

  belongs_to :night_run
  belongs_to :profile, optional: true

  validates :prompt_version, :model, presence: true

  # `answers` is a list of {article_id, fits, rank, description, reason}. Any mistake rejects
  # all of it. An article that has left since the list was drawn up is not a mistake.
  def self.record!(run:, prompt_version:, model:, answers:)
    check!(answers)
    transaction do
      create!(night_run: run, profile: Profile.current, prompt_version:, model:, answers:).tap(&:apply!)
    end
  end

  def self.check!(answers)
    raise Invalid, "answers must be a list with something in it" unless answers.is_a?(Array) && answers.any?
    answers.each_with_index do |answer, i|
      mistake = mistake_in(answer)
      raise Invalid, "answer #{i}: #{mistake}" if mistake
    end

    ids = answers.pluck("article_id")
    raise Invalid, "an article appears twice" if ids.uniq.size != ids.size
    ranks = answers.pluck("rank").compact
    raise Invalid, "two articles share a rank" if ranks.uniq.size != ranks.size
    unknown = ids - Article.where(id: ids).pluck(:id)
    raise Invalid, "unknown articles: #{unknown.join(', ')}" if unknown.any?
  end

  def self.mistake_in(answer)
    return "not an object" unless answer.is_a?(Hash)
    rank = answer["rank"]
    if !answer["article_id"].is_a?(Integer) then "no article_id"
    elsif [ true, false ].exclude?(answer["fits"]) then "fits must be true or false"
    elsif !text?(answer["reason"]) then "no reason"
    elsif !answer["fits"] then "ranked but doesn't fit" if rank
    elsif !rank.is_a?(Integer) || !rank.between?(1, 1_000_000) then "fits, so rank must be a whole number from 1"
    elsif !text?(answer["description"]) then "ranked but has no description"
    end
  end

  def self.text?(value) = value.is_a?(String) && value.present?
  private_class_method :mistake_in, :text?

  def apply!
    # Voiced articles this selection doesn't mention go after the ones it does.
    QueueEntry.waiting.update_all(rank: nil)
    articles = Article.includes(:queue_entry).where(id: answers.pluck("article_id")).index_by(&:id)
    answers.each do |answer|
      article = articles.fetch(answer["article_id"])
      if article.queue_entry&.waiting?
        # Already voiced, so it stays, even if tonight's answer is that it doesn't fit.
        article.queue_entry.update!(answer.slice("rank", "description", "reason")) if answer["fits"]
      elsif article.state == "candidate" && !answer["fits"]
        article.set_aside!("does_not_fit", answer["reason"])
      end
    end
  end

  def ranked(article)
    answers.find { |answer| answer["article_id"] == article.id && answer["rank"] }
  end
end
