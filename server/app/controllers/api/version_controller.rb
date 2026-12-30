class Api::VersionController < Api::BaseController
  self.roles = %i[worker app]

  # The worker uses the images of this version, so the two can't drift apart.
  def show = render(json: { version: Rails.configuration.x.version, manifest_schema: Manifest::SCHEMA })
end
