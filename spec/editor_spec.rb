require "dast"

RSpec.describe "unified construction and editing DSL" do
  it "builds a document using the same verbs as editing" do
    document = DAST.build do
      from("debian:12", as: "builder") do
        workdir("/workspace").user("1000").append_run("make")
      end
      from("scratch", as: "runtime") do
        append_copy("/workspace/app", "/app", from: "builder")
      end
    end
    expect(document.to_source).to eq("FROM debian:12 AS builder\nWORKDIR /workspace\nUSER 1000\nRUN make\nFROM scratch AS runtime\nCOPY --from=builder /workspace/app /app\n")
    updated = document.edit do
      from("debian:trixie", as: "builder") do
        workdir("/app").user("2000")
      end
    end
    expect(updated.to_source).to eq(document.to_source.sub("debian:12", "debian:trixie").sub("WORKDIR /workspace", "WORKDIR /app").sub("USER 1000", "USER 2000"))
    expect(updated.edit { stage("builder") { workdir("/app").user("2000") } }.to_source).to eq(updated.to_source)
  end

  it "inserts missing singleton instructions within the selected stage" do
    original = DAST.parse("FROM debian AS a\r\n# custom\r\nFROM scratch AS b\r\n")
    edited = original.edit { stage("a") { user("1000") } }
    expect(edited.to_source).to eq("FROM debian AS a\r\nUSER 1000\r\n# custom\r\nFROM scratch AS b\r\n")
  end

  it "preserves authored spelling when modifying existing tokens" do
    source = "FROM debian AS a\r\n  uSeR   root  \r\n"
    expect(DAST.parse(source).edit { stage("a") { user("1000") } }.to_source).to eq(source.sub("root", "1000"))
  end

  it "rejects ambiguity and leaves the original unchanged after earlier edits" do
    source = "FROM debian AS a\nUSER root\nUSER nobody\n"
    original = DAST.parse(source)
    expect do
      original.edit do
        stage("a") { base_image("scratch").user("1000") }
      end
    end.to raise_error(DAST::CardinalityError, /found 2/)
    expect(original.to_source).to eq(source)
  end

  it "rejects duplicate named stages" do
    original = DAST.parse("FROM scratch AS a\nFROM scratch AS A\n")
    expect { original.edit { from("debian", as: "a") } }.to raise_error(DAST::CardinalityError)
  end

  it "explicitly appends repeated instructions" do
    document = DAST.build do
      from("scratch") { append_run("one").append_run("one") }
    end
    expect(document.stage(0).instructions.map(&:keyword)).to eq(%w[RUN RUN])
  end

  it "preserves an empty edit byte for byte" do
    original = DAST.parse("# custom\r\nFROM scratch")
    expect(original.edit {}.to_source).to eq(original.to_source)
  end

  it "does not allow an append to disappear into a continuation" do
    original = DAST.parse("FROM scratch\nRUN echo \\")
    expect { original.edit { stage(0) { user("root") } } }.to raise_error(ArgumentError)
  end

  it "rejects multiline injection through singleton values" do
    expect { DAST.build { from("scratch") { user("root\nRUN true") } } }.to raise_error(ArgumentError)
  end

  it "constructs and edits exec-form CMD through the same verb" do
    document = DAST.build { from("scratch") { cmd(["echo", "hello world"]) } }
    expect(document.to_source).to eq("FROM scratch\nCMD [\"echo\",\"hello world\"]\n")
    source = "FROM scratch\r\n  cMd   [\"echo\", \"old\"]  \r\n"
    original = DAST.parse(source)
    expect(original.edit { stage(0) { cmd(["echo", "old"]) } }.to_source).to eq(source)
    expect(original.edit { stage(0) { cmd(["echo", "new"]) } }.to_source).to eq("FROM scratch\r\n  cMd   [\"echo\",\"new\"]  \r\n")
  end

  it "rejects ambiguous and unsupported CMD edits" do
    expect { DAST.parse("FROM scratch\nCMD [\"a\"]\nCMD [\"b\"]\n").edit { stage(0) { cmd(["c"]) } } }.to raise_error(DAST::CardinalityError)
    expect { DAST.parse("FROM scratch\nCMD echo a\n").edit { stage(0) { cmd(["c"]) } } }.to raise_error(ArgumentError)
  end

  it "generates a complete apt transaction in one RUN and supports fluent chaining" do
    document = DAST.build do
      from("debian:trixie") { apt_install(%w[g++ git libc6:amd64 cmake=3.25.1-1]).workdir("/app") }
    end
    expect(document.stage(0).instructions.map(&:keyword)).to eq(%w[RUN WORKDIR])
    expect(document.stage(0).instructions_of(DAST::Run).fetch(0).to_source).to eq(
      "RUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends g++ git libc6:amd64 cmake=3.25.1-1 && apt-get clean && rm -rf /var/lib/apt/lists/*\n"
    )
  end

  it "uses the same additive apt verb when editing existing source" do
    original = DAST.parse("FROM debian:trixie\r\n# authored\r\n")
    edited = original.edit { stage(0) { apt_install(%w[git]) } }
    expect(edited.to_source).to eq("FROM debian:trixie\r\nRUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends git && apt-get clean && rm -rf /var/lib/apt/lists/*\r\n# authored\r\n")
    expect(original.to_source).to eq("FROM debian:trixie\r\n# authored\r\n")
  end

  it "rejects invalid packages before changing the document" do
    original = DAST.parse("FROM debian:trixie\n")
    [[], ["--yes"], ["git; echo bad"], ["$(echo git)"], ["git\nRUN true"], ["git other"], [nil]].each do |packages|
      expect { original.edit { stage(0) { apt_install(packages) } } }.to raise_error(ArgumentError)
    end
    expect(original.to_source).to eq("FROM debian:trixie\n")
  end
end
