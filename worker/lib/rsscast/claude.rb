require "json"
require "open3"
require "tmpdir"

module Rsscast
  # Asks Claude one question through Claude Code, on the subscription. It sees article text, which
  # is untrusted, so it gets no tools, no settings and an empty directory: text in, JSON out.
  class Claude
    class Error < StandardError; end
    class LoginFailed < Error; end

    LOGIN = /Failed to authenticate|OAuth session expired|OAuth token (has )?expired|Invalid API key|Please run \/login|Not logged in/
    TIMEOUT = 900

    Answer = Data.define(:data, :model, :tokens)

    def initialize(model: ENV.fetch("CLAUDE_MODEL", "sonnet"), command: "claude")
      @model = model
      @command = command
    end

    def ask(system:, input:, schema:)
      out, err, status = Dir.mktmpdir do |empty|
        Open3.capture3(environment, "timeout", TIMEOUT.to_s, @command, "-p", "--model", @model, "--tools", "", "--strict-mcp-config",
          "--setting-sources", "", "--no-session-persistence", "--output-format", "json", "--system-prompt", system,
          "--json-schema", JSON.generate(schema), stdin_data: input, chdir: empty, unsetenv_others: true)
      end
      result = parse(out)
      # Only Claude Code's own words are searched: an article might well contain these.
      failure = result.nil? || result["is_error"] ? "#{result&.fetch('result', nil) || out} #{err}" : nil
      raise LoginFailed, "Claude's login doesn't work" if failure&.match?(LOGIN)
      raise Error, "Claude took more than #{TIMEOUT} seconds" if status.exitstatus == 124
      raise Error, "Claude failed: #{failure.strip[0, 300]}" if failure
      data = result["structured_output"] or raise Error, "Claude's answer had no JSON in it"
      Answer.new(data:, model: result["modelUsage"].to_h.keys.join(",").then { |name| name.empty? ? @model : name }, tokens: tokens(result["usage"].to_h))
    end

    private

    # Nothing else from this container's environment, so not the server's token.
    def environment = ENV.to_h.slice("PATH", "HOME", "LANG", "CLAUDE_CODE_OAUTH_TOKEN")

    def parse(out)
      data = JSON.parse(out)
      data if data.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end

    def tokens(usage) = usage.sum { |name, count| name.end_with?("_tokens") && count.is_a?(Integer) ? count : 0 }
  end
end
