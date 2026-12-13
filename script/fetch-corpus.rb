require "json"
require "net/http"
require "fileutils"
require "uri"

root = File.expand_path("../spec/fixtures", __dir__)
manifest = JSON.parse(File.read(File.join(root, "upstream.json")))
destination = File.join(root, "upstream")
FileUtils.mkdir_p(destination)

manifest.each do |entry|
  uri = URI("https://raw.githubusercontent.com/#{entry.fetch("repository")}/#{entry.fetch("revision")}/#{entry.fetch("path")}")
  response = Net::HTTP.get_response(uri)
  raise "#{uri}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  File.binwrite(File.join(destination, entry.fetch("file")), response.body)
end
