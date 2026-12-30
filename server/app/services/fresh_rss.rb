require "net/http"

# Talks to FreshRSS through its Google Reader API. The one thing it can change is to mark
# articles read, which FreshRSS can undo.
class FreshRss
  class Error < StandardError; end
  class LoginRefused < Error; end
  class Unavailable < Error; end

  Feed = Data.define(:id, :title, :category, :url)
  Item = Data.define(:id, :feed_id, :feed_title, :title, :author, :url, :published_at, :html)

  READ = "user/-/state/com.google/read"
  STARRED = "user/-/state/com.google/starred"
  IDS_PER_PAGE = 1000
  ITEMS_PER_PAGE = 50
  MAX_PAGES = 100

  NETWORK_ERRORS = [ SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, IOError, Net::ProtocolError, Net::HTTPBadResponse ].freeze

  def self.from_env
    values = %w[FRESHRSS_URL FRESHRSS_USER FRESHRSS_API_PASSWORD].map { |name| ENV[name].presence || raise(Error, "#{name} is not set") }
    new(url: values[0], user: values[1], password: values[2])
  end

  def initialize(url:, user:, password:)
    @base = URI("#{url.chomp('/')}/api/greader.php")
    raise Error, "FRESHRSS_URL must be an http or https address" unless @base.is_a?(URI::HTTP)
    @user = user
    @password = password
  end

  def subscriptions
    get("/reader/api/0/subscription/list", output: "json").fetch("subscriptions").map do |feed|
      Feed.new(id: feed.fetch("id"), title: feed["title"].to_s, category: feed.dig("categories", 0, "label"), url: feed["url"])
    end
  end

  def unread_ids(stream) = ids(stream)
  def starred_ids = ids(STARRED)

  # Yields items a page at a time, so that a backlog is never all in memory.
  def items(ids)
    ids.each_slice(ITEMS_PER_PAGE) do |slice|
      form = slice.map { |id| [ "i", id.to_s ] }
      yield post("/reader/api/0/stream/items/contents", form).fetch("items").map { |item| parse(item) }
    end
  end

  # Which articles may be marked is for MarkReadJob to decide.
  def mark_read(ids)
    token = authorised(Net::HTTP::Get.new(uri("/reader/api/0/token"))).body.strip
    ids.each_slice(ITEMS_PER_PAGE) do |slice|
      request = Net::HTTP::Post.new(uri("/reader/api/0/edit-tag"))
      request.set_form_data([ [ "T", token ], [ "a", READ ], *slice.map { |id| [ "i", id.to_s ] } ])
      raise Unavailable, "FreshRSS didn't confirm marking articles read" unless authorised(request).body.strip == "OK"
    end
  end

  private

  # Unread articles only, in every case.
  def ids(stream)
    found = []
    continuation = nil
    MAX_PAGES.times do
      query = { s: stream, xt: READ, n: IDS_PER_PAGE, output: "json", c: continuation }.compact
      page = get("/reader/api/0/stream/items/ids", query)
      found.concat(page.fetch("itemRefs").map { |ref| Integer(ref.fetch("id"), 10) })
      following = page["continuation"]
      return found.uniq if following.blank? || following == continuation
      continuation = following
    end
    raise Error, "more than #{MAX_PAGES} pages of articles"
  end

  def parse(item)
    origin = item["origin"] || {}
    link = item.dig("canonical", 0, "href") || item.dig("alternate", 0, "href")
    Item.new(
      # "tag:google.com,2005:reader/item/" and 16 hexadecimal digits; elsewhere the id is decimal.
      id: Integer(item.fetch("id").split("/").last, 16),
      feed_id: origin["streamId"], feed_title: plain(origin["title"]),
      title: plain(item["title"]), author: plain(item["author"]).presence,
      url: CGI.unescapeHTML(link.to_s).presence,
      published_at: item["published"] && Time.zone.at(item["published"].to_i),
      html: (item.dig("content", "content") || item.dig("summary", "content")).to_s
    )
  end

  # FreshRSS stores some symbols in titles as their wide look-alikes, to be safe in HTML.
  WIDE = "＆＜＞＂＇＾？＼／，；"
  NORMAL = %q(&<>"'^?\\\\/,;)

  def plain(text) = CGI.unescapeHTML(text.to_s).tr(WIDE, NORMAL).squish

  def get(path, query)
    uri = uri(path)
    uri.query = URI.encode_www_form(query)
    json(authorised(Net::HTTP::Get.new(uri)))
  end

  def post(path, form)
    request = Net::HTTP::Post.new(uri(path))
    request.set_form_data(form)
    json(authorised(request))
  end

  def json(response)
    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Unavailable, "FreshRSS sent something that isn't JSON"
  end

  def authorised(request)
    request["Authorization"] = "GoogleLogin auth=#{auth}"
    request(request)
  end

  def auth
    @auth ||= begin
      login = Net::HTTP::Post.new(uri("/accounts/ClientLogin"))
      login.set_form_data("Email" => @user, "Passwd" => @password)
      request(login).body[/^Auth=(\S+)$/, 1] || raise(Unavailable, "FreshRSS's answer to the login has no token in it")
    end
  end

  def uri(path) = URI("#{@base}#{path}")

  def request(request)
    @http ||= Net::HTTP.new(@base.host, @base.port).tap do |http|
      http.use_ssl = @base.scheme == "https"
      http.open_timeout = 10
      http.read_timeout = 60
    end
    response = @http.request(request)
    case response
    when Net::HTTPSuccess then response.tap { response.body&.force_encoding(Encoding::UTF_8) }
    when Net::HTTPUnauthorized, Net::HTTPForbidden then raise LoginRefused, "FreshRSS refused the login"
    else raise Unavailable, "FreshRSS answered #{response.code}"
    end
  rescue *NETWORK_ERRORS => e
    raise Unavailable, "can't reach FreshRSS (#{e.class})"
  end
end
