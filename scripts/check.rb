#!/usr/bin/env ruby
# Fetches every feed in feeds.yml and reports any that are broken, empty, or stale.
require "yaml"
require "net/http"
require "rexml/document"
require "time"
require "resolv"

STALE_DAYS = 90
feeds = YAML.safe_load_file(File.expand_path("../feeds.yml", __dir__)).flat_map { |c| c["feeds"] }

def fetch(url, ipv4: false, hops: 5)
  uri = URI(url)
  ip = Resolv.getaddresses(uri.host).grep(Resolv::IPv4::Regex).first if ipv4
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", ipaddr: ip, open_timeout: 8, read_timeout: 10) do |http|
    http.get(uri.request_uri, "User-Agent" => "Mozilla/5.0 (compatible; feed-checker)")
  end
  return res unless res.is_a?(Net::HTTPRedirection)
  raise "too many redirects" if hops.zero?
  fetch(URI.join(url, res["location"]).to_s, ipv4: ipv4, hops: hops - 1)
end

def problem(feed)
  url = feed["url"]
  # Some sites advertise a dead IPv6 address, so retry timeouts over IPv4.
  res = begin
    fetch(url)
  rescue Net::OpenTimeout, Net::ReadTimeout
    fetch(url, ipv4: true)
  end
  return "HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)
  root = REXML::Document.new(res.body).root
  return "not RSS or Atom" unless root && %w[rss feed RDF].include?(root.name)
  items = REXML::XPath.match(root, "//*[local-name()='item' or local-name()='entry']")
  return if feed["may_be_empty"]
  return "no items" if items.empty?
  dates = items.flat_map { |i| i.elements.to_a }
               .select { |e| %w[pubDate published updated date].include?(e.name) }
               .filter_map { |e| Time.parse(e.text.to_s) rescue nil }
  return "no dates" if dates.empty?
  age = ((Time.now - dates.max) / 86_400).floor
  "last item #{age} days ago" if age > STALE_DAYS
rescue StandardError => e
  "#{e.class}: #{e.message.lines.first.to_s.strip[0, 100]}"
end

queue = Queue.new
feeds.each { |f| queue << f }
queue.close
bad = Queue.new
Array.new(16) { Thread.new { while (f = queue.pop); (p = problem(f)) && bad << [f, p]; end } }.each(&:join)

puts "#{feeds.size - bad.size} of #{feeds.size} feeds OK"
until bad.empty?
  f, reason = bad.pop
  puts "FAIL #{f["name"]}: #{reason} (#{f["url"]})"
  failed = true
end
exit 1 if failed
