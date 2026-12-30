require "test_helper"

class SettingsFileTest < ActiveSupport::TestCase
  test "the example loads, and loading it again changes nothing" do
    yaml = File.read(Rails.root.join("config/settings.example.yml"))
    2.times { assert_equal 2, SettingsFile.load(yaml) }
    assert_equal [ [ "category", "gardening", 600 ], [ "feed", "https://example.com/feed.xml", 1500 ] ], Source.order(:id).pluck(:kind, :name, :min_words)
    assert_equal 1, Profile.count
  end

  test "a source left out is switched off, and a mistake changes nothing" do
    old = source(name: "old")
    assert_raises(ActiveRecord::RecordInvalid) { SettingsFile.load("sources: [{category: new}]") }
    assert_raises(ArgumentError) { SettingsFile.load("profile: hello") }
    assert_predicate old.reload, :enabled?
    SettingsFile.load("sources: [{category: new, brief: Anything}]")
    assert_not_predicate old.reload, :enabled?
  end
end
