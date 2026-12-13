require "dast"
require "json"

RSpec.describe "Dockerfile corpus" do
  root = File.expand_path("fixtures", __dir__)
  paths = Dir.glob(File.join(root, "dockerfiles", "*.Dockerfile")).sort
  manifest = JSON.parse(File.read(File.join(root, "upstream.json")))

  def assert_partition(source, nodes)
    offset = 0
    nodes.each do |node|
      expect(node.byte_range.begin).to eq(offset)
      bytes = node.respond_to?(:to_source) ? node.to_source : node.source
      expect(source.byteslice(node.byte_range)).to eq(bytes)
      offset = node.byte_range.end
    end
    expect(offset).to eq(source.bytesize)
  end

  shared_examples "lossless fixture" do |path|
    it "reconstructs #{File.basename(path)} from both representations" do
      source = File.binread(path)
      document = DAST.parse(source)
      expect(document.to_source).to eq(source)
      expect(document.lines.map(&:source).join.b).to eq(source)
      expect(document.nodes.map(&:to_source).join.b).to eq(source)
      assert_partition(source, document.lines)
      assert_partition(source, document.nodes)
    end
  end

  paths.each { |path| include_examples "lossless fixture", path }
  manifest.each do |entry|
    path = File.join(root, "upstream", entry.fetch("file"))
    if File.file?(path)
      include_examples "lossless fixture", path
    else
      it "has upstream fixture #{entry.fetch("file")}" do
        skip "Run ruby script/fetch-corpus.rb to download pinned upstream fixtures" unless ENV["DAST_REQUIRE_UPSTREAM"] == "1"
        expect(File.file?(path)).to be(true)
      end
    end
  end
end
