class Api::Worker::PackagesController < Api::Worker::BaseController
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  # Multipart: article_id, manifest (JSON), audio, and images[] whose file names are those in
  # the manifest. The worker makes up the id, so it can safely send the same package again.
  def update
    run = running_run(params[:run_id]) or return
    id = params[:id].to_s.downcase
    return problem(:unprocessable_content, "the package id must be a UUID") unless id.match?(UUID)
    article = Article.find(params.require(:article_id))

    if (existing = Package.find_by(id:))
      return problem(:conflict, "that id belongs to another article") if existing.article_id != article.id
      return render(json: { id:, queue: queue_depth })
    end

    PackageStore.new(id:, run:, article:, manifest:, audio: upload(params.require(:audio)), images:).save!
    render json: { id:, queue: queue_depth }, status: :created
  rescue PackageStore::Invalid => e
    problem(:unprocessable_content, e.message)
  rescue PackageStore::Conflict => e
    problem(:conflict, e.message)
  end

  private

  def manifest
    text = params.require(:manifest)
    text = text.read if text.is_a?(ActionDispatch::Http::UploadedFile)
    raise PackageStore::Invalid, "the manifest is too big" if text.to_s.bytesize > PackageStore::MAX_MANIFEST
    JSON.parse(text.to_s.dup.force_encoding(Encoding::UTF_8))
  rescue JSON::ParserError
    raise PackageStore::Invalid, "the manifest isn't JSON"
  end

  def images
    files = Array(params[:images]).map { |file| upload(file) }
    raise PackageStore::Invalid, "two images share a name" if files.map(&:original_filename).uniq.size != files.size
    files.index_by(&:original_filename)
  end

  def upload(value)
    value.is_a?(ActionDispatch::Http::UploadedFile) ? value : raise(PackageStore::Invalid, "audio and images must be files")
  end
end
