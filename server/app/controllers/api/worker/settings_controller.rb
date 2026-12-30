class Api::Worker::SettingsController < Api::Worker::BaseController
  # The YAML file itself is the body, so that changing a brief needs no access to the cluster.
  def update
    render json: { sources: SettingsFile.load(request.raw_post.force_encoding(Encoding::UTF_8)) }
  rescue SettingsFile::Invalid => e
    problem(:unprocessable_content, e.message)
  end
end
