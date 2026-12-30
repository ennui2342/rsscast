require_relative "test_helper"

class VoiceTest < Minitest::Test
  def voice = Voice.new(url: "http://voice:8000", lanes: 1).tap { |voice| def voice.sleep(*) = nil }

  def test_survives_a_restart
    stub_request(:post, "http://voice:8000/speak").to_raise(Errno::ECONNRESET).then.to_raise(Errno::ECONNREFUSED).then.to_return(body: "\1\0")
    assert_equal "\1\0".b, voice.speak("bf_emma", "Hello.")
  end

  def test_a_refusal_isnt_repeated
    refused = stub_request(:post, "http://voice:8000/speak").to_return(status: 400, body: "unknown path or voice")
    assert_match "unknown", assert_raises(Voice::Error) { voice.speak("nobody", "Hello.") }.message
    assert_requested refused, times: 1
  end
end
