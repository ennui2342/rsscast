require "test_helper"

class AccessTest < ActionDispatch::IntegrationTest
  ID = "0b7c0000-0000-4000-8000-000000000000"
  WORKER_ONLY = [ [ :put, "/api/worker/settings" ], [ :get, "/api/worker/candidates" ], [ :get, "/api/worker/articles/1" ], [ :post, "/api/worker/runs" ],
    [ :post, "/api/worker/runs/1/selection" ], [ :post, "/api/worker/runs/1/finish" ], [ :put, "/api/worker/runs/1/packages/#{ID}" ] ].freeze
  APP_ONLY = [ [ :get, "/api/app/queue" ], [ :post, "/api/app/events" ], [ :get, "/api/app/packages/#{ID}/manifest" ], [ :get, "/api/app/packages/#{ID}/files/audio.ogg" ] ].freeze

  test "the lists above are every route there is" do
    # Compared as method and controller action, so a new endpoint must be added here.
    listed = (WORKER_ONLY + APP_ONLY).map { |verb, path| Rails.application.routes.recognize_path(path, method: verb).values_at(:controller, :action) }
    routed = Rails.application.routes.routes.map { |route| route.defaults.values_at(:controller, :action) }.select { |c, _| c&.match?(%r{\Aapi/(worker|app)/}) }
    assert_equal routed.uniq.sort, listed.uniq.sort
  end

  test "nothing is open without a token" do
    [ nil, "", "wrong", "Bearer ", ENV["WORKER_TOKEN"][0..-2] ].each do |token|
      (WORKER_ONLY + APP_ONLY + [ [ :get, "/api/version" ] ]).each do |verb, path|
        public_send(verb, path, headers: token ? { "Authorization" => "Bearer #{token}" } : {})
        assert_response :unauthorized, "#{verb} #{path} with #{token.inspect}"
      end
    end
  end

  test "neither token can do what the other does" do
    WORKER_ONLY.each { |verb, path| public_send(verb, path, headers: PHONE); assert_response :forbidden, path }
    APP_ONLY.each { |verb, path| public_send(verb, path, headers: WORKER); assert_response :forbidden, path }
    assert_equal 0, NightRun.count
  end

  test "both can ask for the version" do
    [ WORKER, PHONE ].each do |headers|
      get "/api/version", headers: headers
      assert_equal({ "version" => "dev", "manifest_schema" => 1 }, json)
    end
  end

  test "the server won't start with missing, short or shared tokens" do
    ApiTokens.check!
    good = ENV.to_h.slice("WORKER_TOKEN", "APP_TOKEN")
    [ [ "WORKER_TOKEN", nil ], [ "APP_TOKEN", "short" ], [ "APP_TOKEN", good["WORKER_TOKEN"] ] ].each do |name, value|
      ENV[name] = value
      assert_raises(RuntimeError) { ApiTokens.check! }
    ensure
      ENV.update(good)
    end
  end

  test "an unset token never matches" do
    ENV["APP_TOKEN"], old = "", ENV["APP_TOKEN"]
    assert_nil ApiTokens.role_for("")
  ensure
    ENV["APP_TOKEN"] = old
  end

  test "health checks need no token, and readiness covers storage" do
    get "/up"
    assert_response :ok
    get "/ready"
    assert_equal [ 200, [] ], [ response.status, json["failed"] ]
    PackageStore.stub(:writable?, false) { get "/ready" }
    assert_equal [ 503, [ "storage" ] ], [ response.status, json["failed"] ]
  end
end
