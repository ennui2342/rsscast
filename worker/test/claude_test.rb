require_relative "test_helper"

# Runs a stand-in for Claude Code, to check how it's called and how its answers are taken.
class ClaudeTest < Minitest::Test
  def ask(script, env = {})
    Dir.mktmpdir do |directory|
      command = File.join(directory, "claude")
      File.write(command, "#!/bin/bash\n#{script}\n")
      File.chmod(0o755, command)
      old = ENV.to_h.slice(*env.keys)
      ENV.update(env)
      yield Claude.new(command:).ask(system: "s", input: "the input", schema: {})
    ensure
      env.each_key { |name| ENV[name] = old&.fetch(name, nil) }
    end
  end

  def test_gets_no_tools_and_none_of_the_other_secrets
    script = %q(printf '{"structured_output":{"args":"%s","input":"%s","env":"%s","files":"%s"},"modelUsage":{"m-1":{}},"usage":{"input_tokens":2,"output_tokens":3}}' "$(printf '%s|' "$@" | tr -d '\n\"{}')" "$(cat)" "$(env | cut -d= -f1 | sort | tr '\n' ' ')" "$(ls -A)")
    ask(script, "WORKER_TOKEN" => "secret", "ANTHROPIC_API_KEY" => "secret", "CLAUDE_CODE_OAUTH_TOKEN" => "x") do |answer|
      assert_match "--tools||", answer.data["args"]
      assert_match "--setting-sources||", answer.data["args"]
      assert_equal [ "the input", "" ], answer.data.values_at("input", "files")
      assert_match "CLAUDE_CODE_OAUTH_TOKEN", answer.data["env"]
      refute_match(/WORKER_TOKEN|ANTHROPIC_API_KEY/, answer.data["env"])
      assert_equal [ "m-1", 5 ], [ answer.model, answer.tokens ]
    end
  end

  def test_failures
    assert_raises(Claude::LoginFailed) { ask(%q(echo '{"is_error":true,"result":"Not logged in · Please run /login"}'; exit 1)) { } }
    assert_raises(Claude::LoginFailed) { ask("echo 'OAuth token has expired' >&2; exit 1") { } }
    [ %q(echo '{"is_error":true,"result":"Limit reached"}'), "echo nonsense", "exit 1", "echo '{}'" ].each do |script|
      error = assert_raises(Claude::Error) { ask(script) { } }
      refute_kind_of Claude::LoginFailed, error
    end
  end

  def test_an_article_about_logins_isnt_a_failed_one
    ask(%q(echo '{"structured_output":{"a":"Invalid API key"}}')) { |answer| assert_equal "Invalid API key", answer.data["a"] }
  end
end
