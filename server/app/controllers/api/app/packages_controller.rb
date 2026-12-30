class Api::App::PackagesController < Api::BaseController
  self.roles = %i[app]

  def manifest = render(json: Package.find(params[:id]).manifest)

  # Rack::Files answers range requests, so a download cut off on the way can carry on.
  def file
    package = Package.find(params[:id])
    # Only names recorded for this package, so the address can't point anywhere else.
    file = package.file(params[:name]) or raise ActiveRecord::RecordNotFound
    status, headers, body = Rack::Files.new(nil).serving(request, PackageStore.path(package, file["name"]).to_s)
    self.status = status
    self.response_body = body
    headers.each { |name, value| response.headers[name] = value }
    response.headers["content-type"] = file["type"]
    response.headers["cache-control"] = "private, max-age=31536000, immutable"
  end
end
