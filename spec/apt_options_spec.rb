require "dast"

RSpec.describe "APT generator options" do
  it "preserves the default transaction spelling" do
    doc = DAST.build { from("debian") { apt_install(%w[git]) } }
    expect(doc.to_source).to eq("FROM debian\nRUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends git && apt-get clean && rm -rf /var/lib/apt/lists/*\n")
  end

  it "supports noninteractive installation without upgrading" do
    doc = DAST.build { from("debian") { apt_install(%w[git], upgrade: false, noninteractive: true, multiline: true) } }
    expect(doc.stage(0).instructions.size).to eq(1)
    expect(doc.to_source).to eq("FROM debian\nRUN apt-get update \\\n    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git \\\n    && apt-get clean \\\n    && rm -rf /var/lib/apt/lists/*\n")
  end

  it "applies noninteractive mode to upgrade as well" do
    doc = DAST.build { from("debian") { apt_install(%w[git], noninteractive: true) } }
    expect(doc.to_source).to include("DEBIAN_FRONTEND=noninteractive apt-get upgrade -y")
  end
end
