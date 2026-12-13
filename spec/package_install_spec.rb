require "dast"

RSpec.describe "package installation generators" do
  def generated(&block)
    DAST.build { from("debian", &block) }.to_source
  end

  it "supports pip constraints, requirements, and local packages" do
    expect(generated { pip_install("./local", requirements: ["requirements.txt"], constraints: ["constraints.txt"]) }).to include("RUN pip install --no-cache-dir --constraint constraints.txt --requirement requirements.txt ./local\n")
  end

  it "supports RubyGems and explicit versions" do
    expect(generated { gem_install("bundler", version: "2.6.9") }).to include("RUN gem install --no-document --version 2.6.9 bundler\n")
  end

  it "supports npm project and global installation" do
    expect(generated { npm_install }).to include("RUN npm install\n")
    expect(generated { npm_install("typescript", global: true) }).to include("RUN npm install --global typescript\n")
  end

  it "supports locked Cargo installation and explicit versions" do
    expect(generated { cargo_install("ripgrep", version: "14.1.1") }).to include("RUN cargo install --locked --version 14.1.1 ripgrep\n")
  end

  it "escapes shell metacharacters as literal arguments" do
    expect(generated { pip_install("a; echo b") }).to include("a\\;\\ echo\\ b")
  end

  it "rejects flag injection and ambiguous version selection" do
    expect { generated { npm_install("--global") } }.to raise_error(ArgumentError)
    expect { generated { gem_install("a", "b", version: "1") } }.to raise_error(ArgumentError)
    expect { generated { cargo_install } }.to raise_error(ArgumentError)
    expect { generated { pip_install } }.to raise_error(ArgumentError)
  end
end
