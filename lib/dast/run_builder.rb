module DAST
  # Ordered, explicitly authored shell fragments; never executed by DAST.
  class RunBuilder
    def initialize
      @commands = []
    end

    def command(source)
      unless source.is_a?(String) && !source.strip.empty? &&
             !source.match?(/[\r\n\x00]/) && !source.rstrip.end_with?("\\")
        raise ArgumentError, "expected one shell command fragment"
      end
      @commands << source.dup.freeze
      self
    end

    def to_source(multiline: true)
      raise ArgumentError, "RUN requires at least one command" if @commands.empty?
      @commands.join(multiline ? " \\\n    && " : " && ")
    end
  end
end
