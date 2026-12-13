require "json"

module DAST
  # One transaction-scoped vocabulary for building and editing.
  class Editor
    attr_reader :document

    def initialize(document)
      @document = document
    end

    def stage(selector, &block)
      selected = document.stage(selector)
      context = StageEditor.new(self, selected.index)
      context.instance_eval(&block) if block
      context
    end

    # Named FROM is an upsert; unnamed FROM always appends a new stage.
    def from(image, as: nil, &block)
      validate_token(image)
      if as
        raise ArgumentError, "invalid stage name" unless as.is_a?(String) && as.match?(/\A[a-zA-Z][a-zA-Z0-9_.-]*\z/)
        matches = document.matching_stages(as)
        if matches.any?
          selected = DAST.exactly_one(matches, "stage #{as.inspect}")
          context = stage(selected.index)
          context.base_image(image)
          context.instance_eval(&block) if block
          return context
        end
        if document.stages.any? { |item| item.from.components.nil? }
          raise ArgumentError, "cannot establish stage-name uniqueness"
        end
      end
      index = document.stages.size
      append_at(document.to_source.bytesize, "FROM #{image}#{as ? " AS #{as}" : ""}")
      unless document.stages.size == index + 1
        raise ArgumentError, "FROM did not create exactly one stage"
      end
      stage(index, &block)
    end

    def update(document)
      @document = document
    end

    def validate_token(value)
      unless value.is_a?(String) && value.b.match?(/\A[a-zA-Z0-9_.$:{}@\/+-]+\z/n) && !value.start_with?("-")
        raise ArgumentError, "expected one unquoted token"
      end
    end

    def append_at(offset, source)
      raise ArgumentError, "expected a single physical instruction" unless source.is_a?(String) && !source.match?(/[\r\n\x00]/)
      candidate = DAST.parse(source)
      node = DAST.exactly_one(candidate.instructions, "appended instruction")
      raise ArgumentError, "invalid instruction boundary" unless candidate.nodes.size == 1 && node.to_source == source.b
      bytes = document.to_source
      newline = document.lines.reverse_each.find { |line| line.source.end_with?("\n") }&.source&.end_with?("\r\n") ? "\r\n" : "\n"
      prefix = offset.positive? && bytes.getbyte(offset - 1) != 10 ? newline : ""
      updated = document.replace(offset...offset, prefix + source + newline)
      inserted = updated.instructions.select { |item| item.byte_range.begin == offset + prefix.bytesize }
      actual = DAST.exactly_one(inserted, "inserted instruction")
      unless actual.keyword == node.keyword && actual.to_source == (source + newline).b
        raise ArgumentError, "insertion changed instruction boundaries"
      end
      # Existing nodes must survive unchanged, including the previous final
      # node whose missing line terminator may have been supplied.
      expected = document.nodes.map(&:to_source)
      observed = updated.nodes.reject { |item| item.equal?(actual) }.map(&:to_source)
      if !prefix.empty?
        previous = document.nodes.index { |item| item.byte_range.end == offset }
        expected[previous] += prefix if previous
      end
      raise ArgumentError, "insertion changed existing nodes" unless expected == observed
      update(updated)
    end
  end

  class StageEditor
    def initialize(editor, index)
      @editor = editor
      @index = index
    end

    def current
      @editor.document.stage(@index)
    end

    def instructions
      current.instructions
    end

    def users
      current.users
    end

    def rename(name)
      @editor.update(@editor.document.rename_stage(@index, name))
      self
    end

    def base_image(value)
      @editor.update(@editor.document.with_base_image(@index, value))
      self
    end

    def user(value)
      singleton("USER", value)
    end

    def workdir(value)
      singleton("WORKDIR", value)
    end

    # RUN and COPY are repeatable: these verbs explicitly append.
    def append_run(command)
      raise ArgumentError, "expected nonempty shell source" unless command.is_a?(String) && !command.strip.empty?
      append_instruction("RUN #{command}")
    end

    # Explicitly additive, just like append_run. Package arguments are
    # literal Debian package names (optionally architecture/version qualified).
    def apt_install(packages)
      unless packages.is_a?(Array) && !packages.empty? &&
             packages.all? { |package| package.is_a?(String) &&
               package.match?(/\A[a-z0-9][a-z0-9+.-]+(?::[a-z0-9][a-z0-9-]*)?(?:=[a-zA-Z0-9][a-zA-Z0-9.+:~_-]*)?\z/) }
        raise ArgumentError, "expected nonempty array of literal Debian package specifications"
      end
      append_run([
        "apt-get update",
        "apt-get upgrade -y",
        "apt-get install -y --no-install-recommends #{packages.join(' ')}",
        "apt-get clean",
        "rm -rf /var/lib/apt/lists/*"
      ].join(" && "))
    end

    def cmd(argv)
      unless argv.is_a?(Array) && !argv.empty? && argv.all? { |value| value.is_a?(String) && !value.include?("\x00") }
        raise ArgumentError, "CMD requires a nonempty array of strings"
      end
      matches = instructions.select { |node| node.keyword == "CMD" }
      source = "CMD #{JSON.generate(argv)}"
      if matches.empty?
        append_instruction(source)
      else
        node = DAST.exactly_one(matches, "CMD in stage #{@index}")
        raise ArgumentError, "unsupported CMD syntax" unless node.lines.size == 1
        match = /\A[ \t]*cmd[ \t]+(\[.*\])[ \t]*(?:\r?\n)?\z/in.match(node.to_source)
        raise ArgumentError, "unsupported CMD syntax" unless match
        begin
          old = JSON.parse(match[1])
        rescue JSON::ParserError
          raise ArgumentError, "unsupported CMD syntax"
        end
        raise ArgumentError, "unsupported CMD syntax" unless old.is_a?(Array) && old.all? { |value| value.is_a?(String) }
        unless old == argv
          start = node.byte_range.begin + match.begin(1)
          @editor.update(@editor.document.replace(start...(start + match[1].bytesize), JSON.generate(argv)))
        end
      end
      self
    end

    def append_copy(*paths, from: nil)
      raise ArgumentError, "COPY requires source and destination" unless paths.size >= 2
      paths.each { |path| @editor.validate_token(path) }
      @editor.validate_token(from) if from
      append_instruction("COPY #{from ? "--from=#{from} " : ""}#{paths.join(' ')}")
    end

    private

    def singleton(keyword, value)
      @editor.validate_token(value)
      matches = instructions.select { |node| node.keyword == keyword }
      if matches.empty?
        append_instruction("#{keyword} #{value}")
      else
        node = DAST.exactly_one(matches, "#{keyword} in stage #{@index}")
        tokens = node.simple_tokens
        unless tokens && tokens.size == 1 && !tokens.first.source.start_with?("-")
          raise ArgumentError, "unsupported #{keyword} syntax"
        end
        @editor.update(@editor.document.replace(tokens.first.byte_range, value))
      end
      self
    end

    def append_instruction(source)
      selected = current
      anchor = selected.instructions.last || selected.from
      @editor.append_at(anchor.byte_range.end, source)
      self
    end
  end

  class Document
    def edit(&block)
      raise ArgumentError, "edit requires a block" unless block
      editor = Editor.new(self)
      editor.instance_eval(&block)
      editor.document
    end
  end

  def self.build(&block)
    parse("").edit(&block)
  end
end
