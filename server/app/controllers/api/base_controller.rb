class Api::BaseController < ApplicationController
  include ActionController::HttpAuthentication::Token::ControllerMethods

  wrap_parameters false
  class_attribute :roles, default: []
  before_action :authenticate

  rescue_from(ActiveRecord::RecordNotFound) { problem(:not_found, "not found") }
  rescue_from(ActionController::ParameterMissing) { |e| problem(:bad_request, "#{e.param} is missing") }

  private

  def authenticate
    role = authenticate_with_http_token { |token, _| ApiTokens.role_for(token) }
    if role.nil?
      request_http_token_authentication("rsscast", { error: "a valid token is needed" }.to_json)
    elsif roles.exclude?(role)
      problem(:forbidden, "this token can't do that")
    end
  end

  def problem(status, message) = render(json: { error: message }, status:)
end
