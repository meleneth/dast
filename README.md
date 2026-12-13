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

## Structural editing

`document.stages`, `document.stage("builder")`, and `document.stage(0)` expose stage structure. `document.with_base_image("builder", "debian:trixie")` and `document.with_user(0, "1000:1000")` return new documents, replacing only the selected original token. The latter edits the unique explicit USER in the selected stage, not inherited defaults. Missing, ambiguous, or unsupported syntax raises ArgumentError. Initially only unambiguous single-line tokens are editable; typed RUN/COPY/ENV/ARG nodes retain opaque arguments. No dependency resolution yet.

### Cardinality contract

Plural accessors (`instructions`, `instructions_of(type)`, `stages`, `matching_stages(selector)`, `stage.users`) return frozen collections in source order, including zero or multiple matches. Singular selection helpers (`stage(selector)`, `stage.user`) require exactly one match and raise `DAST::CardinalityError < ArgumentError` otherwise. Mutation shortcuts use those same checks, including unsupported nodes in match counts. Never silently choose first or last. For deliberate edits to repeated instructions, explicitly select a node from the iterable and use its token byte range with `document.replace`. Re-select nodes from the new document after each edit because offsets belong to the original snapshot.


## One construction and editing vocabulary

```ruby
document = DAST.build do
  from("debian:trixie", as: "builder") do
    workdir("/workspace").user("1000").append_run("make")
  end
end

edited = document.edit do
  stage("builder") do
    workdir("/app").user("2000")
  end
end
```

Build is edit on an empty document. Both use the same Editor and StageEditor classes. Named FROM and singleton USER/WORKDIR are upserts: zero matches inserts, one updates, multiple raises. Unnamed FROM explicitly appends a stage. RUN and COPY use explicit append verbs and are not idempotent. Stage contexts resolve the current snapshot after each operation. Published documents remain immutable; an exception from a block leaves the original untouched. The existing strict with_user API still requires exactly one existing USER.

This first DSL supports only single-line insertion and unambiguous token edits. Shell command text is authored explicitly, not evaluated. Complex instruction construction and explicit repeated-node editing are future work.

`apt_install(%w[git cmake])` appends one shell-form RUN containing apt-get update, upgrade, install without recommends, clean, and removal of package indexes. It accepts literal Debian package specifications only and returns the stage context. Like append_run, it is additive, not an upsert; it does not infer the image's distribution, user or shell. Output is currently a single physical line.

## Static stage graph

`document.stage_graph` exposes references, dependency and dependent stage indexes. Simple FROM and COPY/ADD --from references are recognized; unmatched names are external image or named-context candidates, not proof of missing stages. Numeric COPY references are checked for bounds, cycles and duplicate aliases are rejected. `document.edit { stage("builder").rename("compile") }` rewrites only alias and named reference spans, leaves numeric references unchanged and checks the resulting graph. Unsupported FROM/COPY forms, dynamic references, RUN mount/reference syntax, ONBUILD and unknown instructions fail closed. This is a conservative static subset, not full BuildKit validation. Stage deletion and reordering are not implemented.
