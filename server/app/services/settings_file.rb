# Loads the sources and the interest profile from a YAML file (config/settings.example.yml).
# They're personal, so the real file stays out of this public repository. The file is the
# whole list: a source it leaves out is switched off, not deleted.
class SettingsFile
  def self.load(yaml)
    settings = YAML.safe_load(yaml)
    entries = settings.is_a?(Hash) ? settings["sources"] : nil
    raise ArgumentError, "the file needs a list of sources" unless entries.is_a?(Array) && entries.any?

    Source.transaction do
      kept = entries.map do |entry|
        kind = %w[category feed].find { |key| entry.key?(key) } or raise ArgumentError, "each source needs a category or a feed"
        source = Source.find_or_initialize_by(kind:, name: entry[kind].to_s)
        source.update!(brief: entry["brief"], min_words: entry.fetch("min_words", 600), enabled: true)
        source
      end
      Source.where.not(id: kept).update_all(enabled: false)

      body = settings["profile"].to_s.strip
      Profile.create!(body:) if body.present? && body != Profile.current&.body
      kept.size
    end
  end
end
