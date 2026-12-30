# Checks a package's manifest against docs/design.md ("The package"). Kinds of item it doesn't
# know are allowed, as the app ignores them, but they still need a kind and a time.
class Manifest
  SCHEMA = 1
  MAX_ITEMS = 20_000
  IMAGE_NAME = /\A[A-Za-z0-9][A-Za-z0-9_-]{0,63}\.(jpg|png|webp)\z/
  SHOW_TAGS = %w[table caption colgroup col thead tbody tfoot tr th td pre code br p b strong i em].freeze
  SHOW_ATTRIBUTES = %w[colspan rowspan].freeze

  attr_reader :errors

  def initialize(data)
    @data = data
    @errors = []
    check
  end

  def valid? = errors.empty?

  def images = items.select { |item| item["kind"] == "image" }.map { |item| item["file"] }.uniq

  private

  def items = @data.is_a?(Hash) && @data["items"].is_a?(Array) ? @data["items"].grep(Hash) : []

  def check
    return errors << "the manifest is not an object" unless @data.is_a?(Hash)
    errors << "schema must be #{SCHEMA}" unless @data["schema"] == SCHEMA
    %w[id title feed description].each { |key| errors << "#{key} is missing" unless text?(@data[key]) }
    # Some feeds name no author, and some posts have no address of their own.
    errors << "author must be text" unless @data["author"].nil? || @data["author"].is_a?(String)
    errors << "url must be an http or https address" unless @data["url"].nil? || web?(@data["url"])
    @duration = @data["duration_ms"]
    errors << "duration_ms must be a whole number above 0" unless @duration.is_a?(Integer) && @duration.positive?
    check_items
  end

  def check_items
    list = @data["items"]
    return errors << "items must be a list with something in it" unless list.is_a?(Array) && list.any?
    return errors << "too many items" if list.size > MAX_ITEMS
    errors << "nothing is read aloud" unless items.any? { |item| %w[text quote].include?(item["kind"]) }

    previous = 0
    list.each_with_index do |item, i|
      next errors << "item #{i} is not an object" unless item.is_a?(Hash)
      errors << "item #{i} has no kind" unless text?(item["kind"])
      if !item["t"].is_a?(Integer) || item["t"].negative?
        errors << "item #{i}: t must be a whole number from 0"
      else
        errors << "item #{i} starts before the one ahead of it" if item["t"] < previous
        errors << "item #{i} starts after the end" if @duration.is_a?(Integer) && item["t"] > @duration
        previous = item["t"]
      end
      check_kind(item, i)
    end
  end

  def check_kind(item, i)
    case item["kind"]
    when "section", "text" then errors << "item #{i} has no text" unless text?(item["text"])
    when "quote"
      errors << "item #{i} has no text" unless text?(item["text"])
      errors << "item #{i}: speaker must be text" unless item["speaker"].nil? || text?(item["speaker"])
    when "image" then errors << "item #{i}: file must be a plain jpg, png or webp name" unless item["file"].is_a?(String) && item["file"].match?(IMAGE_NAME)
    when "show" then errors << "item #{i}: html may only be plain tables and code" unless text?(item["html"]) && plain?(item["html"])
    end
  end

  # The worker reduces the HTML; this makes sure of it, as the source is untrusted.
  def plain?(html)
    Nokogiri::HTML5.fragment(html).css("*").all? do |element|
      SHOW_TAGS.include?(element.name) && element.attribute_nodes.all? { |attribute| SHOW_ATTRIBUTES.include?(attribute.name) }
    end
  rescue ArgumentError # nested too deeply to parse
    false
  end

  def web?(url)
    URI(url).then { |uri| uri.is_a?(URI::HTTP) && uri.host.present? }
  rescue URI::InvalidURIError, ArgumentError
    false
  end

  def text?(value) = value.is_a?(String) && value.present?
end
