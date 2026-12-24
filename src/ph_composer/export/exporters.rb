# frozen_string_literal: true

module PhComposer
  module Export
    # The exporters the export task can run, as the host names their files. The runtime registers each one
    # (python/ph_composer_translation/composition.py, EXPORTERS) and runs it inside Pyodide; the host needs
    # its name, file suffix and title before any runtime starts, for the Save dialog and the replace question,
    # so each is declared here too, and tests/python/test_exporter_declarations.py keeps the two lists equal.
    # A run with an exporter writes three files with one stem: the HBJSON, its Export report and the
    # exporter's file (context/CONTRACTS.md, "Exporter files").
    module Exporters
      # One rule for an exporter's name, here, in the Python registry and in a preflight finding's `blocks` and
      # `exporters` (context/CONTRACTS.md, "Exporter names").
      NAME_PATTERN = "^[a-z][a-z0-9_]*$"
      METR = "metr"
      WUFI = "wufi"
      # The exporters that convert through PHX. A preflight finding about what PHX refuses, or leaves out of every
      # file it writes, names these in `blocks` or `exporters`; one about a single file names that exporter.
      THROUGH_PHX = [METR, WUFI].freeze
      # `label` is how the panel, the report and messages name its file ("METr file"), and `note`, when there is
      # one, the sentence the Export tab adds on when to use it.
      Declared = Struct.new(:name, :format, :suffix, :label, :title, :note, keyword_init: true)
      # In the order the Export tab offers them.
      ALL = {
        METR => Declared.new(:name => METR, :format => "METr JSON", :suffix => ".metr.json", :label => "METr",
                             :title => "Export METr"),
        WUFI => Declared.new(:name => WUFI, :format => "WUFI-Passive XML", :suffix => ".wufi.xml",
                             :label => "WUFI-Passive", :title => "Export WUFI-Passive",
                             :note => "Use it for projects already in certification with WUFI-Passive.")
      }.freeze

      module_function

      # The declared exporter `name`, nil for nil, or a params.invalid refusal for a name nothing declares.
      def fetch(name)
        return nil if name.nil?

        ALL.fetch(name) do
          raise CodedError.new("params.invalid", "No exporter is named #{name}. Use one of: #{ALL.keys.join(', ')}.")
        end
      end

      # Each declared exporter as the panel's Export tab offers it: its name, label and format, and its note when it
      # has one.
      def offered
        ALL.values.map { |exporter| exporter.to_h.slice(:name, :label, :format, :note).compact.transform_keys(&:to_s) }
      end

      # The exporter's file beside the HBJSON at `hbjson_path`: the same stem with its suffix.
      def path(hbjson_path, exporter)
        hbjson_path.to_s.sub(/\.hbjson\z/i, "") + exporter.suffix
      end

      # The exporter's file beside the HBJSON at `hbjson_path` as a list, empty without an exporter.
      def files(hbjson_path, exporter)
        exporter ? [path(hbjson_path, exporter)] : []
      end

      # The HBJSON a Save dialog's `chosen` name stands for: the stem before the exporter's suffix, which is
      # added when the name does not already end in it (any case).
      def hbjson_path(chosen, exporter)
        "#{stem(chosen, exporter)}.hbjson"
      end

      def stem(chosen, exporter)
        chosen = chosen.to_s
        chosen.downcase.end_with?(exporter.suffix) ? chosen[0, chosen.length - exporter.suffix.length] : chosen
      end
      private_class_method :stem
    end
  end
end
