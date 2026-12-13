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

  it "edits the unique explicit USER of the selected stage" do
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

  it "counts unsupported USER nodes when checking ambiguity" do
    doc = DAST.parse("FROM scratch\nUSER root\nUSER \\\n  nobody\n")
    expect { doc.with_user(0, "other") }.to raise_error(ArgumentError)
  end

  it "exposes all USER instructions in source order and rejects ambiguity" do
    doc = DAST.parse("FROM scratch\nUSER root\nRUN true\nUSER nobody\n")
    stage = doc.stage(0)
    expect(stage.users.map { |node| node.identity.source }).to eq(%w[root nobody])
    expect(stage.users).to be_frozen
    expect { stage.user }.to raise_error(DAST::CardinalityError, /found 2/)
    expect { doc.with_user(0, "other") }.to raise_error(DAST::CardinalityError, /found 2/)
    expect(doc.to_source).to eq("FROM scratch\nUSER root\nRUN true\nUSER nobody\n")
  end

  it "rejects missing singular USER while allowing an empty collection" do
    stage = DAST.parse("FROM scratch\n").stage(0)
    expect(stage.users).to be_empty
    expect { stage.user }.to raise_error(DAST::CardinalityError, /found 0/)
  end

  it "exposes ambiguous stage matches instead of discarding them" do
    doc = DAST.parse("FROM scratch AS x\nFROM scratch AS X\n")
    expect(doc.matching_stages("x").map(&:index)).to eq([0, 1])
    expect(doc.matching_stages("missing")).to be_empty
    expect { doc.stage("x") }.to raise_error(DAST::CardinalityError, /found 2/)
    expect { doc.stage("missing") }.to raise_error(DAST::CardinalityError, /found 0/)
  end

  it "provides iterable typed selections at document and stage scope" do
    expect(document.instructions_of(DAST::User).size).to eq(2)
    expect(document.stage("builder").instructions_of(DAST::Run).size).to eq(1)
    expect(document.stage("builder").instructions_of(DAST::Copy)).to be_empty
  end

  it "allows explicit selection of a repeated instruction by source span" do
    doc = DAST.parse("FROM scratch\nUSER root\nUSER nobody\n")
    selected = doc.stage(0).users.fetch(1)
    edited = doc.replace(selected.identity.byte_range, "other")
    expect(edited.to_source).to eq("FROM scratch\nUSER root\nUSER other\n")
  end
end
