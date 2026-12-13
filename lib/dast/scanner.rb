module DAST
  class Node
    attr_reader :kind, :keyword, :lines

    def initialize(kind, lines, keyword = nil)
      @kind = kind
      @lines = lines.dup.freeze
      @keyword = keyword&.freeze
      freeze
    end

    def to_source
      lines.map(&:source).join.b
    end

    def byte_range
      lines.first.offset...lines.last.byte_range.end
    end
  end

  # Conservative structural scanner, not a shell or Dockerfile validator.
  class Scanner
    def initialize(lines)
      @lines = lines
      @escape = "\\"
      @directives = true
      @seen = {}
    end

    def nodes
      result = []
      i = 0
      while i < @lines.length
        line = @lines[i]
        source = body(line)
        if source.match?(/\A[ \t]*\z/n)
          @directives = false
          result << Node.new(:blank, [line])
        elsif source.match?(/\A[ \t]*#/n)
          directive = source.match(/\A[ \t]*#[ \t]*(syntax|escape|check)[ \t]*=[ \t]*(.*?)[ \t]*\z/in)
          key = directive && directive[1].downcase
          if @directives && directive && !@seen[key]
            @seen[key] = true
            @escape = directive[2] if key == "escape" && ["\\", 96.chr].include?(directive[2])
            result << Node.new(:directive, [line], key)
          else
            @directives = false
            result << Node.new(:comment, [line])
          end
        else
          @directives = false
          start = i
          keyword = source[/\A[ \t]*([a-z]+)(?=[ \t]|\z)/in, 1]&.upcase
          logical = source
          while continued?(logical) && i + 1 < @lines.length
            logical = logical.sub(/[ \t]*\z/n, "").byteslice(0...-1)
            i += 1
            while i < @lines.length && body(@lines[i]).match?(/\A[ \t]*(?:#.*)?\z/n)
              i += 1
            end
            if i == @lines.length
              i -= 1
              break
            end
            logical += body(@lines[i])
          end
          if %w[RUN COPY ADD].include?(keyword)
            heredocs(logical).each do |delimiter, strip_tabs|
              while i + 1 < @lines.length
                i += 1
                candidate = body(@lines[i])
                candidate = candidate.sub(/\A\t+/n, "") if strip_tabs
                break if candidate == delimiter
              end
            end
          end
          type = keyword ? INSTRUCTION_TYPES.fetch(keyword, Instruction) : Node
          result << type.new(keyword ? :instruction : :unknown, @lines[start..i], keyword)
        end
        i += 1
      end
      result.freeze
    end

    private

    def body(line)
      line.source.sub(/\r?\n\z/n, "")
    end

    def continued?(source)
      tail = source.sub(/[ \t]*\z/n, "")
      count = 0
      tail.bytes.reverse_each do |byte|
        break unless byte == @escape.getbyte(0)
        count += 1
      end
      count.odd?
    end

    # Recognize common unquoted and quoted delimiter words outside quoted
    # arguments. Full shell tokenization is intentionally deferred.
    def heredocs(source)
      return [] if source.match?(/\A[ \t]*[a-z]+[ \t]+\[/in)
      result = []
      quote = nil
      i = 0
      while i < source.bytesize
        char = source.getbyte(i)
        if quote
          if char == quote
            quote = nil
          elsif char == 92 && quote == 34
            i += 1
          end
        elsif char == 34 || char == 39
          quote = char
        elsif char == 92
          i += 1
        elsif char == 60 && source.getbyte(i + 1) == 60
          if source.getbyte(i + 2) == 60
            i += 2
          else
            match = /\A<<(-?)[ \t]*(?:'([a-zA-Z0-9_.-]+)'|"([a-zA-Z0-9_.-]+)"|([a-zA-Z0-9_.-]+))/n.match(source.byteslice(i..))
            if match
              result << [match[2] || match[3] || match[4], match[1] == "-"]
              i += match[0].bytesize - 1
            end
          end
        end
        i += 1
      end
      result
    end
  end
end

require_relative "instruction"
