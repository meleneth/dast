require "dast"

RSpec.describe "multiline insertion" do
  it "preserves a logical RUN and CRLF" do
    doc = DAST.parse("FROM scratch\r\nCOPY a b\r\n")
    edited = doc.edit do
      stage(0) do
        insert_before(copies.fetch(0)) { append_run "one \\\n    && two" }
      end
    end
    expect(edited.to_source).to eq("FROM scratch\r\nRUN one \\\r\n    && two\r\nCOPY a b\r\n")
    expect(edited.stage(0).instructions.size).to eq(2)
  end

  it "rejects incomplete and multiple instructions" do
    doc = DAST.parse("FROM scratch\n")
    ["echo hi \\", "echo hi\nUSER root", "cat <<EOF\nhello"].each do |source|
      expect { doc.edit { stage(0) { append_run(source) } } }.to raise_error(ArgumentError)
    end
  end
end
