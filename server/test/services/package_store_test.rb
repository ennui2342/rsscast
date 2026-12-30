require "test_helper"

class PackageStoreTest < ActiveSupport::TestCase
  setup do
    @article = article
    @run = NightRun.start!(worker_version: "1")
    select!(@run, @article)
  end

  def store(id: SecureRandom.uuid, manifest: example_manifest(id:), audio: ogg_opus(3_532_620), images: { "1.jpg" => jpeg }, run: @run)
    PackageStore.new(id:, run:, article: @article, manifest:, audio: tempfile(audio), images: images.transform_values { |i| tempfile(i) })
  end

  def on_disk = PackageStore.root.glob("**/*").select(&:file?).map { |path| path.relative_path_from(PackageStore.root).to_s }.sort

  def assert_refused(message, **changes)
    assert_match message, assert_raises(PackageStore::Invalid) { store(**changes).save! }.message
    assert_equal [ 0, 0 ], [ Package.count, QueueEntry.count ]
    assert_empty on_disk
  end

  test "puts the files in place, then the article in the queue" do
    package = store.save!
    assert_equal %W[#{package.id}/1.jpg #{package.id}/audio.ogg], on_disk
    assert_equal [ [ "audio.ogg", "audio/ogg" ], [ "1.jpg", "image/jpeg" ] ], package.files.map { |file| file.values_at("name", "type") }
    assert_equal Digest::SHA256.hexdigest(jpeg), package.file("1.jpg")["sha256"]
    entry = QueueEntry.sole
    assert_equal [ package, 1, "About On walls", "Because" ], [ entry.package, entry.rank, entry.description, entry.reason ]
  end

  test "refuses anything incomplete or wrong, and leaves nothing behind" do
    assert_refused "images missing: 1.jpg", images: {}
    assert_refused "not in the manifest: 2.jpg", images: { "1.jpg" => jpeg, "2.jpg" => jpeg }
    assert_refused "isn't the kind of image", images: { "1.jpg" => "<svg>" }
    assert_refused "isn't Ogg Opus", audio: "ID3 something else"
    assert_refused "the audio is 60000 ms long", audio: ogg_opus(60_000)
    assert_refused "id isn't the package's", manifest: example_manifest
    assert_refused "nothing is read aloud", manifest: example_manifest(items: [ { kind: "section", t: 0, text: "A" }.stringify_keys ])
  end

  test "audio cut short in the upload is noticed" do
    assert_refused "ms long|isn't Ogg Opus".then { |either| Regexp.new(either) }, audio: ogg_opus(3_532_620)[0, 1_500]
  end

  test "refuses an article this run didn't choose" do
    assert_refused "wasn't chosen", run: NightRun.start!(worker_version: "1")
  end

  test "if the files can't be moved into place, nothing joins the queue" do
    PackageStore.stub(:directory, PackageStore.root.join("missing/place")) do
      assert_raises(Errno::ENOENT) { store.save! }
    end
    assert_equal [ 0, 0 ], [ Package.count, QueueEntry.count ]
    assert_empty on_disk
  end

  test "an article that has just been read elsewhere doesn't rejoin" do
    pending = store
    Article.find(@article.id).leave!("read")
    assert_raises(PackageStore::Conflict) { pending.save! }
    assert_empty on_disk
  end

  test "a new package for the same article replaces the old one" do
    store.save!
    newer = store.save!
    assert_equal [ newer ], Package.all.to_a
    assert_equal newer, QueueEntry.sole.package
    assert on_disk.all? { |path| path.start_with?(newer.id) }
  end

  test "pruning removes what left long ago and what was never finished, and nothing else" do
    kept = store.save!
    old = queued(article(title: "Old")).tap { |entry| entry.update!(left_at: 15.days.ago, left_reason: "read") }
    recent = queued(article(title: "Recent")).tap { |entry| entry.update!(left_at: 1.day.ago, left_reason: "read") }
    old_package = old.package_id
    stray = PackageStore.root.join("stray").tap(&:mkdir)
    cut_off = PackageStore.staging.join("cut-off").tap(&:mkdir)
    [ stray, cut_off ].each { |path| path.utime(2.days.ago.to_time, 2.days.ago.to_time) }
    under_way = PackageStore.staging.join("under-way").tap(&:mkdir)

    PrunePackagesJob.perform_now
    assert_equal [ kept.id, recent.package_id ].sort, Package.ids.sort
    assert_not PackageStore.directory(old_package).exist?
    assert_equal [ false, false, true ], [ stray, cut_off, under_way ].map(&:exist?)

    # With no files to come back to, it starts again as a candidate.
    old.article.tap { |a| a.update!(state: "left") }.reload.return!
    assert_nil QueueEntry.find_by(id: old.id)
  end
end
