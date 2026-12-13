require "dast"

RSpec.describe "typed instructions and stage edits" do
  let(:source) do
    "# café\r\nARG VERSION=1\r\n  fRoM --platform=$BUILDPLATFORM debian:12 aS builder  \r\nRUN true\r\nUSER 1000:1000\r\nFROM builder AS final\r\nCOPY --from=builder /a /b\r\nENV X=1\r\nUSER root"
  end
  let(:document) { DAST.parse(source) }

  it "exposes typed instructions without changing bytes" do
    expect(document.instructions.map(&:class)).to eq([DAST::Arg, DAST::From, DAST::Run, DAST::User, DAST::From, DAST::Copy, DAST::Env, DAST::User])
    expect(document.nodes.map(&:to_source).join).to eq(source.b)
  end

  it "discovers stages and excludes pre-stage instructions" do
    expect(document.stages.map(&:name)).to eq(%w[builder final])
    expect(document.stage("BUILDER").instructions.map(&:keyword)).to eq(%w[RUN USER])
    expect(document.stage(1).from.image.source).to eq("builder")
  end

  it "edits exactly the base image token and is idempotent" do
    edited = document.with_base_image("builder", "debian:trixie")
    expect(edited.to_source).to eq(source.b.sub("debian:12", "debian:trixie"))
    expect(edited.with_base_image("builder", "debian:trixie").to_source).to eq(edited.to_source)
    expect(document.to_source).to eq(source.b)
  end

  it "edits only the last explicit USER of the selected stage" do
    edited = document.with_user("final", "2000:2000")
    expect(edited.to_source).to eq(source.b.sub(/root\z/, "2000:2000"))
    expect(edited.with_user("final", "2000:2000").to_source).to eq(edited.to_source)
  end

  it "refuses ambiguous or unsupported edits" do
    expect { document.with_base_image("missing", "scratch") }.to raise_error(ArgumentError)
    expect { document.with_base_image(0, "scratch\nRUN true") }.to raise_error(ArgumentError)
    expect { DAST.parse("FROM scratch\n").with_user(0, "root") }.to raise_error(ArgumentError)
    expect { DAST.parse("FROM scratch AS x\nFROM scratch AS X\n").with_base_image("x", "debian") }.to raise_error(ArgumentError)
    expect { DAST.parse("FROM \\\n scratch\n").with_base_image(0, "debian") }.to raise_error(ArgumentError)
  end

  it "keeps unnamed stages addressable by index" do
    expect(DAST.parse("FROM scratch\n").stage(0).name).to be_nil
  end

  it "exposes the last explicit USER even if it cannot be edited" do
    doc = DAST.parse("FROM scratch\nUSER root\nUSER \\\n  nobody\n")
    expect { doc.with_user(0, "other") }.to raise_error(ArgumentError)
  end
end
