require_relative "test_helper"

class ScriptTest < Minitest::Test
  def test_the_narrator_names_a_speaker_and_another_voice_reads
    result = script("<p>Walls.</p><blockquote><p>Jay Example: Warm.</p><p>Very.</p></blockquote><p>Quite.</p>",
      labels(quotes: [ part(2, 3, "Jay Example") ], speakers: [ { "name" => "Jay Example", "gender" => "female" } ]))
    voice = spoken(result)[4][0]
    assert_includes Voices::FEMALE, voice
    assert_equal [ [ "bf_emma", "On walls." ], [ "bf_emma", "By A. Writer, Example Weekly." ], [ "bf_emma", "Walls." ], [ "bf_emma", "Jay Example." ],
      [ voice, "Warm." ], [ voice, "Very." ], [ "bf_emma", "Quite." ] ], spoken(result)
  end

  def test_a_speaker_just_named_by_the_author_isnt_named_again
    named = labels(quotes: [ part(2, 2, "Jay Example") ])
    said = ->(html) { spoken(script(html, named)).map(&:last).count("Jay Example.") }
    assert_equal 0, said.("<p>Here is Jay Example:</p><blockquote>Warm.</blockquote>")
    assert_equal 1, said.("<p>Someone disagreed.</p><blockquote>Warm.</blockquote><p>That was Jay Example, of course.</p>")
  end

  def test_a_name_on_its_own_line_is_said_once_by_the_narrator
    result = script("<p>Walls.</p><blockquote><p>Jay Example (Walls Ltd):</p><p>Warm.</p><p>Overall: very.</p></blockquote>", labels(quotes: [ part(2, 4, "Jay Example") ]))
    assert_equal [ "Jay Example (Walls Ltd)", "Warm.", "Overall: very." ], spoken(result).map(&:last).drop(3)
    assert_equal "bf_emma", spoken(result)[3][0]
    refute_equal "bf_emma", spoken(result)[5][0]
  end

  def test_an_interview_names_a_speaker_at_each_turn
    html = "<p>Kay Sample: Why walls?</p><p>Jay Example: Warmth.</p><p>And shelter.</p><p>Kay Sample: I see.</p>"
    result = script(html, labels(quotes: [ part(1, 1, "Kay Sample"), part(2, 3, "Jay Example"), part(4, 4, "Kay Sample") ]))
    assert_equal [ "Kay Sample.", "Why walls?", "Jay Example.", "Warmth.", "And shelter.", "Kay Sample.", "I see." ], spoken(result).map(&:last).drop(2)
  end

  # The promise in docs/design.md: every word is said, in order, after the title.
  def test_every_word_is_read
    html = "<h2>Part one</h2><p>Alpha beta.</p><blockquote><p>Jay Example: Gamma delta.</p></blockquote><p>Epsilon.</p>"
    assert_equal "Part one. On walls. By A. Writer, Example Weekly. Alpha beta. Jay Example. Gamma delta. Epsilon.".scan(/\w+/).sort,
      spoken(script(html)).map(&:last).join(" ").scan(/\w+/).sort
  end

  def test_the_timeline_starts_with_a_section_at_zero
    [ "<h2>First</h2><p>Text.</p>", "<p>Text.</p><h2>Second</h2><p>More.</p>" ].zip(%w[First Introduction]).each do |html, name|
      assert_equal({ kind: "section", text: name }, script(html).steps.first.item)
    end
  end

  def test_only_images_that_were_saved_are_in_it
    html = %(<p>Text.</p><img src="https://example.com/1.png"><img src="https://example.com/2.png"><p>End.</p>)
    images = script(html, images: { 3 => "1.jpg" }).steps.grep(Script::Mark).map(&:item).select { |item| item[:kind] == "image" }
    assert_equal [ { kind: "image", file: "1.jpg" } ], images
  end

  def test_a_section_whose_text_was_all_clutter_goes_too
    html = "<p>#{prose(100)}</p><h2>Support us</h2><p>Give money.</p>"
    refute_includes spoken(script(html, labels(clutter: [ 3 ]))).map(&:last), "Support us."
  end

  def test_one_voice_for_one_person
    first, second = Voices.new("Example Weekly"), Voices.new("Example Weekly")
    assert_equal first.for("Jay Example", "male"), second.for("jay example", "male")
    assert_equal first.for("Jay Example", "male"), first.for("Jay Example", "unclear")
    refute_includes Voices::FEMALE + Voices::MALE, Voices::NARRATOR
    installed = File.readlines(File.join(__dir__, "../voice/voices.txt"), chomp: true)
    assert_equal (Voices::FEMALE + Voices::MALE + [ Voices::NARRATOR ]).sort, installed.sort
  end

  def test_symbols_are_made_speakable
    { "See https://www.example.com/a/b?c=d for more" => "See example.com for more.", "It costs ($3/$15)" => "It costs ($3 and $15)",
      "Issue #12 🎉" => "Issue number 12.", "@jay said" => "jay said.", "A → B" => "A to B.", "Done!" => "Done!", "🎉" => "", "***" => "",
      "so **bold** and _soft_" => "so bold and soft.", "snake_case stays" => "snake_case stays.", "(https://example.com/x)" => "(example.com)" }.each do |from, to|
      assert_equal to, Speech.speakable(from)
    end
  end
end
