module DAST
  module Declarations
    KEY = /\A[a-zA-Z_][a-zA-Z0-9_]*\z/
    LABEL_KEY = /\A[a-zA-Z0-9_][a-zA-Z0-9_.-]*\z/
    VALUE = /"(?:[^"\\\r\n]|\\[^\r\n])*"|'[^'\r\n]*'|[^ \t\r\n"'\\]*/

    def self.entries(node)
      return nil unless node.lines.size == 1
      line = node.to_source.sub(/\r?\n\z/n, "")
      header = /\A[ \t]*[a-z]+[ \t]+/in.match(line)
      return nil unless header
      pos = header.end(0)
      result = []
      pattern = node.keyword == "LABEL" ? LABEL_KEY : KEY
      while pos < line.bytesize
        break if line.byteslice(pos..).match?(/\A[ \t]*\z/n)
        match = /\G([a-zA-Z0-9_.-]+)(?:=(#{VALUE}))?(?=[ \t]|\z)/n.match(line, pos)
        return nil unless match && pattern.match?(match[1])
        return nil if node.keyword != "ARG" && match[2].nil?
        result << [match[1].freeze, match[2]&.freeze,
                   ((node.byte_range.begin + match.begin(0))...(node.byte_range.begin + match.end(0))).freeze].freeze
        pos = match.end(0)
        pos += 1 while [32, 9].include?(line.getbyte(pos))
      end
      return nil if result.empty? || (node.keyword == "ARG" && result.size != 1)
      result.freeze
    end

    def self.assignment(keyword, key, value)
      pattern = keyword == "LABEL" ? LABEL_KEY : KEY
      raise ArgumentError, "invalid #{keyword} key" unless key.is_a?(String) && pattern.match?(key)
      return key if keyword == "ARG" && value.nil?
      unless value.is_a?(String) && !value.match?(/[\x00-\x1f\x7f]/)
        raise ArgumentError, "expected a single-line declaration value"
      end
      escaped = value.gsub(/["\\]/) { |char| "\\#{char}" }
      "#{key}=\"#{escaped}\""
    end

    def self.set(editor, nodes, keyword, key, value)
      replacement = assignment(keyword, key, value)
      candidates = nodes.select { |node| node.keyword == keyword }
      entries = candidates.flat_map do |node|
        entries(node) || raise(ArgumentError, "unsupported #{keyword} declaration")
      end
      matches = entries.select { |entry| entry[0] == key }
      return false if matches.empty?
      original = DAST.exactly_one(matches, "#{keyword} #{key}")
      # Preserve existing spelling when it is exactly the requested value.
      raw = original[1]
      return true if raw == value || raw == replacement.split("=", 2)[1]
      updated = editor.document.replace(original[2], replacement)
      before = editor.document.instructions.map(&:keyword)
      raise ArgumentError, "declaration changed instruction boundaries" unless updated.instructions.map(&:keyword) == before
      editor.update(updated)
      true
    end
  end

  class Editor
    def arg(key, value = nil)
      globals = document.instructions.take_while { |node| !node.is_a?(From) }
      unless Declarations.set(self, globals, "ARG", key, value)
        first = document.stages.first
        offset = first ? first.from.byte_range.begin : document.to_source.bytesize
        append_at(offset, "ARG #{Declarations.assignment('ARG', key, value)}")
      end
      self
    end
  end

  class StageEditor
    def arg(key, value = nil)
      declaration("ARG", key, value)
    end

    def env(key, value)
      declaration("ENV", key, value)
    end

    def label(key, value)
      declaration("LABEL", key, value)
    end

    def entrypoint(argv)
      exec_instruction("ENTRYPOINT", argv, allow_empty: true)
    end

    def cmd(argv)
      exec_instruction("CMD", argv, allow_empty: false)
    end

    private

    def exec_instruction(keyword, argv, allow_empty:)
      unless argv.is_a?(Array) && (allow_empty || !argv.empty?) && argv.all? { |value| value.is_a?(String) && !value.include?("\x00") }
        raise ArgumentError, "#{keyword} requires an array of strings"
      end
      matches = instructions.select { |node| node.keyword == keyword }
      if matches.empty?
        append_instruction("#{keyword} #{JSON.generate(argv)}")
      else
        node = DAST.exactly_one(matches, "#{keyword} in stage #{@index}")
        match = /\A[ \t]*[a-z]+[ \t]+(\[.*\])[ \t]*(?:\r?\n)?\z/in.match(node.to_source)
        raise ArgumentError, "unsupported #{keyword} syntax" unless match && node.lines.size == 1
        begin
          old = JSON.parse(match[1])
        rescue JSON::ParserError
          raise ArgumentError, "unsupported #{keyword} syntax"
        end
        raise ArgumentError, "unsupported #{keyword} syntax" unless old.is_a?(Array) && old.all? { |value| value.is_a?(String) }
        unless old == argv
          offset = node.byte_range.begin + match.begin(1)
          @editor.update(@editor.document.replace(offset...(offset + match[1].bytesize), JSON.generate(argv)))
        end
      end
      self
    end

    def declaration(keyword, key, value)
      unless Declarations.set(@editor, instructions, keyword, key, value)
        append_instruction("#{keyword} #{Declarations.assignment(keyword, key, value)}")
      end
      self
    end
  end
end
