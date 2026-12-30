class Api::App::EventsController < Api::BaseController
  self.roles = %i[app]

  def create
    unknown = ListeningEvent.record!(request.request_parameters["events"])
    MarkReadJob.perform_later
    render json: { unknown: }
  rescue ListeningEvent::Invalid => e
    problem(:unprocessable_content, e.message)
  end
end
