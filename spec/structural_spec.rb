require "dast"

RSpec.describe "structural stage operations" do
  it "constructs COPY flags and exposes typed paths" do
    doc = DAST.build do
      from("scratch") { append_copy("vendor/*", "./vendor/", chown: "rails:rails").expose(8080) }
    end
    copy = doc.stage(0).instructions_of(DAST::Copy).fetch(0)
    expect(copy.sources).to eq(["vendor/*"])
    expect(copy.destination).to eq("./vendor/")
    expect(copy.flags).to eq("chown" => "rails:rails")
  end

  it "inserts a fragment using the same vocabulary, preserving neighbors" do
    doc = DAST.parse("FROM scratch\r\nCOPY Gemfile Gemfile.lock ./\r\nRUN bundle install\r\n")
    edited = doc.edit do
      stage(0) do
        insert_before(select_copy { |copy| copy.sources == %w[Gemfile Gemfile.lock] }) do
          append_run "mkdir -p /bundle"
          append_copy "localgems/*", "/localgems/"
        end
      end
    end
    expect(edited.to_source).to eq("FROM scratch\r\nRUN mkdir -p /bundle\r\nCOPY localgems/* /localgems/\r\nCOPY Gemfile Gemfile.lock ./\r\nRUN bundle install\r\n")
  end

  it "rejects stale nodes and ambiguous selections" do
    doc = DAST.parse("FROM scratch\nCOPY a b\nCOPY a c\n")
    expect { doc.edit { stage(0) { select_copy { |copy| copy.sources == ["a"] } } } }.to raise_error(DAST::CardinalityError)
    expect do
      doc.edit do
        stage(0) do
          node = copies.fetch(0)
          expose(80)
          remove(node)
        end
      end
    end.to raise_error(DAST::StaleNodeError)
  end

  it "replaces and removes explicitly selected COPY instructions" do
    doc = DAST.parse("FROM scratch\nCOPY a b\nCOPY c d\n")
    edited = doc.edit do
      stage(0) do
        replace_copy(copies.fetch(0), "x", "b", from: "build")
        remove(copies.fetch(1))
      end
    end
    expect(edited.to_source).to eq("FROM scratch\nCOPY --from=build x b\n")
  end
end
