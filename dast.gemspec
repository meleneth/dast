require_relative "lib/dast/version"
Gem::Specification.new do |spec|
  spec.name = "dast"
  spec.version = DAST::VERSION
  spec.summary = "Lossless Dockerfile source tooling"
  spec.authors = ["Mel"]
  spec.homepage = "https://github.com/meleneth/dast"
  spec.required_ruby_version = ">= 3.1"
  spec.files = Dir["lib/**/*.rb", "README.md"]
  spec.add_development_dependency "rspec", "~> 3.13"
end
