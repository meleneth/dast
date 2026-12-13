require_relative "scanner"

module DAST
  class Line
    attr_reader :offset, :source

    def initialize(offset, source)
      @offset = offset
      @source = source.freeze
      freeze
    end

    def byte_range
      offset...(offset + source.bytesize)
    end
  end

  class Document
    attr_reader :lines, :nodes

    def initialize(source)
      raise TypeError, "source must be a String" unless source.is_a?(String)

      @source = source.b.freeze
      offset = 0
      @lines = @source.each_line("\n").map do |line|
        node = Line.new(offset, line)
        offset += line.bytesize
        node
      end.freeze
      @nodes = Scanner.new(@lines).nodes
      freeze
    end

    def to_source
      lines.map(&:source).join.b
    end

    def instructions
      nodes.select { |node| node.kind == :instruction }.freeze
    end

    def stages
      result = []
      current = nil
      members = []
      instructions.each do |instruction|
        if instruction.is_a?(From)
          result << Stage.new(result.size, current, members) if current
          current = instruction
          members = []
        elsif current
          members << instruction
        end
      end
      result << Stage.new(result.size, current, members) if current
      result.freeze
    end

    def matching_stages(selector)
      stages.select do |candidate|
        selector.is_a?(Integer) ? candidate.index == selector :
          selector.is_a?(String) && candidate.name&.casecmp?(selector)
      end.freeze
    end

    def stage(selector)
      DAST.exactly_one(matching_stages(selector), "stage #{selector.inspect}")
    end

    def instructions_of(type)
      instructions.select { |instruction| instruction.is_a?(type) }.freeze
    end

    def with_base_image(selector, image)
      token = stage(selector).from.image
      raise ArgumentError, "unsupported FROM syntax" unless token
      replace_token(token, image)
    end

    def with_user(selector, identity)
      token = stage(selector).user.identity
      raise ArgumentError, "no editable USER instruction in stage" unless token
      replace_token(token, identity)
    end

    def replace_token(token, value)
      unless value.is_a?(String) && value.b.match?(/\A[a-zA-Z0-9_.$:{}@\/+-]+\z/n) &&
             !value.start_with?("-")
        raise ArgumentError, "replacement must be one unquoted token"
      end
      replace(token.byte_range, value)
    end
    private :replace_token

    def replace(range, replacement)
      unless range.is_a?(Range) && range.exclude_end? &&
             range.begin.is_a?(Integer) && range.end.is_a?(Integer) &&
             range.begin >= 0 && range.end >= range.begin &&
             range.end <= @source.bytesize
        raise RangeError, "expected an in-bounds exclusive byte range"
      end
      raise TypeError, "replacement must be a String" unless replacement.is_a?(String)

      self.class.new(@source.byteslice(0, range.begin) +
                     replacement.b +
                     @source.byteslice(range.end, @source.bytesize - range.end))
    end
  end
end
