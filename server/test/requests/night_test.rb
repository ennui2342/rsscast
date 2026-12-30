require "test_helper"

# A whole night as the worker sees it, and the morning after as the phone does.
class NightTest < ActionDispatch::IntegrationTest
  def post_json(path, body) = post(path, params: body, as: :json, headers: WORKER)

  def upload(run, id, article, manifest: example_manifest(id:), audio: ogg_opus(3_532_620), images: { "1.jpg" => jpeg })
    file = ->(name, content) { Rack::Test::UploadedFile.new(StringIO.new(content), "application/octet-stream", true, original_filename: name) }
    put "/api/worker/runs/#{run}/packages/#{id}", headers: WORKER,
      params: { article_id: article.id, manifest: manifest.to_json, audio: file.("audio.ogg", audio), images: images.map { |name, content| file.(name, content) } }
  end

  def start_run
    post_json "/api/worker/runs", version: "1.20270115.1"
    json["id"]
  end

  test "from candidates to the phone" do
    Profile.create!(body: "Likes walls")
    good, list = article(title: "On walls"), article(title: "Ten best trowels")

    run = start_run
    assert_response :created
    assert_equal({ "depth_ms" => 0, "target_ms" => 270 * 60_000, "needed_ms" => 270 * 60_000 }, json["queue"])

    get "/api/worker/candidates", headers: WORKER
    assert_equal [ "Likes walls", 0, [ good.id, list.id ] ], [ json["profile"], json["omitted"], json["candidates"].pluck("id").sort ]
    assert_equal %w[author brief feed id image_count middle opening published_at queued title word_count], json["candidates"].first.keys.sort

    post_json "/api/worker/runs/#{run}/selection", prompt_version: "1", model: "test", answers: [ answer(good, 1), answer(list, nil) ]
    assert_response :created
    assert_equal "set_aside", list.reload.state

    get "/api/worker/articles/#{good.id}", headers: WORKER
    assert_equal [ good.html, "Example Weekly" ], json.values_at("html", "feed")

    get "/api/app/queue", headers: PHONE
    assert_equal({ "made_at" => nil, "entries" => [] }, json)

    id = SecureRandom.uuid
    upload(run, id, good)
    assert_response :created, response.body
    assert_equal 3_532_620, json["queue"]["depth_ms"]
    post_json "/api/worker/runs/#{run}/finish", status: "finished"
    assert_equal "finished", json["status"]

    get "/api/app/queue", headers: PHONE
    assert json["made_at"]
    entry = json["entries"].sole
    assert_equal [ id, "On walls", "About On walls", 3_532_620 ], entry.values_at("id", "title", "description", "duration_ms")

    get "/api/app/packages/#{id}/manifest", headers: PHONE
    assert_equal example_manifest(id:), json

    entry["files"].each do |file|
      get "/api/app/packages/#{id}/files/#{file['name']}", headers: PHONE
      assert_equal [ 200, file["type"], file["bytes"], file["sha256"] ],
        [ response.status, response.media_type, response.body.bytesize, Digest::SHA256.hexdigest(response.body) ]
    end
  end

  test "the worker's token can replace the settings" do
    put "/api/worker/settings", params: Rails.root.join("config/settings.example.yml").read, headers: WORKER.merge("Content-Type" => "application/yaml")
    assert_equal [ 200, 2, 2 ], [ response.status, json["sources"], Source.enabled.count ]
    put "/api/worker/settings", params: "profile: x", headers: WORKER.merge("Content-Type" => "application/yaml")
    assert_equal [ 422, "the file needs a list of sources" ], [ response.status, json["error"] ]
  end

  test "a download can carry on from where it stopped" do
    package = queued(article).package
    get "/api/app/packages/#{package.id}/files/audio.ogg", headers: PHONE.merge("Range" => "bytes=2000-")
    assert_response :partial_content
    assert_equal PackageStore.path(package, "audio.ogg").binread[2000..], response.body
    assert_match "bytes 2000-", response.headers["content-range"]
  end

  test "only a package's own files can be fetched" do
    package = queued(article).package
    PackageStore.root.join("secret.txt").write("no")
    %w[secret.txt ..%2Fsecret.txt ..%2F..%2Fsecret.txt 2.jpg manifest.json].each do |name|
      get "/api/app/packages/#{package.id}/files/#{name}", headers: PHONE
      assert_response :not_found, name
    end
    get "/api/app/packages/nonsense/manifest", headers: PHONE
    assert_response :not_found
  end

  test "a package sent twice is taken once, and its id can't be used for another article" do
    a, b = article, article
    run = start_run
    select!(NightRun.find(run), a, b)
    id = SecureRandom.uuid
    2.times { upload(run, id, a) }
    assert_response :ok
    assert_equal 1, Package.count
    upload(run, id, b)
    assert_response :conflict
  end

  test "bad uploads are refused with the reason" do
    a = article
    run = start_run
    select!(NightRun.find(run), a)
    upload(run, "not-a-uuid", a)
    assert_response :unprocessable_content
    upload(run, SecureRandom.uuid, a, images: {})
    assert_equal [ 422, "images missing: 1.jpg" ], [ response.status, json["error"] ]
    id = SecureRandom.uuid
    put "/api/worker/runs/#{run}/packages/#{id}", headers: WORKER, params: { article_id: a.id, manifest: "{", audio: "text" }
    assert_response :unprocessable_content
    put "/api/worker/runs/#{run}/packages/#{id}", headers: WORKER, params: { article_id: a.id }
    assert_response :bad_request
    assert_equal 0, QueueEntry.count
  end

  test "a run that has finished or been replaced can't change anything" do
    a = article
    first = start_run
    second = start_run
    assert_equal "superseded", NightRun.find(first).status
    post_json "/api/worker/runs/#{first}/selection", prompt_version: "1", model: "test", answers: [ answer(a, 1) ]
    assert_response :conflict
    2.times { post_json "/api/worker/runs/#{second}/finish", status: "finished" }
    assert_response :ok
    post_json "/api/worker/runs/#{second}/finish", status: "failed"
    assert_response :conflict
    upload(second, SecureRandom.uuid, a)
    assert_response :conflict
  end

  test "an article that keeps failing is dropped on the third night" do
    a = article
    3.times do
      assert_equal "candidate", a.reload.state
      run = start_run
      post_json "/api/worker/runs/#{run}/finish", status: "finished", skipped: [ { article_id: a.id, reason: "no sound" } ]
      assert_response :ok
    end
    assert_equal [ "set_aside", "could_not_be_voiced", "no sound" ], a.reload.slice(:state, :state_reason, :state_detail).values
    assert_equal [ { "article_id" => a.id, "reason" => "no sound" } ], NightRun.last.skipped
  end

  test "a selection with a mistake is refused with the reason" do
    run = start_run
    post_json "/api/worker/runs/#{run}/selection", prompt_version: "1", model: "test", answers: [ answer(article, 1, rank: "first") ]
    assert_equal [ 422, true ], [ response.status, json["error"].include?("rank") ]
    post_json "/api/worker/runs/#{run}/selection", answers: []
    assert_response :bad_request
  end

  test "candidates are the queue, then the newest, up to a limit" do
    waiting = queued(article(title: "Waiting", created_at: 20.days.ago)).article
    article(title: "Too old", created_at: 15.days.ago)
    article(title: "Read").leave!("read")
    article(title: "Off", source: source(name: "off", enabled: false))
    older, newer = article(published_at: 2.days.ago), article(published_at: 1.day.ago)
    stub_const(Api::Worker::CandidatesController, :LIMIT, 2) { get "/api/worker/candidates", headers: WORKER }
    assert_equal [ [ waiting.id, true ], [ newer.id, false ] ], json["candidates"].map { |each| each.values_at("id", "queued") }
    assert_equal 1, json["omitted"]
    get "/api/worker/candidates", headers: WORKER
    assert_equal [ waiting.id, newer.id, older.id ], json["candidates"].pluck("id")
  end

  test "a busy source can't crowd out the others" do
    quiet = article(title: "Quiet", source: source(name: "quiet"), published_at: 9.days.ago)
    busy = Array.new(4) { |i| article(source: source(name: "busy"), published_at: i.hours.ago) }
    stub_const(Api::Worker::CandidatesController, :LIMIT, 3) { get "/api/worker/candidates", headers: WORKER }
    assert_equal [ quiet, *busy.first(2) ].map(&:id).sort, json["candidates"].pluck("id").sort
  end

  test "neither tokens nor anything about articles reaches the log" do
    log = StringIO.new
    old, Rails.logger = Rails.logger, ActiveSupport::Logger.new(log)
    ActionController::Base.logger, controller = Rails.logger, ActionController::Base.logger
    ActionController::API.logger, api = Rails.logger, ActionController::API.logger
    a = article(title: "A telling title")
    run = start_run
    post_json "/api/worker/runs/#{run}/selection", prompt_version: "1", model: "test", answers: [ answer(a, 1, reason: "Tellingly") ]
    id = SecureRandom.uuid
    upload(run, id, a, manifest: example_manifest(id:, title: "A telling title"))
    assert_response :created
    [ ENV["WORKER_TOKEN"], "telling", "Tellingly" ].each { |secret| assert_no_match secret, log.string.lines.grep(/Parameters/).join }
    assert_match "FILTERED", log.string
  ensure
    Rails.logger = old
    ActionController::Base.logger = controller
    ActionController::API.logger = api
  end
end
