require_relative "test_helper"

class PicturesTest < Minitest::Test
  def setup = @directory = Dir.mktmpdir
  def teardown = FileUtils.rm_rf(@directory)

  def png(width, height)
    path = File.join(@directory, "made.png")
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=red:s=#{width}x#{height}", "-frames:v", "1", path, exception: true)
    File.binread(path).tap { File.delete(path) }
  end

  def fetch(*srcs, addresses: [ "93.184.216.34" ])
    logged = []
    blocks = srcs.each_with_index.map { |src, i| Document::Block.new(n: i + 1, kind: :image, text: nil, quoted: false, src:, html: nil) }
    [ Pictures.new(@directory, resolve: ->(_) { addresses }, log: ->(line) { logged << line }).fetch(blocks), logged.join ]
  end

  def test_saves_images_afresh_as_jpegs_no_bigger_than_a_phone_needs
    stub_request(:get, "https://example.com/a.png").to_return(body: png(3200, 1000))
    names, = fetch("https://example.com/a.png", "http://example.com/a.png", "https://example.com/a.png")
    assert_equal "1.jpg", names[1]
    assert_equal names[1], names[3]
    path = File.join(@directory, "1.jpg")
    assert File.binread(path, 3) == "\xFF\xD8\xFF".b
    assert_equal "1600", `vipsheader -f width #{path}`.strip
    assert_empty Dir.glob("#{@directory}/*.in")
  end

  def test_never_contacts_anything_private
    %w[10.0.0.1 127.0.0.1 100.100.1.1 192.168.1.1 169.254.169.254 ::1 fd00::1 fe80::1 ::ffff:10.0.0.1 64:ff9b::a00:1 2002:a00:1::].each do |address|
      names, logged = fetch("https://example.com/a.png", addresses: [ "93.184.216.34", address ])
      assert_empty names, address
      assert_match "not public", logged
    end
    assert_empty fetch("https://example.com/a.png", addresses: []).first
    %w[ftp://example.com/a https://example.com:8443/a file:///etc/passwd].each { |src| assert_match "not https", fetch(src).last }
    assert Pictures.public?("2606:2800:220:1::1")
  end

  def test_a_redirect_is_checked_like_the_first_address
    stub_request(:get, "https://example.com/a").to_return(status: 302, headers: { location: "http://localhost:8080/x" })
    stub_request(:get, "https://example.com/b").to_return(status: 302, headers: { location: "/b" })
    assert_match "not https", fetch("https://example.com/a").last
    assert_match "too many redirects", fetch("https://example.com/b").last
  end

  def test_what_isnt_a_usable_image_is_left_out
    stub_request(:get, "https://example.com/page").to_return(body: "<html>")
    stub_request(:get, "https://example.com/drawing").to_return(body: "<svg xmlns='http://www.w3.org/2000/svg'/>")
    stub_request(:get, "https://example.com/broken").to_return(body: "\x89PNG\r\n\x1A\nnonsense".b)
    stub_request(:get, "https://example.com/dot").to_return(body: png(20, 20))
    stub_request(:get, "https://example.com/gone").to_return(status: 404)
    stub_request(:get, "https://example.com/slow").to_timeout
    names, logged = fetch(*%w[page drawing broken dot gone slow].map { |name| "https://example.com/#{name}" })
    assert_empty names
    [ "2 not a photo", "1 unreadable", "1 tiny", "1 missing", "1 unreachable" ].each { |why| assert_match why, logged }
  end
end
