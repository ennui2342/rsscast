require "ipaddr"
require "net/http"
require "open3"
require "resolv"

module Rsscast
  # Fetches an article's images. Their addresses come from untrusted text, so only public HTTPS
  # addresses are ever contacted, and every image is decoded and saved afresh.
  class Pictures
    class Refused < StandardError; end

    MAX_BYTES = 20 * 1024 * 1024
    MAX_IMAGES = 300 # the server's limit
    MAX_REDIRECTS = 4
    MIN_SIDE = 60 # smaller ones are icons and trackers
    LONGEST_SIDE = 1600
    KINDS = { "jpeg" => "\xFF\xD8\xFF".b, "png" => "\x89PNG\r\n\x1A\n".b, "gif" => "GIF8".b, "webp" => "RIFF".b }.freeze

    PRIVATE = %w[
      0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24
      192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    ].map { |range| IPAddr.new(range) }.freeze
    # The only IPv6 addresses in public use, less those that wrap or stand for other things.
    PUBLIC_V6 = IPAddr.new("2000::/3")
    SPECIAL_V6 = %w[2001::/23 2001:db8::/32 2002::/16].map { |range| IPAddr.new(range) }.freeze

    def self.public?(address)
      ip = IPAddr.new(address)
      return PRIVATE.none? { |range| range.include?(ip) } if ip.ipv4?
      PUBLIC_V6.include?(ip) && SPECIAL_V6.none? { |range| range.include?(ip) }
    rescue IPAddr::Error
      false
    end

    def initialize(directory, resolve: ->(host) { Resolv.getaddresses(host) }, log: ->(_) { })
      @directory, @resolve, @log = directory, resolve, log
    end

    # Block number => file name, for those that could be had. A missing image never costs the article.
    def fetch(blocks)
      wanted = blocks.select { |block| block.kind == :image }.first(MAX_IMAGES)
      by_src = {}
      refused = Hash.new(0)
      wanted.map(&:src).uniq.each_slice(6) do |group|
        group.map { |src| [ src, Thread.new { attempt(src) } ] }.each do |src, thread|
          bytes = thread.value
          next refused[bytes] += 1 if bytes.is_a?(Symbol)
          by_src[src] = save(bytes, by_src.size + 1)
        rescue Refused => e
          refused[e.message.to_sym] += 1
        end
      end
      @log.call("images: #{by_src.size} saved#{", left out: #{refused.map { |why, count| "#{count} #{why}" }.join(', ')}" if refused.any?}") if wanted.any?
      wanted.filter_map { |block| [ block.n, by_src[block.src] ] if by_src[block.src] }.to_h
    end

    private

    def attempt(src)
      download(src)
    rescue Refused => e
      e.message.to_sym
    rescue SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, IOError, Net::ProtocolError, Net::HTTPBadResponse, Resolv::ResolvError
      :unreachable
    end

    def download(src, redirects = 0)
      raise Refused, "too many redirects" if redirects > MAX_REDIRECTS
      uri = URI(src)
      uri = URI(src.sub(/\Ahttp:/i, "https:")) if uri.scheme == "http" && uri.port == 80
      raise Refused, "not https" unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.host

      # Connects to the address that was checked, not to whatever the name means a moment later.
      addresses = @resolve.call(uri.hostname)
      raise Refused, "not public" unless addresses.any? && addresses.all? { |address| Pictures.public?(address) }
      http = Net::HTTP.new(uri.hostname, uri.port, nil)
      http.ipaddr = addresses.min_by { |address| address.include?(":") ? 1 : 0 }
      http.use_ssl = true
      http.open_timeout = 10
      http.read_timeout = 20

      http.start do
        http.request(Net::HTTP::Get.new(uri, "User-Agent" => "Mozilla/5.0 (compatible; rsscast)", "Accept" => "image/webp,image/*")) do |response|
          case response
          when Net::HTTPRedirection then return download(URI.join(uri, response["location"].to_s).to_s, redirects + 1)
          when Net::HTTPSuccess then return read(response)
          else raise Refused, "missing"
          end
        end
      end
    rescue URI::Error
      raise Refused, "not an address"
    end

    def read(response)
      bytes = +"".b
      response.read_body do |part|
        bytes << part
        raise Refused, "too big" if bytes.bytesize > MAX_BYTES
      end
      bytes
    end

    def save(bytes, number)
      kind = KINDS.find { |_, mark| bytes.start_with?(mark) }&.first
      raise Refused, "not a photo or drawing" unless kind
      name = "#{number}.jpg"
      source = File.join(@directory, "#{number}.#{kind}.in")
      File.binwrite(source, bytes)
      width, height = %w[width height].map { |field| run("vipsheader", "-f", field, source).to_i }
      raise Refused, "tiny" if [ width, height ].min < MIN_SIDE
      raise Refused, "too big" if width * height > 100_000_000
      run("vipsthumbnail", source, "--size", "#{LONGEST_SIDE}x#{LONGEST_SIDE}>", "-o", "#{File.join(@directory, name)}[Q=85,strip,background=255]")
      name
    ensure
      File.delete(source) if source && File.exist?(source)
    end

    def run(*command)
      out, _, status = Open3.capture3({ "VIPS_BLOCK_UNTRUSTED" => "1" }, "timeout", "60", *command)
      raise Refused, "unreadable" unless status.success?
      out
    end
  end
end
