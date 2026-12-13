require "dast"

RSpec.describe "logical Dockerfile nodes" do
  it "groups continuations and intervening comments without losing bytes" do
    source = "FROM scratch\r\nRUN echo one \\\r\n# note\r\n  echo two\r\nUSER 1000\r\n"
    document = DAST.parse(source)
    expect(document.instructions.map(&:keyword)).to eq(%w[FROM RUN USER])
    expect(document.instructions[1].lines.size).to eq(3)
    expect(document.nodes.map(&:to_source).join).to eq(source.b)
  end

  it "honors the leading escape directive" do
    tick = 96.chr
    source = "# escape=#{tick}\nRUN echo a #{tick}\n  echo b\nUSER root\n"
    document = DAST.parse(source)
    expect(document.nodes.map(&:kind)).to eq(%i[directive instruction instruction])
    expect(document.instructions.first.lines.size).to eq(2)
  end

  it "keeps multiple heredoc bodies together" do
    source = "RUN <<'ONE' <<-TWO\nFROM fake\nONE\n\tUSER fake\n\tTWO\nFROM scratch\n"
    document = DAST.parse(source)
    expect(document.instructions.map(&:keyword)).to eq(%w[RUN FROM])
    expect(document.instructions.first.lines.size).to eq(5)
    expect(document.nodes.map(&:to_source).join).to eq(source.b)
  end

  it "does not interpret quoted operators or here strings as heredocs" do
    source = "RUN echo '<<EOF'\nRUN cat <<<word\nFROM scratch\n"
    expect(DAST.parse(source).instructions.map(&:keyword)).to eq(%w[RUN RUN FROM])
  end

  it "preserves incomplete continuations and heredocs" do
    ["RUN echo \\\n# comment\n", "RUN <<EOF\nFROM fake\n"].each do |source|
      document = DAST.parse(source)
      expect(document.nodes.map(&:to_source).join).to eq(source.b)
      expect(document.nodes.size).to eq(1)
    end
  end

  it "partitions every byte into contiguous node spans" do
    source = "# syntax=docker/dockerfile:1\n\nFROM scratch\n\xFF\nUSER root".b
    document = DAST.parse(source)
    offset = 0
    document.nodes.each do |node|
      expect(node.byte_range.begin).to eq(offset)
      expect(source.byteslice(node.byte_range)).to eq(node.to_source)
      offset = node.byte_range.end
    end
    expect(offset).to eq(source.bytesize)
  end
end
