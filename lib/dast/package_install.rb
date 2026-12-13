require "shellwords"

module DAST
  class StageEditor
    # All arguments are literal shell words, never arbitrary shell fragments.
    def pip_install(*packages, requirements: [], constraints: [])
      validate_install_list(requirements)
      validate_install_list(constraints)
      validate_install_list(packages)
      raise ArgumentError, "pip requires packages or requirements" if packages.empty? && requirements.empty?
      args = ["pip", "install", "--no-cache-dir"]
      constraints.each { |path| args.concat(["--constraint", path]) }
      requirements.each { |path| args.concat(["--requirement", path]) }
      append_run(Shellwords.join(args + packages))
    end

    def gem_install(*packages, version: nil, documentation: false)
      validate_install_list(packages, nonempty: true)
      args = ["gem", "install"]
      args << "--no-document" unless documentation
      if version
        raise ArgumentError, "version requires exactly one gem" unless packages.size == 1
        validate_install_list([version])
        args.concat(["--version", version])
      end
      append_run(Shellwords.join(args + packages))
    end

    def npm_install(*packages, global: false)
      validate_install_list(packages, nonempty: global)
      args = ["npm", "install"]
      args << "--global" if global
      append_run(Shellwords.join(args + packages))
    end

    def cargo_install(*crates, version: nil, locked: true)
      validate_install_list(crates, nonempty: true)
      args = ["cargo", "install"]
      args << "--locked" if locked
      if version
        raise ArgumentError, "version requires exactly one crate" unless crates.size == 1
        validate_install_list([version])
        args.concat(["--version", version])
      end
      append_run(Shellwords.join(args + crates))
    end

    private

    def validate_install_list(values, nonempty: false)
      unless values.is_a?(Array) && (!nonempty || !values.empty?) &&
             values.all? { |value| value.is_a?(String) && !value.empty? &&
               !value.start_with?("-") && !value.match?(/[\x00-\x1f\x7f]/) }
        raise ArgumentError, "expected literal package or option arguments"
      end
    end
  end
end
