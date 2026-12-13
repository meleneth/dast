require_relative "dast/version"
require_relative "dast/document"

module DAST
  def self.parse(source)
    Document.new(source)
  end

  def self.parse_file(path)
    parse(File.binread(path))
  end
end

require_relative "dast/editor"

require_relative "dast/stage_graph"

require_relative "dast/structural"

require_relative "dast/declarations"

require_relative "dast/run_builder"

require_relative "dast/package_install"
