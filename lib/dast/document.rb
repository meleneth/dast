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
