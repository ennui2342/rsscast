# Takes in a package from the night worker. Either all of it arrives and it joins the queue, or
# nothing changes: files are written to a staging directory, checked, and moved into place inside
# the database transaction.
class PackageStore
  class Invalid < StandardError; end
  class Conflict < StandardError; end

  MAX_AUDIO = 250.megabytes
  MAX_IMAGE = 10.megabytes
  MAX_IMAGES = 300
  MAX_MANIFEST = 10.megabytes
  LENGTH_TOLERANCE_MS = 1_000
  # Long enough for a phone that hasn't synced, or for an article to be marked unread again.
  KEEP_AFTER_LEAVING = 14.days
  STAGING_LIFE = 1.day
  IMAGE_TYPES = { "jpg" => "image/jpeg", "png" => "image/png", "webp" => "image/webp" }.freeze

  class << self
    def root = Rails.configuration.x.package_root
    def staging = root.join("incoming")
    def directory(id) = root.join(id)
    def path(package, name) = directory(package.id).join(name)
    def delete(id) = FileUtils.rm_rf(directory(id))

    def writable?
      FileUtils.mkdir_p(staging)
      staging.writable?
    rescue SystemCallError
      false
    end

    def prune!
      gone = QueueEntry.where(left_at: ..KEEP_AFTER_LEAVING.ago).where.not(package_id: nil).includes(:package).to_a
      gone.each do |entry|
        package = entry.package
        QueueEntry.transaction do
          entry.update!(package: nil)
          package.destroy!
        end
      end
      return gone.size unless root.exist?

      # Left behind by an upload that was cut off.
      old = ->(path) { path.mtime < STAGING_LIFE.ago }
      staging.children.select(&old).each(&:rmtree) if staging.exist?
      kept = Package.ids.to_set
      root.children.reject { |path| path == staging || kept.include?(path.basename.to_s) }.select(&old).each(&:rmtree)
      gone.size
    end
  end

  # `images` maps file names to files.
  def initialize(id:, run:, article:, manifest:, audio:, images:)
    @id, @run, @article, @manifest, @audio, @images = id, run, article, manifest, audio, images
  end

  def save!
    check!
    staged = self.class.staging.join(SecureRandom.uuid)
    FileUtils.mkdir_p(staged)
    files = stage(staged)

    Package.transaction do
      @article.lock!
      raise Conflict, "the article has left the queue" unless @article.state == "candidate"
      entry = @article.queue_entry || @article.build_queue_entry
      replaced = entry.package
      package = Package.create!(id: @id, article: @article, night_run: @run, manifest: @manifest, files:,
        duration_ms: @manifest["duration_ms"], bytes: files.sum { |file| file["bytes"] })
      entry.update!(package:, **@run.selection.ranked(@article).slice("rank", "description", "reason"))
      replaced&.destroy!

      # With no row for it, anything already there is from an upload that didn't finish.
      self.class.delete(@id)
      File.rename(staged, self.class.directory(@id))
      package
    end
  rescue ActiveRecord::RecordNotUnique
    raise Conflict, "this package is already being uploaded"
  ensure
    FileUtils.rm_rf(staged) if staged
  end

  private

  def check!
    raise Invalid, "the article wasn't chosen in this run" unless @run.selection&.ranked(@article)
    manifest = Manifest.new(@manifest)
    raise Invalid, manifest.errors.first(20).join("; ") unless manifest.valid?
    raise Invalid, "the manifest's id isn't the package's" unless @manifest["id"] == @id

    raise Invalid, "the audio is too big" if @audio.size > MAX_AUDIO
    length = OggOpus.duration_ms(@audio.path) or raise Invalid, "the audio isn't Ogg Opus"
    if (length - @manifest["duration_ms"]).abs > LENGTH_TOLERANCE_MS
      raise Invalid, "the audio is #{length} ms long, but the manifest says #{@manifest['duration_ms']}"
    end

    missing = manifest.images - @images.keys
    extra = @images.keys - manifest.images
    raise Invalid, "images missing: #{missing.join(', ')}" if missing.any?
    raise Invalid, "images not in the manifest: #{extra.join(', ')}" if extra.any?
    raise Invalid, "too many images" if @images.size > MAX_IMAGES
    @images.each do |name, file|
      raise Invalid, "#{name} is too big" if file.size > MAX_IMAGE
      raise Invalid, "#{name} isn't the kind of image it says" unless image_type(file) == type_of(name)
    end
  end

  def stage(directory)
    { Package::AUDIO => @audio, **@images }.map do |name, file|
      target = directory.join(name)
      File.open(target, "wb") do |out|
        IO.copy_stream(file.path, out)
        out.fsync
      end
      { "name" => name, "type" => name == Package::AUDIO ? "audio/ogg" : type_of(name),
        "bytes" => target.size, "sha256" => Digest::SHA256.file(target).hexdigest }
    end
  end

  def type_of(name) = IMAGE_TYPES.fetch(name.split(".").last)

  def image_type(file)
    head = File.binread(file.path, 12).to_s
    return "image/jpeg" if head.start_with?("\xFF\xD8\xFF".b)
    return "image/png" if head.start_with?("\x89PNG\r\n\x1A\n".b)
    "image/webp" if head.start_with?("RIFF".b) && head[8, 4] == "WEBP".b
  end
end
