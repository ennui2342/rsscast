# Behaves like the parts of FreshRSS 1.31's greader.php that rsscast uses, including its paging:
# a continuation is the last id sent, and there's one whenever a page is full. Anything else
# raises, above all any change but marking articles read.
class FakeFreshRss
  URL = "http://freshrss.test"
  USER = "reader"
  PASSWORD = "invented-password"
  Entry = Struct.new(:id, :feed, :title, :html, :url, :author, :read, :starred, keyword_init: true)

  attr_reader :requests
  attr_accessor :password, :down

  def initialize
    @feeds = {}
    @entries = {}
    @requests = []
    @password = PASSWORD
  end

  def feed(id, title:, category:, url: "https://example.com/#{id}.xml") = @feeds[id] = { id:, title:, category:, url: }
  def rename_category(from, to) = @feeds.each_value { |feed| feed[:category] = to if feed[:category] == from }

  def entry(id, feed:, title: "Post #{id}", html: Factory.prose(700), url: "https://example.com/#{id}", author: "A. Writer")
    @entries[id] = Entry.new(id:, feed:, title:, html:, url:, author:, read: false, starred: false)
  end

  def [](id) = @entries.fetch(id)

  def call(env)
    request = Rack::Request.new(env)
    @requests << [ request.request_method, request.path ]
    return [ 503, {}, [ "Service Unavailable!" ] ] if down

    path = request.path.delete_prefix("/api/greader.php")
    return login(request) if [ request.request_method, path ] == [ "POST", "/accounts/ClientLogin" ]
    return [ 401, {}, [ "Unauthorized!" ] ] unless env["HTTP_AUTHORIZATION"] == "GoogleLogin auth=#{USER}/abc123"

    case [ request.request_method, path ]
    when [ "GET", "/reader/api/0/subscription/list" ] then ok(subscriptions: @feeds.values.map { |feed| subscription(feed) })
    when [ "GET", "/reader/api/0/stream/items/ids" ] then ids(request.params)
    when [ "POST", "/reader/api/0/stream/items/contents" ] then contents(request)
    when [ "GET", "/reader/api/0/token" ] then [ 200, {}, [ "token123\n" ] ]
    when [ "POST", "/reader/api/0/edit-tag" ] then edit(request)
    else raise "rsscast must not call #{request.request_method} #{path}"
    end
  end

  private

  def login(request)
    return [ 401, {}, [ "Unauthorized!" ] ] unless request.POST == { "Email" => USER, "Passwd" => password }
    [ 200, { "content-type" => "text/plain" }, [ "SID=#{USER}/abc123\nLSID=null\nAuth=#{USER}/abc123\n" ] ]
  end

  def subscription(feed)
    { id: "feed/#{feed[:id]}", title: feed[:title], url: feed[:url],
      categories: [ { id: "user/-/label/#{feed[:category]}", label: feed[:category] } ] }
  end

  def ids(params)
    raise "only unread articles may be listed" unless params["xt"] == "user/-/state/com.google/read"
    found = @entries.values.reject(&:read).select { |entry| in_stream?(entry, params["s"]) }.map(&:id).sort.reverse
    found = found.drop_while { |id| id >= params["c"].to_i } if params["c"]
    page = found.first(params["n"].to_i)
    ok({ itemRefs: page.map { |id| { id: id.to_s } }, continuation: (page.last.to_s if page.size >= params["n"].to_i) }.compact)
  end

  def in_stream?(entry, stream)
    case stream
    when "user/-/state/com.google/starred" then entry.starred
    when %r{\Auser/-/label/(.+)} then @feeds.fetch(entry.feed)[:category] == $1
    when %r{\Afeed/(\d+)\z} then entry.feed == $1.to_i
    else raise "unexpected stream #{stream}"
    end
  end

  def contents(request)
    ids = URI.decode_www_form(request.body.read).filter_map { |name, value| value.to_i if name == "i" }
    raise "too many at once" if ids.size > 50
    ok(id: "user/-/state/com.google/reading-list", items: @entries.values_at(*ids).compact.map { |entry| item(entry) })
  end

  def edit(request)
    form = URI.decode_www_form(request.body.read)
    raise "only marking read is allowed" unless form.map(&:first).uniq.sort == %w[T a i] && form.assoc("a")[1] == "user/-/state/com.google/read"
    raise "wrong token" unless form.assoc("T")[1] == "token123"
    form.each { |name, value| @entries.fetch(value.to_i).read = true if name == "i" }
    [ 200, {}, [ "OK" ] ]
  end

  def item(entry)
    feed = @feeds.fetch(entry.feed)
    { id: format("tag:google.com,2005:reader/item/%016x", entry.id), published: 1_790_000_000, title: entry.title, author: entry.author,
      canonical: [ { href: entry.url } ], alternate: [ { href: entry.url } ], categories: [ "user/-/state/com.google/reading-list" ],
      origin: { streamId: "feed/#{entry.feed}", title: feed[:title] }, summary: { content: entry.html } }
  end

  def ok(body) = [ 200, { "content-type" => "application/json; charset=UTF-8" }, [ body.to_json ] ]
end
