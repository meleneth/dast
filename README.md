# DAST

Lossless Dockerfile source tooling for Ruby. Byte-identical round trips are the primary invariant.

```ruby
require "dast"
source = File.binread("Dockerfile")
document = DAST.parse(source)
raise "round trip failed" unless document.to_source == source
```

Initial implementation: immutable physical-line nodes with byte ranges and surgical byte replacement. Logical instruction grouping, parser directives, continuations, heredocs, stage semantics and a real-world fixture corpus remain future work. Invalid and unknown syntax is preserved without validation. Shell parsing remains separate.

Development: Ruby 3.1+, `bundle install`, `bundle exec rspec`. No GitHub Actions configured.
