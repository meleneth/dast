module DAST
  class CardinalityError < ArgumentError; end

  def self.exactly_one(matches, description)
    unless matches.size == 1
      raise CardinalityError, "#{description}: expected exactly one match, found #{matches.size}"
    end
    matches.fetch(0)
  end

  class Token
    attr_reader :source, :byte_range

    def initialize(source, offset)
      @source = source.freeze
      @byte_range = (offset...(offset + source.bytesize)).freeze
      freeze
    end
  end

  class Instruction < Node
    # Only expose editable tokens when the entire instruction fits the
    # deliberately narrow, unambiguous single-line grammar.
    def simple_tokens
      return nil unless lines.size == 1
      source = lines.first.source.sub(/\r?\n\z/n, "")
      match = /\A[ \t]*[a-z]+[ \t]+([^ \t]+(?:[ \t]+[^ \t]+)*)[ \t]*\z/in.match(source)
      return nil unless match
      return nil if match[1].match?(/['"\\\x60#\x00-\x08\x0a-\x1f]/n)

      tokens = []
      match[1].to_enum(:scan, /[^ \t]+/n).each do
        part = Regexp.last_match
        tokens << Token.new(part[0], lines.first.offset + match.begin(1) + part.begin(0))
      end
      tokens.freeze
    end
  end

  class From < Instruction
    def components
      tokens = simple_tokens
      return nil unless tokens
      args = tokens.dup
      platform = args.shift if args.first&.source&.start_with?("--platform=")
      image = args.shift
      return nil unless image && !image.source.start_with?("-")
      name = nil
      unless args.empty?
        return nil unless args.size == 2 && args.first.source.casecmp?("AS")
        name = args.last
        return nil unless name.source.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_.-]*\z/n)
      end
      [platform, image, name].freeze
    end

    def image
      components&.fetch(1)
    end

    def stage_name
      components&.fetch(2)&.source
    end
  end

  class User < Instruction
    def identity
      tokens = simple_tokens
      tokens.first if tokens && tokens.size == 1 && !tokens.first.source.start_with?("-")
    end
  end

  class Run < Instruction; end
  class Copy < Instruction; end
  class Env < Instruction; end
  class Arg < Instruction; end
  class Label < Instruction; end

  INSTRUCTION_TYPES = {
    "FROM" => From, "USER" => User, "RUN" => Run,
    "COPY" => Copy, "ENV" => Env, "ARG" => Arg, "LABEL" => Label
  }.freeze

  class Stage
    attr_reader :index, :from, :instructions

    def initialize(index, from, instructions)
      @index = index
      @from = from
      @instructions = instructions.dup.freeze
      freeze
    end

    def name
      from.stage_name
    end

    def instructions_of(type)
      instructions.select { |instruction| instruction.is_a?(type) }.freeze
    end

    def users
      instructions_of(User)
    end

    def user
      DAST.exactly_one(users, "USER in stage #{index}")
    end
  end
end
