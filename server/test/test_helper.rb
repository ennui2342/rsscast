ENV["RAILS_ENV"] ||= "test"
# Invented, and different, whatever the environment says.
ENV["WORKER_TOKEN"] = "test-worker-token-0123456789abcdefgh"
ENV["APP_TOKEN"] = "test-app-token-0123456789abcdefghijk"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require "minitest/mock"
Dir[File.join(__dir__, "support/*.rb")].each { |file| require file }

class ActiveSupport::TestCase
  include Factory
  include ActiveJob::TestHelper

  parallelize(workers: :number_of_processors)

  setup do
    @package_root = Rails.configuration.x.package_root = Pathname(Dir.mktmpdir("packages"))
  end

  teardown { FileUtils.rm_rf(@package_root) }

  def alerts_during
    log = StringIO.new
    old, Rails.logger = Rails.logger, ActiveSupport::Logger.new(log)
    yield
    log.string.scan(/\[Alert\] ([\w-]+):/).flatten
  ensure
    Rails.logger = old
  end
end

class ActionDispatch::IntegrationTest
  WORKER = { "Authorization" => "Bearer #{ENV['WORKER_TOKEN']}" }.freeze
  PHONE = { "Authorization" => "Bearer #{ENV['APP_TOKEN']}" }.freeze

  def json = JSON.parse(response.body)
end
