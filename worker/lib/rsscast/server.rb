require "json"
require "net/http"
require "securerandom"

module Rsscast
  # The server's worker API (server/README.md).
  class Server
    class Error < StandardError; end

    def initialize(url:, token:)
      @base = url.chomp("/")
      @token = token
    end

    def version = call(Net::HTTP::Get, "/api/version")
    def start_run(version) = call(Net::HTTP::Post, "/api/worker/runs", { version: })
    def candidates = call(Net::HTTP::Get, "/api/worker/candidates")
    def article(id) = call(Net::HTTP::Get, "/api/worker/articles/#{Integer(id)}")
    def select(run, selection) = call(Net::HTTP::Post, "/api/worker/runs/#{run}/selection", selection)
    def finish(run, **result) = call(Net::HTTP::Post, "/api/worker/runs/#{run}/finish", result)

    # `images` maps names to paths. Safe to repeat: the server takes each id once.
    def upload(run, article_id:, manifest:, audio:, images:)
      attempts = 0
      begin
        attempts += 1
        files = [ [ "audio", audio, "audio.ogg" ], *images.map { |name, path| [ "images[]", path, name ] } ].map { |field, path, name| [ field, File.open(path, "rb"), { filename: name } ] }
        request = Net::HTTP::Put.new(uri("/api/worker/runs/#{run}/packages/#{manifest.fetch('id')}"))
        request.set_form([ [ "article_id", article_id.to_s ], [ "manifest", JSON.generate(manifest) ], *files ], "multipart/form-data")
        send_request(request)
      rescue Unreachable
        raise if attempts >= 3
        sleep 5 * attempts
        retry
      ensure
        files&.each { |_, file, _| file.close }
      end
    end

    class Unreachable < Error; end

    private

    def uri(path) = URI("#{@base}#{path}")

    def call(method, path, body = nil)
      request = method.new(uri(path))
      if body
        request["Content-Type"] = "application/json"
        request.body = JSON.generate(body)
      end
      send_request(request)
    end

    def send_request(request)
      request["Authorization"] = "Bearer #{@token}"
      response = Net::HTTP.start(request.uri.host, request.uri.port, use_ssl: request.uri.scheme == "https", open_timeout: 15, read_timeout: 300) { |http| http.request(request) }
      return JSON.parse(response.body) if response.is_a?(Net::HTTPSuccess)
      raise (response.is_a?(Net::HTTPServerError) ? Unreachable : Error), "the server answered #{response.code}: #{response.body.to_s[0, 300]}"
    rescue SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, IOError => e
      raise Unreachable, "can't reach the server (#{e.class})"
    end
  end
end
