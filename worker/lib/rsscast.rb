require "cgi"

module Rsscast
end

%w[server claude selector document labels speech voices script voice recording pictures package night].each { |file| require_relative "rsscast/#{file}" }
