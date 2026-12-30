class Api::Worker::RunsController < Api::Worker::BaseController
  def create
    run = NightRun.start!(worker_version: params[:version].to_s.presence)
    render json: { id: run.id, queue: queue_depth }, status: :created
  end

  def selection
    run = running_run(params[:id]) or return
    body = request.request_parameters
    Selection.record!(run:, prompt_version: params.require(:prompt_version).to_s, model: params.require(:model).to_s, answers: body["answers"])
    render json: { queue: queue_depth }, status: :created
  rescue Selection::Invalid => e
    problem(:unprocessable_content, e.message)
  end

  # `skipped` lists the articles that couldn't be voiced: {article_id, reason}.
  def finish
    run = NightRun.find(params[:id])
    status = params.require(:status)
    return problem(:unprocessable_content, "status must be finished or failed") unless %w[finished failed].include?(status)
    # Sent again because the first answer was lost.
    return render(json: { id: run.id, status: run.status }) if run.status == status
    return unless running_run(run.id)

    skipped = request.request_parameters["skipped"] || []
    unless skipped.is_a?(Array) && skipped.all? { |skip| skip.is_a?(Hash) && skip["article_id"].is_a?(Integer) && skip["reason"].is_a?(String) }
      return problem(:unprocessable_content, "skipped must list article_id and reason")
    end
    run.finish!(status:, error: params[:error].to_s.presence, skipped: skipped.map { |skip| skip.slice("article_id", "reason") })
    render json: { id: run.id, status: run.status }
  end
end
