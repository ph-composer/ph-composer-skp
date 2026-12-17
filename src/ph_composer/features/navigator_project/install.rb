# frozen_string_literal: true

# The PH-Navigator reader. A saved project download from that web app becomes an ordinary library file in memory,
# so the Library reads, compares and copies its Assemblies, Window Types and products as it does any other file. It
# requires only the Library, and names the wire kinds it writes, never the features behind them. If the web app one
# day writes the library format itself, this feature is deleted.
#
#   project_file.rb  pure: detect a project download and translate its tables into a library envelope

module PhComposer
  module NavigatorProject
    FEATURE_ID = "ph_composer.navigator_project"
  end
end

require_relative "project_file"

module PhComposer
  module NavigatorProject
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.library"])
      feature.library_file_format("#{FEATURE_ID}.project_file", :contract_version => 1, :label => ProjectFile::LABEL,
                                                                :detect => ProjectFile.method(:detect),
                                                                :read => ProjectFile.method(:read))
    end
  end
end
