# An article ready to play: a manifest, one audio file and its images. The files are on disk
# (PackageStore); a row exists only once they all are.
class Package < ApplicationRecord
  AUDIO = "audio.ogg"

  belongs_to :article
  belongs_to :night_run

  after_destroy_commit { PackageStore.delete(id) }

  def file(name) = files.find { |file| file["name"] == name }
end
