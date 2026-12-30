# Tokens and passwords, and anything that is or describes someone's article.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :otp,
  :manifest, :items, :answers, :skipped, :error
]
