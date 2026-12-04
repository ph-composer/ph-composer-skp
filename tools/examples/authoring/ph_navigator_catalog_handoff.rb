# frozen_string_literal: true

require "json"
require "digest"
require_relative "client"

# Development-only transfer of a saved PH-Navigator envelope catalog. Product normalization
# goes through the ordinary library adapters, and every write goes through public authoring.
module PhComposerPhNavigatorCatalogHandoff
  MATERIALS = "materials"
  FRAMES = "frames"
  GLAZINGS = "glazings"
  INSTALLS = "psi_install_types"
  ASSEMBLIES = "assemblies"
  WINDOWS = "window_types"
  DEFAULT_INSTALL = "apit_default"
  SIDES = PhComposer::Windows::Types::SIDES
  CATALOGS = {
    MATERIALS => ["ph_composer.assemblies.materials", PhComposer::Assemblies::Materials::Schema::KIND],
    FRAMES => ["ph_composer.windows.frames", PhComposer::Windows::Products::KINDS.fetch(FRAMES)],
    GLAZINGS => ["ph_composer.windows.glazings", PhComposer::Windows::Products::KINDS.fetch(GLAZINGS)],
    INSTALLS => ["ph_composer.windows.psi_install_types", PhComposer::Windows::Products::KINDS.fetch(INSTALLS)],
    ASSEMBLIES => ["ph_composer.assemblies.assemblies", PhComposer::Assemblies::Assembly::Schema::KIND],
    WINDOWS => ["ph_composer.windows.types", PhComposer::Windows::Types::KIND]
  }.freeze
  SOURCE_TABLES = {
    MATERIALS => "project_materials", FRAMES => "project_frames", GLAZINGS => "project_glazings",
    INSTALLS => "aperture_install_types", ASSEMBLIES => "assemblies", WINDOWS => "apertures"
  }.freeze
  TYPES = { "wall" => "Wall", "floor" => "Floor", "roof" => "RoofCeiling" }.freeze
  EXTERIORS = {
    "outdoor_air" => "Outdoors", "ventilated" => "Outdoors", "ground" => "Ground",
    "unconditioned_space" => "AttachedZone"
  }.freeze
  # Map identity, dimensions, and comparable quantities only. The report lists other fields.
  MATERIAL_FIELDS = %w[category conductivity_w_mk density_kg_m3 specific_heat_j_kgk emissivity color].freeze
  FRAME_FIELDS = {
    "manufacturer" => "manufacturer", "brand" => "brand", "location" => "position", "operation" => "operation",
    "u_value_w_m2k" => "uf_w_m2k", "psi_g_w_mk" => "psi_g_w_mk", "color" => "color"
  }.freeze
  GLAZING_FIELDS = {
    "manufacturer" => "manufacturer", "u_value_w_m2k" => "ug_w_m2k", "g_value" => "g_value", "color" => "color"
  }.freeze

  module_function

  def plan(path)
    Plan.new(JSON.parse(File.read(path)), File.basename(path)).report
  end

  def import(path, expected_digest:, client: nil)
    draft = Plan.new(JSON.parse(File.read(path)), File.basename(path))
    raise ArgumentError, "The saved document differs from the reviewed plan." unless draft.digest == expected_digest

    author(draft, client || AuthoringExample::Client.new)
  end

  def author(draft, client)
    revision = blank_catalog_revision(client)
    created = CATALOGS.keys.to_h { |collection| [collection, {}] }
    draft.records.each do |collection, rows|
      prefix = CATALOGS.fetch(collection).first
      rows.each do |id, values|
        params = { "values" => resolve(collection, values, created), "user_data" => provenance(draft.source, id) }
        outcome = client.send_invoke("#{prefix}.create", params,
                                     "sequence" => client.next_sequence, "expected_revision" => revision)
        unless outcome["status"] == "completed" && outcome["effect"] == "committed"
          return draft.report.merge("status" => created.values.all?(&:empty?) ? "refused" : "partial",
                                    "created" => created, "problem" => outcome.slice("code", "message", "effect"),
                                    "source_id" => id, "collection" => collection)
        end

        created.fetch(collection)[id] = outcome.fetch("value").fetch("id")
        revision = outcome.fetch("revision")
      end
    end
    draft.report.merge("status" => "completed", "created" => created)
  end

  def blank_catalog_revision(client)
    revisions = CATALOGS.values.map do |prefix, _kind|
      reply = client.query("#{prefix}.all")
      result = reply["value"]
      unless reply["status"] == "completed" && result.fetch("records").empty? && result.fetch("unreadable", []).empty?
        raise ArgumentError, "Start with a blank catalog. #{prefix} already has records or could not be read."
      end

      reply.fetch("revision")
    end
    raise ArgumentError, "The Model changed while its catalog was checked." unless revisions.uniq.size == 1

    revisions.first
  end

  def provenance(source, id)
    { "ph_navigator" => source.merge("source_id" => id) }
  end

  def part_id(prefix, id)
    "#{prefix}_#{Digest::SHA256.hexdigest(id)[0, 12]}"
  end

  def local_id(created, collection, value)
    value && created.fetch(collection).fetch(value)
  end

  def resolve(collection, values, created)
    case collection
    when ASSEMBLIES
      layers = values.fetch("layers").map do |layer|
        segments = layer.fetch("segments").map do |segment|
          segment.merge("material_id" => local_id(created, MATERIALS, segment.fetch("material_id")))
        end
        layer.merge("segments" => segments)
      end
      values.merge("layers" => layers)
    when WINDOWS
      elements = values.fetch("elements").map do |element|
        frames = element.fetch("frames").transform_values { |id| local_id(created, FRAMES, id) }
        installs = element.fetch("installs").transform_values { |id| local_id(created, INSTALLS, id) }
        element.merge("glazing_id" => local_id(created, GLAZINGS, element.fetch("glazing_id")), "frames" => frames,
                      "installs" => installs)
      end
      values.merge("elements" => elements)
    else
      values
    end
  end

  # Build and validate a detached catalog before opening a Model write request. Source product
  # ids stay in the plan until authoring supplies the owned local ids.
  class Plan
    attr_reader :records, :source, :digest

    def initialize(document, filename)
      body, identity = document_parts(document, filename)
      @source = identity.merge("schema_version" => body.fetch("schema_version"),
                               "document_sha256" => PhComposer::CanonicalJson.digest(document))
      @digest = PhComposer::CanonicalJson.digest(source)
      @omissions = []
      @records = CATALOGS.keys.to_h { |collection| [collection, {}] }
      tables = body.fetch("tables")
      omit("tables", tables, SOURCE_TABLES.values)
      @catalogs = SOURCE_TABLES.to_h do |collection, table|
        rows = tables.fetch(table, collection == INSTALLS ? {} : [])
        rows = rows.fetch("rows", []) if collection == INSTALLS
        [collection, index(rows, table)]
      end

      @catalogs.fetch(ASSEMBLIES).each { |id, row| records.fetch(ASSEMBLIES)[id] = assembly(row) }
      @catalogs.fetch(WINDOWS).each { |id, row| records.fetch(WINDOWS)[id] = window(row) }
      raise ArgumentError, "The saved document has no Assemblies or Aperture Types." if
        records.fetch(ASSEMBLIES).empty? && records.fetch(WINDOWS).empty?

      @catalogs.slice(MATERIALS, FRAMES, GLAZINGS, INSTALLS).each do |collection, rows|
        unused = rows.keys - records.fetch(collection).keys
        @omissions << { "at" => SOURCE_TABLES.fetch(collection), "unused_ids" => unused } unless unused.empty?
      end
      validate_catalog
    end

    def report
      { "source" => source, "digest" => digest, "counts" => records.transform_values(&:size),
        "omissions" => @omissions }
    end

    private

    def document_parts(document, filename)
      raise ArgumentError, "Expected a PH-Navigator Project Document JSON object." unless document.is_a?(Hash)

      if document.key?("body")
        raise ArgumentError, "Choose a saved PH-Navigator version." unless document["source"] == "version"

        body = document.fetch("body")
        identity = document.slice("project_id", "version_id")
      else
        body = document
        version = /\Aproject-([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\.json\z/i.match(filename)
        identity = version ? { "version_id" => version[1] } : {}
      end
      unless body.is_a?(Hash) && body["schema_version"] == 11 && body["tables"].is_a?(Hash)
        raise ArgumentError, "Expected a saved PH-Navigator schema 11 document with a tables object."
      end

      bt_number = body.dig("project", "bt_number")
      identity["project_bt_number"] = bt_number if bt_number.is_a?(String) && !bt_number.empty?
      [body, identity]
    end

    def index(rows, label)
      raise ArgumentError, "#{label} must be a JSON array." unless rows.is_a?(Array)

      rows.each_with_object({}) do |row, indexed|
        id = row.is_a?(Hash) ? row["id"] : nil
        raise ArgumentError, "#{label} has a row without an id." unless id.is_a?(String) && !id.strip.empty?
        raise ArgumentError, "#{label} repeats id #{id}." if indexed.key?(id)

        indexed[id] = row
      end
    end

    def ordered(rows, label)
      entries = index(rows, label).values
      orders = entries.map { |row| row["order"] }
      unless entries.any? && orders.all? { |order| order.is_a?(Integer) } &&
             orders.sort == (0...entries.size).to_a
        raise ArgumentError, "#{label} needs one row per contiguous order starting at zero."
      end

      entries.sort_by { |row| row.fetch("order") }
    end

    def name(row, id)
      result = row["name"]
      raise ArgumentError, "#{id} needs a name." unless result.is_a?(String) && !result.strip.empty?

      result.strip
    end

    def omit(at, row, used)
      fields = (row.keys - used).select { |key| !row[key].nil? && row[key] != [] && row[key] != {} && row[key] != "" }
      @omissions << { "at" => at, "fields" => fields.sort } unless fields.empty?
    end

    def omitted(at, field, reason)
      @omissions << { "at" => at, "fields" => [field], "reason" => reason }
    end

    def assembly(row)
      id = row.fetch("id")
      omit(id, row, %w[id name type orientation exterior_condition layers air_barrier])
      values = {
        "name" => name(row, id), "orientation" => row.fetch("orientation"),
        "exterior_condition" => EXTERIORS.fetch(row.fetch("exterior_condition", "outdoor_air")),
        "ventilated_cladding" => row["exterior_condition"] == "ventilated",
        "air_barrier" => air_barrier(row["air_barrier"]),
        "layers" => ordered(row.fetch("layers"), "#{id} layers").map { |entry| layer(entry) }
      }
      type = row.fetch("type")
      if TYPES.key?(type)
        values["type"] = TYPES.fetch(type)
      else
        omitted(id, "type", "Composer has no matching Assembly Type.")
      end
      values
    end

    def air_barrier(row)
      row && row.merge("layer_id" => PhComposerPhNavigatorCatalogHandoff.part_id("lyr", row.fetch("layer_id")))
    end

    def layer(row)
      id = row.fetch("id")
      omit(id, row, %w[id order thickness_mm segments])
      { "id" => PhComposerPhNavigatorCatalogHandoff.part_id("lyr", id),
        "thickness_mm" => positive(row.fetch("thickness_mm"), "#{id} thickness"),
        "user_data" => PhComposerPhNavigatorCatalogHandoff.provenance({}, id),
        "segments" => ordered(row.fetch("segments"), "#{id} segments").map { |entry| segment(entry) } }
    end

    def segment(row)
      id = row.fetch("id")
      omit(id, row, %w[id order width_mm project_material_id is_continuous_insulation steel_stud_spacing_mm])
      spacing = row["steel_stud_spacing_mm"]
      { "id" => PhComposerPhNavigatorCatalogHandoff.part_id("seg", id),
        "width_mm" => positive(row.fetch("width_mm"), "#{id} width"),
        "material_id" => product(MATERIALS, row["project_material_id"], id),
        "is_continuous_insulation" => row.fetch("is_continuous_insulation", false),
        "steel_stud_spacing_mm" => spacing && positive(spacing, "#{id} steel stud spacing"),
        "user_data" => PhComposerPhNavigatorCatalogHandoff.provenance({}, id) }
    end

    def window(row)
      id = row.fetch("id")
      omit(id, row, %w[id name row_heights_mm column_widths_mm elements])
      entries = index(row.fetch("elements"), "#{id} elements")
      values = { "name" => name(row, id), "rows_m" => bands(row.fetch("row_heights_mm"), "#{id} rows"),
                 "columns_m" => bands(row.fetch("column_widths_mm"), "#{id} columns"),
                 "elements" => entries.values.map { |entry| element(entry) } }
      require_valid_layout(values, id)

      # PH-Navigator and Composer use nil for different things on a perimeter side.
      # Resolve the saved PH-Navigator Default before adding the Composer references.
      PhComposer::Windows::Installs.each_edge(values) do |entry, side, classification|
        source_id = entry.dig("user_data", "ph_navigator", "source_id")
        input = entries.fetch(source_id).fetch("installs", {}).fetch(side, nil)
        entry.fetch("installs")[side] = install_id(input, classification, source_id, side)
      end
      values
    end

    def bands(values, at)
      unless values.is_a?(Array) && (1..40).cover?(values.size)
        raise ArgumentError, "#{at} must contain 1 to 40 positive dimensions."
      end

      values.map { |value| positive(value, at) / 1000.0 }
    end

    def positive(value, at)
      raise ArgumentError, "#{at} must be a positive finite number." unless
        value.is_a?(Numeric) && value.finite? && value.positive?

      value
    end

    def span(row, key, id)
      value = row.fetch(key)
      return value if value.is_a?(Array) && value.size == 2 &&
                      value.all? { |n| n.is_a?(Integer) && n >= 0 }

      raise ArgumentError, "#{id} #{key} must contain two nonnegative indices."
    end

    def element(row)
      id = row.fetch("id")
      omit(id, row, %w[id name kind row_span column_span glazing_id frames installs operation])
      kind = { "glazed" => "glazed", "void" => "empty" }.fetch(row.fetch("kind", "glazed"))
      frames = SIDES.to_h { |side| [side, product(FRAMES, row.fetch("frames", {})[side], "#{id}.frames.#{side}")] }
      operation = row["operation"] || { "type" => "fixed", "directions" => [] } if kind == "glazed"
      { "id" => PhComposerPhNavigatorCatalogHandoff.part_id("wel", id), "name" => name(row, id),
        "kind" => kind, "row_span" => span(row, "row_span", id), "column_span" => span(row, "column_span", id),
        "frames" => frames, "installs" => SIDES.to_h { |side| [side, nil] },
        "operation" => operation, "glazing_id" => product(GLAZINGS, row["glazing_id"], id),
        "user_data" => PhComposerPhNavigatorCatalogHandoff.provenance({}, id) }
    end

    def require_valid_layout(values, id)
      unless values.fetch("elements").any?
        raise ArgumentError, "#{id} must contain at least one Aperture Element."
      end

      errors = PhComposer::Windows::Types.layout_problems(values)
      raise ArgumentError, "#{id}: #{errors.join(' ')}" unless errors.empty?
    end

    def install_id(id, edge, source_id, side)
      at = "#{source_id}.installs.#{side}"
      case edge
      when :shared
        omitted(source_id, "installs.#{side}", "PH-Navigator ignores stored installation on a mull edge.") if id
        nil
      when :partial
        raise ArgumentError, "#{at} is partly shared. Composer needs an explicit installation mapping."
      else
        product(INSTALLS, id || DEFAULT_INSTALL, at)
      end
    end

    def product(collection, id, at)
      return nil if id.nil?

      source = @catalogs.fetch(collection)[id]
      raise ArgumentError, "#{at} references missing #{collection} record #{id}." unless source

      records.fetch(collection)[id] ||= product_values(collection, source)
      id
    end

    def product_values(collection, row)
      id = row.fetch("id")
      return psi_product(row, id) if collection == INSTALLS

      common = { "name" => name(row, id) }
      common["notes"] = row["comments"] if row["comments"]
      case collection
      when MATERIALS then material_product(row, id, common)
      when FRAMES then window_product(FRAMES, row, id, common, FRAME_FIELDS)
      when GLAZINGS then window_product(GLAZINGS, row, id, common, GLAZING_FIELDS)
      end
    end

    def material_product(row, id, common)
      omit(id, row, %w[id name comments url] + MATERIAL_FIELDS)
      fields = row.slice(*MATERIAL_FIELDS).reject { |key, value| key == "color" && value.nil? }
      common["datasheet_links"] = [row["url"]] if row["url"]
      mapped = PhComposer::Assemblies::MaterialsLibrary.map(common.merge(fields))
      if fields["category"] && mapped.fetch("category").empty?
        omitted(id, "category", "Composer has no matching Material Category.")
      end
      mapped
    end

    def window_product(collection, row, id, common, fields)
      extra = collection == FRAMES ? %w[width_mm] : []
      omit(id, row, %w[id name comments] + fields.keys + extra)
      fields.each { |origin, target| common[target] = row[origin] unless row[origin].nil? }
      common["width_m"] = row.fetch("width_mm") / 1000.0 if collection == FRAMES && row["width_mm"]
      PhComposer::Windows::LibraryKinds::ProductAdapter.new(collection).map(common)
    end

    def psi_product(row, id)
      omit(id, row, %w[id custom_values notes])
      values = row.fetch("custom_values")
      omit("#{id}.custom_values", values, %w[name psi_w_mk])
      psi = values["psi_w_mk"]
      unless psi.is_a?(Numeric) && psi.finite?
        raise ArgumentError, "#{id} needs an explicit Ψ-install value before transfer."
      end

      common = { "name" => name(values, id), "psi_w_mk" => psi }
      common["notes"] = row["notes"] if row["notes"]
      PhComposer::Windows::LibraryKinds::ProductAdapter.new(INSTALLS).map(common)
    end

    def validate_catalog
      ids = records.to_h do |collection, rows|
        kind = CATALOGS.fetch(collection).last
        [collection, rows.keys.to_h { |id| [id, PhComposerPhNavigatorCatalogHandoff.part_id(kind.id_prefix, id)] }]
      end
      records.each do |collection, rows|
        kind = CATALOGS.fetch(collection).last
        names = []
        rows.each do |id, values|
          target = validation_values(collection, PhComposerPhNavigatorCatalogHandoff.resolve(collection, values, ids))
          PhComposer::Records::Names.unique!(target.fetch("name"), names)
          names << { "id" => ids.fetch(collection).fetch(id), "name" => target.fetch("name") }
          errors = kind.problems(target.merge("id" => names.last.fetch("id"), "schema_version" => kind.schema_version))
          raise ArgumentError, "#{id}: #{errors.join(' ')}" unless errors.empty?
        end
      end
    end

    def validation_values(collection, values)
      case collection
      when ASSEMBLIES then PhComposer::Assemblies::Assembly::Schema.defaults(values)
      when WINDOWS then PhComposer::Windows::Types.defaults(values)
      else
        values
      end
    end
  end
end
