# frozen_string_literal: true

require "digest"

module PhComposer
  module NavigatorProject
    # A saved project of the web app, schema 11, read as a library envelope (docs/LIBRARY_FILE_FORMAT.md, "Other
    # file formats"). The download is either the version itself or a full result whose `body` is the version. Every
    # product row is written, used or not; Assemblies and Window Types name products by the project's own ids. Each
    # Layer, Layer-Segment and element id is worked out from the project's as the one-time handoff script did: the
    # local prefix and the first 12 hex digits of its SHA-256, so a record the script wrote compares as equal. A
    # row this cannot translate is left out with a `library.row_semantic_invalid` note, and the rest load. The values
    # a row gives are the ones the script wrote; what it cannot carry is listed in the user guide.
    module ProjectFile
      LABEL = "PH-Navigator project"
      SCHEMA_VERSION = 11
      LIBRARY_PREFIX = "ph-navigator."
      # The project's own default installation, which a perimeter edge with none of its own names.
      DEFAULT_INSTALL = "apit_default"
      SIDES = %w[top right bottom left].freeze
      # Each wire kind, by the project table its rows come from, in the order they are written.
      TABLES = {
        "materials" => "project_materials", "frames" => "project_frames", "glazings" => "project_glazings",
        "psi_install_types" => "aperture_install_types", "assemblies" => "assemblies", "window_types" => "apertures"
      }.freeze
      TYPES = { "wall" => "Wall", "floor" => "Floor", "roof" => "RoofCeiling" }.freeze
      EXTERIORS = {
        "outdoor_air" => "Outdoors", "ventilated" => "Outdoors", "ground" => "Ground",
        "unconditioned_space" => "AttachedZone"
      }.freeze
      MATERIAL_FIELDS = %w[category conductivity_w_mk density_kg_m3 specific_heat_j_kgk emissivity color].freeze
      # Fields left out when null, which their wire kind holds only as text.
      TEXT_ONLY = %w[category color].freeze
      FRAME_FIELDS = {
        "manufacturer" => "manufacturer", "brand" => "brand", "location" => "position", "operation" => "operation",
        "u_value_w_m2k" => "uf_w_m2k", "psi_g_w_mk" => "psi_g_w_mk", "color" => "color"
      }.freeze
      GLAZING_FIELDS = { "manufacturer" => "manufacturer", "u_value_w_m2k" => "ug_w_m2k", "g_value" => "g_value",
                         "color" => "color" }.freeze
      ELEMENT_KINDS = { "glazed" => "glazed", "void" => "empty" }.freeze
      # The local id prefix of each part a row holds.
      PART_PREFIXES = { "layer" => "lyr", "segment" => "seg", "element" => "wel" }.freeze

      # A row that cannot be translated; it is left out, and the rest load.
      class RowInvalid < StandardError; end

      module_function

      # A project download: a version, or a full result holding one, of any schema, so `read` can name why it
      # refuses a draft or an older schema. A library file has a `format`.
      def detect(document)
        document.is_a?(Hash) && !document.key?("format") &&
          (document["body"].is_a?(Hash) || document.key?("tables"))
      end

      # { "envelope", "notes" }: the library envelope, and a note for each row left out.
      def read(document, modified_at:)
        body = version(document)
        library = { "id" => library_id(body), "name" => project_name(body) }
        notes = []
        kinds = {}
        unusable = []
        TABLES.each do |kind, table|
          rows = table_rows(body.fetch("tables")[table], kind)
          unless rows
            notes << { "code" => "library.kind_malformed", "kind" => kind, "library_id" => library.fetch("id") }
            next
          end

          kinds[kind] = translate(rows, kind, library.fetch("id"), notes, unusable)
        end
        envelope = { "format" => Library::LibraryFile::FORMAT, "schema_version" => 1, "library" => library,
                     "exported_at" => modified_at, "kind_schema_versions" => kinds.keys.to_h { |kind| [kind, 1] },
                     "kinds" => kinds }
        { "envelope" => envelope, "notes" => notes }
      end

      def version(document)
        body = document
        if document.key?("body")
          unless document["source"] == "version"
            raise Library::Error.new("library.format_invalid", "Choose a saved #{LABEL} version, not a draft.")
          end

          body = document["body"]
        end
        unless body["schema_version"] == SCHEMA_VERSION
          raise Library::Error.new("library.schema_unsupported",
                                   "This #{LABEL} file is from a version PH-Composer does not read. Download it " \
                                   "again from the current web app.")
        end
        unless body["tables"].is_a?(Hash)
          raise Library::Error.new("library.format_invalid", "The #{LABEL} file has no tables.")
        end

        body
      end

      # The project number, hashed: the same in every version of the project, and not readable in a file the
      # user exports and shares (context/CONTRACTS.md, "Library providers and catalogs").
      def library_id(body)
        number = body.dig("project", "bt_number")
        number = number.to_s if number.is_a?(Integer)
        unless number.is_a?(String) && !number.strip.empty?
          raise Library::Error.new("library.format_invalid", "The #{LABEL} file has no project number.")
        end

        "#{LIBRARY_PREFIX}#{Digest::SHA256.hexdigest(number.strip)[0, 16]}"
      end

      def project_name(body)
        name = body.dig("project", "name")
        name.is_a?(String) && !name.strip.empty? ? name.strip : LABEL
      end

      # The rows of one table, an empty list when it is absent, or nil when it is not a list. Installation types
      # are a table of `rows` beside their field definitions.
      def table_rows(table, kind)
        return [] if table.nil?

        table = table["rows"] if kind == "psi_install_types" && table.is_a?(Hash)
        table.is_a?(Array) ? table : nil
      end

      # A part's local id, worked out from the project's own: the prefix and the first 12 hex digits of its SHA-256.
      def part_id(part, id)
        "#{PART_PREFIXES.fetch(part)}_#{Digest::SHA256.hexdigest(id)[0, 12]}"
      end

      # Wire rows of one kind. A row left out adds its note; an installation product left out is remembered, so a
      # Window Type using it is left out too. A row holding a number JSON cannot carry, such as one too large for a
      # float, is left out with the rest.
      def translate(rows, kind, library_id, notes, unusable)
        products = Products.new(unusable)
        rows.each_with_index.filter_map do |row, index|
          values = products.public_send(kind, row)
          raise RowInvalid unless Library::Provider.json_value?(values)

          values
        rescue RowInvalid, KeyError, TypeError, NoMethodError, ArgumentError, ZeroDivisionError
          note = { "code" => "library.row_semantic_invalid", "kind" => kind, "library_id" => library_id }
          id = row.is_a?(Hash) ? row["id"] : nil
          note.merge!(id.is_a?(String) && !id.strip.empty? ? { "record_id" => id } : { "index" => index })
          notes << note
          unusable << id if kind == "psi_install_types"
          nil
        end
      end

      # One row's translation per kind. Each raises RowInvalid, or a Ruby error on a value of the wrong shape, for
      # a row it cannot translate.
      class Products
        def initialize(unusable_installs)
          @unusable_installs = unusable_installs
        end

        def materials(row)
          values = common(row)
          values["datasheet_links"] = [row["url"]] if row["url"]
          fields = row.slice(*MATERIAL_FIELDS).reject { |key, value| TEXT_ONLY.include?(key) && value.nil? }
          values.merge(fields)
        end

        def frames(row)
          values = product(row, FRAME_FIELDS)
          values["width_m"] = row.fetch("width_mm") / 1000.0 if row["width_mm"]
          values
        end

        def glazings(row)
          product(row, GLAZING_FIELDS)
        end

        # An installation product needs its own psi-value.
        def psi_install_types(row)
          id = identity(row)
          values = row.fetch("custom_values")
          raise RowInvalid unless values.is_a?(Hash)

          psi = values["psi_w_mk"]
          raise RowInvalid unless psi.is_a?(Numeric) && psi.finite?

          result = { "id" => id, "name" => name(values), "psi_w_mk" => psi, "is_default" => id == DEFAULT_INSTALL }
          result["notes"] = row["notes"] if row["notes"]
          result
        end

        def assemblies(row)
          values = { "id" => identity(row), "name" => name(row), "orientation" => row.fetch("orientation"),
                     "exterior_condition" => EXTERIORS.fetch(row.fetch("exterior_condition", "outdoor_air")),
                     "ventilated_cladding" => row["exterior_condition"] == "ventilated",
                     "air_barrier" => air_barrier(row["air_barrier"]),
                     "layers" => ordered(row.fetch("layers")).map { |layer| layer(layer) } }
          type = TYPES[row["type"]]
          values["type"] = type if type
          values
        end

        # Elements take the project's default installation on each perimeter edge with none of their own, and none
        # on an edge they share with another element. A partly shared edge has no installation mapping, so its
        # Window Type is left out.
        def window_types(row)
          rows_m = bands(row.fetch("row_heights_mm"))
          columns_m = bands(row.fetch("column_widths_mm"))
          sources = row.fetch("elements")
          raise RowInvalid unless sources.is_a?(Array) && !sources.empty?

          elements = sources.map { |source| element(source, rows_m.length, columns_m.length) }
          raise RowInvalid unless elements.map { |element| element.fetch("id") }.uniq.length == elements.length

          Edges.new(elements).each do |element, side, edge|
            raise RowInvalid if edge == :partial

            source = sources.fetch(elements.index(element))
            own = source.fetch("installs", {}).fetch(side, nil)
            install = edge == :perimeter ? own || DEFAULT_INSTALL : nil
            raise RowInvalid if install && @unusable_installs.include?(install)

            element.fetch("installs")[side] = install
          end
          { "id" => identity(row), "name" => name(row), "rows_m" => rows_m, "columns_m" => columns_m,
            "elements" => elements }
        end

        private

        def identity(row)
          id = row.fetch("id")
          raise RowInvalid unless id.is_a?(String) && !id.strip.empty?

          id
        end

        def name(row)
          value = row["name"]
          raise RowInvalid unless value.is_a?(String) && !value.strip.empty?

          value.strip
        end

        def common(row)
          values = { "id" => identity(row), "name" => name(row) }
          values["notes"] = row["comments"] if row["comments"]
          values
        end

        def product(row, fields)
          values = common(row)
          fields.each { |origin, target| values[target] = row[origin] unless row[origin].nil? }
          values
        end

        def air_barrier(row)
          row && { "layer_id" => ProjectFile.part_id("layer", identity({ "id" => row.fetch("layer_id") })),
                   "face" => row.fetch("face") }
        end

        def layer(row)
          { "id" => ProjectFile.part_id("layer", identity(row)), "thickness_mm" => positive(row.fetch("thickness_mm")),
            "segments" => ordered(row.fetch("segments")).map { |segment| segment(segment) } }
        end

        def segment(row)
          spacing = row["steel_stud_spacing_mm"]
          { "id" => ProjectFile.part_id("segment", identity(row)), "width_mm" => positive(row.fetch("width_mm")),
            "material_id" => row["project_material_id"],
            "is_continuous_insulation" => row.fetch("is_continuous_insulation", false),
            "steel_stud_spacing_mm" => spacing && positive(spacing) }
        end

        # The rows of a list in their `order`, which runs 0, 1, 2 and so on.
        def ordered(rows)
          raise RowInvalid unless rows.is_a?(Array) && !rows.empty?

          orders = rows.map { |row| row.fetch("order") }
          raise RowInvalid unless orders.all?(Integer) && orders.sort == (0...rows.length).to_a

          rows.sort_by { |row| row.fetch("order") }
        end

        def bands(values)
          raise RowInvalid unless values.is_a?(Array) && (1..40).cover?(values.length)

          values.map { |value| positive(value) / 1000.0 }
        end

        def positive(value)
          raise RowInvalid unless value.is_a?(Numeric) && value.finite? && value.positive?

          value
        end

        def element(row, row_count, column_count)
          kind = ELEMENT_KINDS.fetch(row.fetch("kind", "glazed"))
          frames = row.fetch("frames", {})
          raise RowInvalid unless frames.is_a?(Hash)

          operation = kind == "glazed" ? row["operation"] || { "type" => "fixed", "directions" => [] } : nil
          { "id" => ProjectFile.part_id("element", identity(row)), "name" => name(row), "kind" => kind,
            "row_span" => span(row.fetch("row_span"), row_count),
            "column_span" => span(row.fetch("column_span"), column_count),
            "frames" => SIDES.to_h { |side| [side, frames[side]] }, "installs" => SIDES.to_h { |side| [side, nil] },
            "operation" => operation, "glazing_id" => row["glazing_id"] }
        end

        # A span of band indices within the grid.
        def span(value, count)
          valid = value.is_a?(Array) && value.length == 2 && value.all?(Integer) && value.first >= 0 &&
                  value.first <= value.last && value.last < count
          raise RowInvalid unless valid

          value
        end
      end

      # Each edge of each element that is not empty, classed as the Window Type kind classes it: `:perimeter`
      # when nothing lies beyond it, `:shared` when other elements cover all of it, `:partial` otherwise.
      class Edges
        def initialize(elements)
          @elements = elements.reject { |element| element.fetch("kind") == "empty" }
          @occupied = @elements.each_with_object({}) do |element, cells|
            Range.new(*element.fetch("row_span")).each do |row|
              Range.new(*element.fetch("column_span")).each { |column| cells[[row, column]] = true }
            end
          end
        end

        def each
          @elements.each do |element|
            beyond(element).each_with_index do |cells, index|
              count = cells.count { |cell| @occupied[cell] }
              edge = if count.zero?
                       :perimeter
                     else
                       count == cells.length ? :shared : :partial
                     end
              yield element, SIDES.fetch(index), edge
            end
          end
        end

        private

        # The cells just outside each side, top, right, bottom and left.
        def beyond(element)
          r0, r1 = element.fetch("row_span")
          c0, c1 = element.fetch("column_span")
          [(c0..c1).map { |c| [r0 - 1, c] }, (r0..r1).map { |r| [r, c1 + 1] },
           (c0..c1).map { |c| [r1 + 1, c] }, (r0..r1).map { |r| [r, c0 - 1] }]
        end
      end
      private_constant :Products, :Edges, :RowInvalid
      private_class_method :version, :library_id, :project_name, :table_rows, :translate
    end
  end
end
