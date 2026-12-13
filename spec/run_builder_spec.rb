require "dast"

RSpec.describe DAST::RunBuilder do
  it "constructs one logical RUN with ordered command fragments" do
    doc = DAST.build { from("scratch") { append_run { command("make").command("make test") } } }
    expect(doc.stage(0).instructions.size).to eq(1)
    expect(doc.to_source).to eq("FROM scratch\nRUN make \\\n    && make test\n")
  end

  it "supports single-line output and the existing edit vocabulary" do
    doc = DAST.parse("FROM scratch\r\n")
    edited = doc.edit { stage(0) { append_run(multiline: false) { command "one"; command "two" } } }
    expect(edited.to_source).to eq("FROM scratch\r\nRUN one && two\r\n")
  end

  it "rejects empty blocks and conflicting arguments" do
    doc = DAST.parse("FROM scratch\n")
    expect { doc.edit { stage(0) { append_run {} } } }.to raise_error(ArgumentError)
    expect { doc.edit { stage(0) { append_run("one") { command "two" } } } }.to raise_error(ArgumentError)
    expect(doc.to_source).to eq("FROM scratch\n")
  end
end
