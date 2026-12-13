require "dast"

RSpec.describe "stage dependency graph" do
  let(:source) { "FROM debian AS Build\r\nFROM Build AS test\r\nCOPY --from=0 /a /b\r\nFROM scratch AS final\r\nCOPY --from=BUILD /a /b\r\nCOPY --from=busybox /bin/sh /sh\r\n" }
  let(:document) { DAST.parse(source) }

  it "exposes internal edges, numeric references and external references" do
    graph = document.stage_graph
    expect(graph.dependencies(1)).to eq([0])
    expect(graph.dependencies(2)).to eq([0])
    expect(graph.dependents(0)).to eq([1, 2])
    expect(graph.references.select(&:external?).map { |ref| ref.token.source }).to eq(%w[debian scratch busybox])
  end

  it "renames only alias and named reference tokens" do
    updated = document.edit { stage("Build").rename("compile") }
    expect(updated.to_source).to eq(source.sub("AS Build", "AS compile").sub("FROM Build", "FROM compile").sub("--from=BUILD", "--from=compile"))
    expect(updated.stage_graph.dependencies(2)).to eq([0])
    expect(document.to_source).to eq(source)
  end

  it "rejects collisions with aliases and external references" do
    expect { document.rename_stage(0, "final") }.to raise_error(DAST::CardinalityError)
    expect { document.rename_stage(0, "busybox") }.to raise_error(DAST::ReferenceError)
  end

  it "rejects numeric references outside the stage list and cycles" do
    expect { DAST.parse("FROM scratch\nCOPY --from=2 /a /b\n").stage_graph }.to raise_error(DAST::ReferenceError)
    expect { DAST.parse("FROM scratch AS a\nCOPY --from=b /a /b\nFROM scratch AS b\nCOPY --from=a /a /b\n").stage_graph }.to raise_error(DAST::ReferenceError)
  end

  it "refuses unsupported reference-bearing syntax before changing bytes" do
    ["RUN --mount=type=bind,from=a,target=/x true", "COPY --from=$STAGE /a /b", "ONBUILD COPY --from=a /a /b"].each do |instruction|
      doc = DAST.parse("FROM scratch AS a\nFROM scratch\n#{instruction}\n")
      expect { doc.rename_stage(0, "build") }.to raise_error(DAST::ReferenceError)
    end
  end
end
