require_relative "test_helper"

class ServerTest < Minitest::Test
  def server = Server.new(url: "https://rsscast.example/", token: "t" * 32)

  def test_uploads_what_the_server_expects
    Dir.mktmpdir do |directory|
      audio, image = %w[audio.ogg 1.jpg].map { |name| File.join(directory, name).tap { |path| File.binwrite(path, name) } }
      put = stub_request(:put, "https://rsscast.example/api/worker/runs/7/packages/abc").with(headers: { "Authorization" => "Bearer #{'t' * 32}" }) { |request|
        [ 'name="article_id"', 'name="manifest"', 'name="audio"; filename="audio.ogg"', 'name="images[]"; filename="1.jpg"' ].all? { |part| request.body.include?(part) }
      }.to_return(status: 201, body: '{"queue":{"needed_ms":5}}')
      assert_equal 5, server.upload(7, article_id: 1, manifest: { "id" => "abc" }, audio:, images: { "1.jpg" => image }).dig("queue", "needed_ms")
      assert_requested put
    end
  end

  def test_errors_say_what_the_server_said
    stub_request(:get, "https://rsscast.example/api/version").to_return({ status: 422, body: '{"error":"no"}' }, { status: 502 })
    assert_match '422: {"error":"no"}', assert_raises(Server::Error) { server.version }.message
    assert_raises(Server::Unreachable) { server.version }
  end
end
