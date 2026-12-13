module DAST
  class StaleNodeError < ArgumentError; end

  class Copy
    def components
      tokens = simple_tokens
      return nil unless tokens
      flags = tokens.take_while { |token| token.source.start_with?("--") }
      paths = tokens.drop(flags.size)
      return nil if paths.size < 2 || paths.any? { |token| token.source.start_with?("[", "--") }
      return nil unless flags.all? { |token| token.source.match?(/\A--(?:from|chown|chmod)=[^ \t]+\z/n) }
      keys = flags.map { |token| token.source.split("=", 2).first }
      return nil unless keys.uniq.size == keys.size
      [flags.freeze, paths.freeze].freeze
    end

    def sources
      components&.last&.take(components.last.size - 1)&.map(&:source)&.freeze
    end

    def destination
      components&.last&.last&.source
    end

    def flags
      components&.first&.map { |token| token.source.delete_prefix("--").split("=", 2).map(&:freeze).freeze }&.to_h&.freeze
    end
  end

  class Editor
    def require_current_node(node)
      unless document.nodes.any? { |candidate| candidate.equal?(node) }
        raise StaleNodeError, "node does not belong to the current document snapshot"
      end
    end

    def change_instruction(node, source)
      require_current_node(node)
      raise ArgumentError, "FROM requires a stage operation" if node.keyword == "FROM"
      raise ArgumentError, "expected instruction" unless node.kind == :instruction
      ending = node.to_source[/\r?\n\z/n] || ""
      replacement = source.nil? ? "" : source.b + ending
      if source
        parsed = DAST.parse(replacement)
        candidate = DAST.exactly_one(parsed.instructions, "replacement")
        raise ArgumentError, "replacement must be one non-FROM instruction" unless parsed.nodes.size == 1 && candidate.keyword != "FROM"
      end
      updated = document.replace(node.byte_range, replacement)
      expected = document.nodes.flat_map { |item| item.equal?(node) ? (source ? [replacement] : []) : [item.to_source] }
      raise ArgumentError, "edit changed neighboring instruction boundaries" unless updated.nodes.map(&:to_source) == expected
      update(updated)
    end
  end

  class StageEditor
    def copies
      current.instructions_of(Copy)
    end

    def select_copy(&block)
      DAST.exactly_one(copies.select(&block), "COPY in stage #{@index}")
    end

    def remove(node)
      require_member(node)
      @editor.change_instruction(node, nil)
      self
    end

    def replace_copy(node, *paths, **flags)
      require_member(node)
      raise ArgumentError, "expected COPY" unless node.is_a?(Copy)
      @editor.change_instruction(node, copy_source(paths, **flags))
      self
    end

    def insert_before(node, &block)
      insert_relative(node, :before, &block)
    end

    def insert_after(node, &block)
      insert_relative(node, :after, &block)
    end

    def expose(port, protocol: nil)
      value = port.to_s
      unless value.match?(/\A[0-9]+\z/) && (1..65535).cover?(value.to_i) && [nil, "tcp", "udp"].include?(protocol)
        raise ArgumentError, "invalid exposed port or protocol"
      end
      spelling = protocol ? "#{value}/#{protocol}" : value
      matches = instructions.select { |node| node.keyword == "EXPOSE" }
      tokens = matches.flat_map do |node|
        node.simple_tokens || raise(ArgumentError, "unsupported EXPOSE syntax")
      end
      equivalent = tokens.select { |token| token.source.sub(/\/tcp\z/, "") == spelling.sub(/\/tcp\z/, "") }
      DAST.exactly_one(equivalent, "EXPOSE #{spelling}") if equivalent.size > 1
      append_instruction("EXPOSE #{spelling}") if equivalent.empty?
      self
    end

    def append_copy(*paths, **flags)
      append_instruction(copy_source(paths, **flags))
    end

    private

    def copy_source(paths, from: nil, chown: nil, chmod: nil)
      raise ArgumentError, "COPY requires source and destination" if paths.size < 2
      paths.each do |path|
        unless path.is_a?(String) && path.b.match?(/\A[a-zA-Z0-9_.$:{}@\/+*?\[\]-]+\z/n) && !path.start_with?("-", "[")
          raise ArgumentError, "unsupported unquoted COPY path"
        end
      end
      options = {from: from, chown: chown, chmod: chmod}.filter_map do |key, value|
        next if value.nil?
        @editor.validate_token(value)
        "--#{key}=#{value}"
      end
      (["COPY"] + options + paths).join(" ")
    end

    def require_member(node)
      @editor.require_current_node(node)
      raise ArgumentError, "node belongs to a different stage" unless instructions.any? { |item| item.equal?(node) }
    end

    # Reuse the stage vocabulary on an isolated temporary stage. Publish
    # only after the entire block and every insertion have succeeded.
    def insert_relative(node, direction, &block)
      require_member(node)
      raise ArgumentError, "insertion requires a block" unless block
      fragment = DAST.build { from("scratch", &block) }
      position = direction == :before ? node.byte_range.begin : node.byte_range.end
      transaction = Editor.new(@editor.document)
      fragment.stage(0).instructions.each do |instruction|
        source = instruction.to_source.sub(/\r?\n\z/n, "").gsub("\r\n", "\n")
        before = transaction.document.to_source.bytesize
        transaction.append_at(position, source)
        position += transaction.document.to_source.bytesize - before
      end
      @editor.update(transaction.document)
      self
    end
  end
end
