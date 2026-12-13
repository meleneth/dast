require "dast"

RSpec.describe "scoped declarations" do
  it "constructs global and stage args, env, labels and entrypoint" do
    doc = DAST.build do
      arg "RUBY_VERSION", "4.0.2"
      from("ruby:$RUBY_VERSION", as: "base") do
        arg "USER_ID"
        env "PATH", "/app/bin:$PATH"
        label "mobilis.service", "api"
        entrypoint ["/app/start"]
      end
    end
    expect(doc.to_source).to eq("ARG RUBY_VERSION=\"4.0.2\"\nFROM ruby:$RUBY_VERSION AS base\nARG USER_ID\nENV PATH=\"/app/bin:$PATH\"\nLABEL mobilis.service=\"api\"\nENTRYPOINT [\"/app/start\"]\n")
  end

  it "changes only the selected key in a multi-assignment instruction" do
    doc = DAST.parse("ARG VERSION=1\r\nFROM scratch\r\nENV A=one B=\"two words\"\r\n")
    edited = doc.edit do
      arg "VERSION", "2"
      stage(0) { env "B", "new words" }
    end
    expect(edited.to_source).to eq("ARG VERSION=\"2\"\r\nFROM scratch\r\nENV A=one B=\"new words\"\r\n")
  end

  it "rejects duplicate and unsupported declarations" do
    doc = DAST.parse("FROM scratch\nENV A=1 A=2\n")
    expect { doc.edit { stage(0) { env "A", "3" } } }.to raise_error(DAST::CardinalityError)
    doc = DAST.parse("FROM scratch\nENV A old value\n")
    expect { doc.edit { stage(0) { env "A", "3" } } }.to raise_error(ArgumentError)
  end

  it "preserves existing equivalent simple assignments" do
    doc = DAST.parse("ARG VERSION=1\nFROM scratch\nENV A=one B=\n")
    expect(doc.edit { arg "VERSION", "1"; stage(0) { env "A", "one"; env "B", "" } }.to_source).to eq(doc.to_source)
  end

  it "does not confuse global and stage ARG declarations" do
    doc = DAST.parse("ARG VERSION=1\nFROM scratch\nARG VERSION=2\n")
    expect(doc.edit { stage(0) { arg "VERSION", "3" } }.to_source).to eq("ARG VERSION=1\nFROM scratch\nARG VERSION=\"3\"\n")
  end
end
