Rails.application.config.x.tap do |x|
  x.version = ENV.fetch("RSSCAST_VERSION", "dev")
  # With no root set, packages go in storage/, which git ignores.
  x.package_root = Pathname(ENV.fetch("PACKAGE_ROOT") { Rails.root.join("storage", Rails.env, "packages").to_s })
  # A day's listening, in minutes of audio at normal speed, and how many days to keep ready.
  x.daily_audio = ENV.fetch("DAILY_AUDIO_MINUTES", 90).to_i.minutes
  x.queue_days = ENV.fetch("QUEUE_DAYS", 3).to_i
end

# Refuse to start with missing, weak or shared tokens, rather than serve with them.
Rails.application.config.after_initialize { ApiTokens.check! } if Rails.env.production?
