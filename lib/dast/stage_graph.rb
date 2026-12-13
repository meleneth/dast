module DAST
  class ReferenceError < ArgumentError; end

  class StageReference
    attr_reader :stage_index, :kind, :token, :target_index

    def initialize(stage_index, kind, token, target_index)
      @stage_index, @kind, @token, @target_index = stage_index, kind, token, target_index
      freeze
    end

    def external?
      target_index.nil?
    end
  end

  # Deliberately strict static subset. External images and named contexts
  # cannot be distinguished without the build invocation.
  class StageGraph
    attr_reader :stages, :references

    def initialize(document)
      @stages = document.stages
      @names = {}
      stages.each do |stage|
        raise ReferenceError, "unsupported FROM syntax in stage #{stage.index}" unless stage.from.components
        next unless stage.name
        key = stage.name.downcase
        raise CardinalityError, "duplicate stage name #{stage.name}" if @names.key?(key)
        @names[key] = stage.index
      end
      @references = stages.flat_map do |stage|
        result = [reference(stage, :from, stage.from.image)]
        stage.instructions.each do |node|
          case node.keyword
          when "COPY", "ADD"
            token = copy_reference(node)
            result << reference(stage, :copy, token) if token
          when "RUN"
            # Until mount flag parsing exists, refuse potentially relevant
            # syntax rather than silently miss a stage reference.
            if node.to_source.match?(/--mount|--from/i)
              raise ReferenceError, "unsupported RUN reference syntax"
            end
          when "ONBUILD"
            raise ReferenceError, "ONBUILD reference semantics are unsupported"
          else
            unless %w[ARG ENV LABEL MAINTAINER EXPOSE USER WORKDIR VOLUME STOPSIGNAL HEALTHCHECK SHELL CMD ENTRYPOINT].include?(node.keyword)
              raise ReferenceError, "unsupported instruction #{node.keyword}"
            end
          end
        end
        result
      end.freeze
      validate_cycles!
      @names.freeze
      freeze
    end

    def dependencies(index)
      references.select { |ref| ref.stage_index == index && !ref.external? }.map(&:target_index).uniq.freeze
    end

    def dependents(index)
      references.select { |ref| ref.target_index == index }.map(&:stage_index).uniq.freeze
    end

    private

    def copy_reference(node)
      # Only simple single-line flags and arguments are supported. Reject
      # other COPY forms rather than guess whether they contain references.
      tokens = node.simple_tokens
      raise ReferenceError, "unsupported #{node.keyword} syntax" unless tokens
      flags = tokens.take_while { |token| token.source.start_with?("--") }
      if flags.any? { |token| !token.source.include?("=") || token.source.match?(/\$/) }
        raise ReferenceError, "unsupported #{node.keyword} flag"
      end
      matches = flags.select { |token| token.source.start_with?("--from=") }
      return nil if matches.empty?
      flag = DAST.exactly_one(matches, "#{node.keyword} --from")
      value = flag.source.delete_prefix("--from=")
      raise ReferenceError, "unsupported empty --from" if value.empty?
      Token.new(value, flag.byte_range.begin + 7)
    end

    def reference(stage, kind, token)
      value = token.source
      if value.match?(/[$]/) || !value.match?(/\A[a-zA-Z0-9_.:\/@+-]+\z/n)
        raise ReferenceError, "unsupported dynamic reference #{value.inspect}"
      end
      target = if kind == :copy && value.match?(/\A[0-9]+\z/)
        index = Integer(value, 10)
        raise ReferenceError, "stage index out of range: #{value}" unless index < stages.size
        index
      else
        @names[value.downcase]
      end
      if kind == :from && target && target >= stage.index
        raise ReferenceError, "FROM must reference an earlier stage"
      end
      StageReference.new(stage.index, kind, token, target)
    end

    def validate_cycles!
      visiting = {}
      visited = {}
      visit = lambda do |index|
        raise ReferenceError, "cyclic stage dependency at #{index}" if visiting[index]
        return if visited[index]
        visiting[index] = true
        dependencies(index).each { |target| visit.call(target) }
        visiting.delete(index)
        visited[index] = true
      end
      stages.each { |stage| visit.call(stage.index) }
    end
  end

  class Document
    def stage_graph
      raise ReferenceError, "unclassified source node" if nodes.any? { |node| node.kind == :unknown }
      StageGraph.new(self)
    end

    def rename_stage(selector, name)
      unless name.is_a?(String) && name.match?(/\A[a-z][a-z0-9_.-]*\z/)
        raise ArgumentError, "expected lowercase stage alias"
      end
      graph = stage_graph
      selected = stage(selector)
      alias_token = selected.from.components.fetch(2)
      raise ReferenceError, "cannot rename an unnamed stage" unless alias_token
      return self if alias_token.source == name
      if graph.stages.any? { |item| item.index != selected.index && item.name&.casecmp?(name) }
        raise CardinalityError, "stage name already exists: #{name}"
      end
      if graph.references.any? { |ref| ref.external? && ref.token.source.casecmp?(name) }
        raise ReferenceError, "new alias would capture an external reference"
      end
      tokens = [alias_token]
      graph.references.each do |ref|
        next unless ref.target_index == selected.index
        next if ref.kind == :copy && ref.token.source.match?(/\A[0-9]+\z/)
        tokens << ref.token
      end
      updated = tokens.sort_by { |token| -token.byte_range.begin }.reduce(self) do |doc, token|
        doc.replace(token.byte_range, name)
      end
      before = graph.references.map { |ref| [ref.stage_index, ref.kind, ref.target_index] }
      after = updated.stage_graph.references.map { |ref| [ref.stage_index, ref.kind, ref.target_index] }
      raise ReferenceError, "rename changed dependency resolution" unless before == after
      updated
    end
  end
end
