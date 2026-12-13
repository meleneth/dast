require "dast"

RSpec.describe DAST do
  samples = [
    "",
    "FROM debian",
    "FROM debian\n",
    "\n\r\n\n",
    "# syntax=docker/dockerfile:1\r\n  FrOm debian AS builder\r\n",
    "RUN echo one \\\n  && echo two\n",
    "RUN <<EOF\nhello\nEOF\n",
    "# escape=`\nRUN echo one `\n echo two\n",
    "UNKNOWN whatever\n",
    "# café\nFROM scratch\n",
    "\xFF\x00\r\n".b
  ]

  samples.each_with_index do |source, index|
    it "round trips sample #{index} byte for byte" do
      document = described_class.parse(source)
      expect(document.to_source).to eq(source.b)
      expect(document.lines.map(&:source).join.b).to eq(source.b)
      document.lines.each do |line|
        expect(source.b.byteslice(line.byte_range)).to eq(line.source)
      end
    end
  end

  it "replaces only the requested bytes" do
    source = "# café\r\nFROM debian:bookworm\r\n"
    document = described_class.parse(source)
    start = source.b.index("bookworm")
    edited = document.replace(start...(start + 8), "trixie")
    expect(edited.to_source).to eq(source.b.sub("bookworm", "trixie"))
    expect(document.to_source).to eq(source.b)
  end

  it "supports insertion into an empty document" do
    expect(described_class.parse("").replace(0...0, "FROM scratch").to_source).to eq("FROM scratch")
  end

  it "rejects out of bounds ranges" do
    expect { described_class.parse("x").replace(0...2, "") }.to raise_error(RangeError)
  end

  it "does not retain a mutable reference to input" do
    source = +"FROM scratch"
    document = described_class.parse(source)
    source.clear
    expect(document.to_source).to eq("FROM scratch")
  end
end
