# frozen_string_literal: true

require "set"

module PhComposer
  module Programs
    # `programs.export_preflight`: the Program export's findings read live, as ExportPlan finds them over the
    # snapshot (the multifamily loads' among them), and the occupancy reads' findings on the exported Zones and
    # Segments (OccupancyReads), each a warning. Each row's `locate` opens the Zones / Programs view with its Zones
    # checked, or a single dwelling's Building Segment settings, through `programs.locate`. Reads only.
    module ProgramPreflight
      NAME = "#{FEATURE_ID}.export_preflight"
      LOCATE = "#{FEATURE_ID}.locate"
      VIEW = "#{FEATURE_ID}.zones"
      SECTION = "#{FEATURE_ID}.export.rooms"
      SPACES = "ph_composer.spaces.all"
      # A Locate checks at most this many Zones, the view command's limit.
      LOCATE_LIMIT = 500
      # A finding's words in place of a message that would carry a local file path into the export's report.
      PATH_LEFT_OUT = "A name in this finding reads as a local file path, so it is left out here."
      # The occupancy reads' Segment findings; a Segment row also repeats its Zones' findings, read from the Zones.
      SEGMENT_CODES = %w[programs.single_dwelling_no_effect programs.residential_without_dwelling
                         programs.non_residential_dwellings programs.average_occupants_missing].freeze
      LOCATE_PARAMS = SchemaShapes.object({
        "zones" => { "type" => "array", "items" => Zones::ZONE_REFERENCE, "maxItems" => 500,
                     "description" => "Zones to check in the Zones / Programs view." },
        "building_segment_id" => SchemaShapes.id("bsg", "A Building Segment whose settings dialog opens.")
      }, :optional => %w[zones building_segment_id]).freeze

      module_function

      def install(feature)
        feature.query(NAME, :description => "Program export checks: a Program value missing, set points that " \
                                            "disagree or are inverted, a Phius rule over no Dwelling, counts not " \
                                            "entered, an Equipment Set in a non-residential Segment, the " \
                                            "multifamily lighting and plug load checks, and the occupancy " \
                                            "findings on exported Zones.",
                            :refuses => [], :params => SchemaShapes.object({}),
                            :result => PhComposer::Export::PREFLIGHT_RESULT, :examples => [{}]) do |request|
          call(request)
        end
        feature.view_command(LOCATE, :description => "Open the Zones tab on the Programs view with the given Zones " \
                                                     "checked, and a Building Segment's settings dialog when one " \
                                                     "is named.",
                                     :refuses => %w[session.inactive], :params => LOCATE_PARAMS,
                                     :side_effects => "Opens or raises the panel on the Zones tab.",
                                     :result => SchemaShapes.object({ "opened" => { "type" => "boolean" } }),
                                     :examples => [{ "zones" => [{ "zone_id" => "zon_Ab12Cd34Ef56",
                                                                   "zone_path" => [1201] }] }]) do |request|
          locate(request)
        end
      end

      def locate(request)
        intent = { "view" => VIEW }
        zones = request.params.fetch("zones", [])
        intent["zones"] = zones unless zones.empty?
        segment = request.params["building_segment_id"]
        intent["segmentSettings"] = segment if segment
        request.session.open_in_panel("ph_composer.zones", intent)
        { "opened" => true }
      end

      def call(request)
        raw_state = OccupancyState.read(request)
        state = exported(request, raw_state)
        spaces = request.query(SPACES)
        sums = spaces.fetch("zones").to_h { |row| [row.fetch("zone_id"), row] }
        rooms = RoomGeometry.read(request)
        areas = state.zones.to_h do |zone|
          totals = sums.fetch(zone.id, {})
          room = rooms[zone.reference.fetch("zone_path")]
          [zone.id, ExportPlan::Area.new(:floor_area_m2 => totals.fetch("floor_area_m2", 0.0).to_f,
                                         :icfa_m2 => totals.fetch("weighted_area_m2", 0.0).to_f,
                                         :room_floor_area_m2 => room.floor_area_m2,
                                         :room_volume_m3 => room.volume_m3,
                                         :airflow_mode => totals["airflow_mode"])]
        end
        input = ExportPlan::Input.new(:state => state, :catalog => catalog(request), :areas => areas,
                                      :export_identifiers => {},
                                      :multifamily => multifamily(request, state, spaces.fetch("spaces")))
        rows = ExportPlan.findings(input).map do |finding|
          row(finding.code, finding.record_id, finding.message, finding.blocks,
              locate_params(state, finding.zone_ids, finding.segment_id))
        end
        rows += read_rows(request, state, :raw_state => raw_state, :sums => sums, :rooms => rooms)
        { "findings" => rows, "repairs" => [] }
      rescue CodedError => error
        # A read this one makes refused, so the export would stop on the same cause: one blocking row says so,
        # and the other contributors' preflights still answer.
        { "findings" => [row(error.code, nil, error.message, true, nil)], "repairs" => [] }
      end

      # `state` less the Zones export leaves out with no Building Segment, and their Segments.
      def exported(request, state)
        left_out = Zones::ExportProjection.left_out_zones(request.scope).to_set(&:path)
        zones = state.zones.reject { |zone| left_out.include?(zone.reference.fetch("zone_path")) }
        ids = zones.filter_map(&:segment_id).to_set
        OccupancyState::State.new(:zones => zones, :segments => state.segments.select { |row| ids.include?(row.id) },
                                  :dwellings => state.dwellings)
      end

      def catalog(request)
        by_id = lambda do |kind|
          Store.all(request, kind).first.to_h do |record|
            [record.fetch("id"), Store::KINDS.fetch(kind).values(record).merge("id" => record.fetch("id"))]
          end
        end
        defaults = Settings.read(request.model)
        ExportPlan::Catalog.new(:programs => by_id.call(PROGRAM_KIND), :schedules => by_id.call(SCHEDULE_KIND),
                                :equipment_sets => by_id.call(EQUIPMENT_SET_KIND),
                                :default_program_id => defaults.fetch("default_program_id"),
                                :default_equipment_set_id => defaults.fetch("default_equipment_set_id"))
      end

      # The multifamily input as the export reads it from the snapshot: each exported Segment's settings and number
      # of floors, and each Space of an exported Zone with its iCFA and common-area values (Multifamily::Reads).
      def multifamily(request, state, space_rows)
        catalog = request.registry.catalog
        segments = state.segments.map do |segment|
          Multifamily::Reads.segment(request.engine.find(Occupancy::SEGMENT_KIND, segment.id), catalog)
        end
        spaces = space_rows.group_by { |row| row.dig("zone", "zone_id") }.transform_values do |rows|
          rows.map do |row|
            { "id" => row.fetch("id"), "number" => row.dig("values", "number"), "name" => row.dig("values", "name"),
              "icfa_m2" => row.dig("metrics", "weighted_area_m2").to_f,
              "values" => Multifamily::CommonAreas.values_of(row.fetch("extension_data", {}), catalog) }
          end
        end
        Multifamily::ExportLoads::Input.new(:settings => segments.to_h { |segment| [segment.id, segment.settings] },
                                            :floors => segments.to_h { |segment| [segment.id, segment.floors] },
                                            :spaces => spaces)
      end

      # The occupancy reads' findings on the exported Zones and their Segments, each a warning. The set points
      # finding is the plan's, which names the pair exported.
      def read_rows(request, state, raw_state: nil, sums: nil, rooms: nil)
        read = OccupancyReads.build(request, :state => raw_state, :sums => sums, :rooms => rooms)
        paths = state.zones.to_set { |zone| zone.reference.fetch("zone_path") }
        zones = read.zones.select { |row| paths.include?(row.dig("reference", "zone_path")) }
        zone_rows = zones.flat_map do |zone|
          zone.fetch("findings").map do |finding|
            row(finding.fetch("code"), zone.fetch("zone_id"), finding.fetch("message"), false,
                locate_params(state, [zone.fetch("zone_id")], nil))
          end
        end
        segments = read.segments.select { |segment| state.segment(segment.fetch("id")) }
        zone_rows + segments.flat_map do |segment|
          segment.fetch("findings").select { |finding| SEGMENT_CODES.include?(finding.fetch("code")) }.map do |finding|
            row(finding.fetch("code"), segment.fetch("id"), finding.fetch("message"), false,
                locate_params(state, [], segment.fetch("id")))
          end
        end
      end

      # What a row's Locate opens: its Zones checked, less a single dwelling's, which the Segment's settings decide.
      # Locate only locates: a row with Zones to check opens nothing else, and only a row with none (a single
      # dwelling's) opens that Segment's settings instead.
      def locate_params(state, zone_ids, segment_id)
        zones = zone_ids.filter_map { |id| state.zone(id) }
        single, checkable = zones.partition { |zone| state.segment(zone.segment_id)&.single? }
        params = {}
        if checkable.empty?
          segment_id ||= single.first&.segment_id
          params["building_segment_id"] = segment_id if segment_id
        else
          params["zones"] = checkable.first(LOCATE_LIMIT).map do |zone|
            DeepCopy.call(zone.reference.slice("zone_id", "zone_path"))
          end
        end
        params.empty? ? nil : { "name" => LOCATE, "params" => params }
      end

      # One preflight row. A started export's report carries the preflight's warnings, so a message that would
      # carry a local file path is replaced.
      def row(code, object_id, message, blocks, locate)
        message = PATH_LEFT_OUT if Diagnostics.absolute_path?(message)
        found = { "code" => code, "section" => SECTION, "object_id" => object_id, "message" => message,
                  "blocks_export" => blocks }
        locate ? found.merge("locate" => locate) : found
      end
    end
  end
end
