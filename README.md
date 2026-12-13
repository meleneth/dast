# DAST

Lossless Dockerfile source tooling for Ruby. Byte-identical round trips are the primary invariant.

```ruby
require "dast"
source = File.binread("Dockerfile")
document = DAST.parse(source)
raise "round trip failed" unless document.to_source == source
```

Initial implementation: immutable physical-line nodes with byte ranges and surgical byte replacement. Logical nodes now group common continuations, leading parser directives and common RUN/COPY/ADD heredocs. This scanner is conservative and is not a complete Dockerfile or shell grammar. Stage semantics and a real-world fixture corpus remain future work. Invalid and unknown syntax is preserved without validation. Shell parsing remains separate.

Development: Ruby 3.1+, `bundle install`, `bundle exec rspec`. No GitHub Actions configured.

`document.nodes` partitions the original bytes into directive, blank, comment, instruction and unknown nodes. `document.instructions` exposes instruction nodes with uppercase keywords and original byte ranges.

## Corpus

Synthetic fixtures are checked in. Three real-world Dockerfiles are pinned by upstream commit in `spec/fixtures/upstream.json` and fetched locally rather than redistributed. Run `ruby script/fetch-corpus.rb`, then `DAST_REQUIRE_UPSTREAM=1 bundle exec rspec`. The corpus asserts independent reconstruction and contiguous byte spans for both representations. Missing upstream fixtures are reported as pending unless strict mode is enabled.
