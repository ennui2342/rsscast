class Api::App::EventsController < Api::BaseController
  self.roles = %i[app]

  def create
    render json: { unknown: ListeningEvent.record!(request.request_parameters["events"]) }
  rescue ListeningEvent::Invalid => e
    problem(:unprocessable_content, e.message)
  end
end
