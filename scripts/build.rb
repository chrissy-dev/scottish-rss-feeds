#!/usr/bin/env ruby
# Generates scottish-rss-feeds.opml and the feed list in README.md from feeds.yml.
require "yaml"
require "cgi"

Dir.chdir(File.expand_path("..", __dir__))
OPML = "scottish-rss-feeds.opml"
START = "<!-- feeds:start -->"
STOP = "<!-- feeds:end -->"

categories = YAML.safe_load_file("feeds.yml")
feeds = categories.flat_map { |c| c["feeds"] }

feeds.each do |f|
  missing = %w[name site url].reject { |k| f[k].to_s.strip != "" }
  abort "Missing #{missing.join(', ')} in: #{f}" if missing.any?
  bad = f.values_at("site", "url", "icon").compact.grep_v(%r{\Ahttps?://[^\s/]+\.[^\s/]+/?\S*\z})
  abort "Malformed URL for #{f["name"]}: #{bad.join(', ')}" if bad.any?
end
{ "category" => categories.map { |c| c["category"] }, "feed URL" => feeds.map { |f| f["url"] } }.each do |label, values|
  dupes = values.tally.select { |_, n| n > 1 }.keys
  abort "Duplicate #{label}: #{dupes.join(', ')}" if dupes.any?
end

esc = ->(s) { CGI.escapeHTML(s) }

opml = +%(<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n)
opml << "  <head>\n    <title>Scottish RSS Feeds</title>\n    <!-- From https://github.com/chrissy-dev/scottish-rss-feeds, licensed CC BY-SA 4.0 -->\n  </head>\n  <body>\n"
categories.each do |c|
  name = esc.(c["category"])
  opml << %(    <outline text="#{name}" title="#{name}">\n)
  c["feeds"].each do |f|
    n = esc.(f["name"])
    opml << %(      <outline type="rss" text="#{n}" title="#{n}" xmlUrl="#{esc.(f["url"])}" htmlUrl="#{esc.(f["site"])}"/>\n)
  end
  opml << "    </outline>\n"
end
opml << "  </body>\n</opml>\n"

list = categories.map do |c|
  rows = c["feeds"].map do |f|
    icon = %(<img src="#{esc.(f["icon"])}" width="20" alt=""> ) if f["icon"]
    "| [#{icon}#{f["name"].gsub("|", "\\|")}](#{f["site"]}) | <#{f["url"]}> |"
  end
  "## #{c["category"]}\n\n| Source | RSS feed |\n| --- | --- |\n#{rows.join("\n")}\n"
end.join("\n")

readme = File.read("README.md")
abort "README.md is missing the feeds markers" unless readme.include?(START) && readme.include?(STOP)
readme = readme.sub(/#{START}.*#{STOP}/m) { "#{START}\n\n#{list}\n#{STOP}" }

File.write(OPML, opml)
File.write("README.md", readme)
puts "#{feeds.size} feeds in #{categories.size} categories"
