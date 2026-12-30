# A line in the log for the cluster to match (`[Alert]`) and turn into a notification and a
# task. The key names the problem and never changes; keep article titles out of the message.
module Alert
  def self.raise_signal(key, message)
    Rails.logger.error("[Alert] #{key}: #{message}")
  end
end
