namespace :settings do
  desc "Load the sources and the interest profile from YAML on standard input"
  task load: :environment do
    puts "#{SettingsFile.load($stdin.read)} sources in use"
  end
end
