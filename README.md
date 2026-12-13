# DAST

Lossless Dockerfile source tooling for Ruby. The primary invariant is byte-for-byte round trips, not Dockerfile evaluation or formatting.

```ruby
require "dast"
source = File.binread("Dockerfile")
document = DAST.parse(source)
raise "round trip failed" unless document.to_source == source
```

The initial layer is a physical-line concrete syntax tree with byte spans, including original line endings. It does not yet identify logical instructions, continuations, heredoc boundaries, stages, or parser directives semantically. All bytes are preserved, including invalid or unknown syntax. Byte-range replacement returns a newly parsed document; it does not mutate the original.

## Development

Ruby 3.1 or newer. Run `bundle install` and `bundle exec rspec`. No GitHub Actions are configured.

Next: logical instruction grouping (including escape directives and heredocs), a real-world fixture corpus, then typed instruction nodes and surgical structural edits. Shell syntax remains a separate concern.
