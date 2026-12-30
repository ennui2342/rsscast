# One token for the night worker and one for the phone, from the environment. Neither can do
# what the other does.
module ApiTokens
  ROLES = { worker: "WORKER_TOKEN", app: "APP_TOKEN" }.freeze
  MIN_LENGTH = 32

  def self.role_for(token)
    return if token.blank?
    ROLES.find { |_, name| usable?(ENV[name]) && ActiveSupport::SecurityUtils.secure_compare(ENV[name], token) }&.first
  end

  def self.check!
    ROLES.each_value { |name| raise "#{name} must be set, with at least #{MIN_LENGTH} characters" unless usable?(ENV[name]) }
    raise "WORKER_TOKEN and APP_TOKEN must differ" if ENV.values_at(*ROLES.values).uniq.one?
  end

  def self.usable?(token) = token.to_s.length >= MIN_LENGTH
  private_class_method :usable?
end
