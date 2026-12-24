# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # The check over the whole Model: one row per lite, with counts and the two inputs. It joins the other features'
    # whole reads, each made once, and works nothing out itself beyond which floors belong to which Zone.
    module Reads
      LIST = "#{FEATURE_ID}.lites.list"
      ALL = "#{FEATURE_ID}.lites.all"
      LITES = "ph_composer.windows.units.lites.all"
      UNITS = "ph_composer.windows.units.all"
      ZONES = "ph_composer.zones.occurrences"
      ZONE_FLOORS = "ph_composer.zones.faces.floors.all"
      SPACE_FLOORS = "ph_composer.spaces.floor_segments.all"
      DESIGN_TEMPERATURES = "ph_composer.climate.design_temperatures.get"
      # The Window's outline is not the size its Type's U-value was calculated for.
      OTHER_SIZE = %w[window.geometry_differs window.scaled window.sheared].freeze
      NAMES = %w[name type_name zone_name space_name].freeze
      # A row with its place in the read: the Window's path, then the lite's index in its Type.
      Entry = Data.define(:key, :row)

      module_function

      # A bad limit or cursor refuses before the Model is walked. The counts and inputs are the whole Model's on
      # every page.
      def list(request)
        Pages.limit(request.params)
        Pages.position(request, LIST)
        entries, counts, inputs = check(request)
        bound = lambda do |page|
          page.map { |entry| entry.row.merge(OccurrencePath.bounded_names(entry.row.slice(*NAMES))) }
        end
        page, next_cursor = Pages.bounded(request, LIST, entries, :key => :key.to_proc, :prepare => bound)
        { "lites" => page, "counts" => counts, "inputs" => inputs, "next_cursor" => next_cursor,
          "total" => entries.length }
      end

      def all(request)
        entries, counts, inputs = check(request)
        { "lites" => entries.map(&:row), "counts" => counts, "inputs" => inputs }
      end

      # [entries, counts, inputs] for every lite but those of a Window in a Zone that names no Building Segment, which
      # export leaves out with everything it holds.
      def check(request)
        inputs = { "heating_99_c" => request.query(DESIGN_TEMPERATURES).fetch("heating_99_c"),
                   "required_frsi" => Settings::SERVICE.read_for(request).fetch("required_frsi") }
        zones = request.query(ZONES).fetch("zones")
        left_out_zones = zones.select { |zone| zone.fetch("values")["building_segment_id"].nil? }
        left_out, units = request.query(UNITS).fetch("units").partition do |unit|
          left_out_zones.any? { |zone| inside?(path(unit), zone.dig("reference", "zone_path")) }
        end
        context = Context.new(:units => units.to_h { |unit| [path(unit), unit] }, :inputs => inputs,
                              :zones => zones.to_h { |zone| [zone.dig("reference", "zone_path"), zone] },
                              :floors => floors(request, zones))
        lites = request.query(LITES).fetch("lites").group_by { |lite| lite.dig("unit", "entity_path") }
        entries = lites.slice(*context.units.keys).flat_map do |unit_path, rows|
          rows.each_with_index.map { |lite, index| Entry.new(:key => [unit_path, index], :row => context.row(lite)) }
        end
        [entries, counts(entries, units, left_out), inputs]
      end

      def path(unit)
        unit.dig("reference", "entity_path")
      end

      def inside?(entity_path, zone_path)
        entity_path.first(zone_path.length) == zone_path
      end

      def counts(entries, units, left_out)
        tally = lambda do |key, results|
          found = entries.map { |entry| entry.row.fetch(key) }.tally
          results.to_h { |result| [result, found.fetch(result, 0)] }
        end
        untyped = units.count do |unit|
          unit.fetch("findings").any? { |finding| finding.fetch("code") == "window.unknown_type" }
        end
        { "lites" => entries.length, "comfort" => tally.call("comfort", Check::COMFORT_RESULTS),
          "condensation" => tally.call("condensation", Check::CONDENSATION_RESULTS),
          "windows_without_type" => untyped, "windows_left_out" => left_out.length }
      end

      # The Space floors and Zone floors to measure from, each by the path of the Zone they belong to.
      def floors(request, zones)
        paths = zones.map { |zone| zone.fetch("reference") }
                     .group_by { |reference| reference.fetch("zone_id") }
                     .transform_values { |rows| rows.map { |row| row.fetch("zone_path") } }
        segments = request.query(SPACE_FLOORS).fetch("floor_segments").select { |segment| segment.fetch("zone") }
        spaces = segments.group_by { |segment| zone_path_of(segment, paths) }.transform_values do |rows|
          rows.map { |row| HeadHeight.floor(row.fetch("loops_m"), :space_name => row.fetch("space_name")) }
        end
        faces = request.query(ZONE_FLOORS).fetch("floors").group_by { |floor| floor.dig("reference", "zone_path") }
        { :space => spaces,
          :zone => faces.transform_values { |rows| rows.map { |row| HeadHeight.floor(row.fetch("loops_m")) } } }
      end

      # The Zone a Floor Segment belongs to. A Space names its Zone by id, and a copied Zone shares its id with the
      # original until it is made independent, so of several the one the Space sits beside or inside is its own: the
      # path they share furthest. A tie is the first, as the Spaces read resolves it.
      def zone_path_of(segment, paths)
        candidates = paths.fetch(segment.dig("zone", "zone_id"))
        return candidates.first if candidates.one?

        segment_path = segment.dig("reference", "entity_path")
        shared = candidates.map do |zone_path|
          zone_path.zip(segment_path).take_while { |own, other| own == other }.length
        end
        shared.uniq.one? ? segment.dig("zone", "zone_path") : candidates.fetch(shared.index(shared.max))
      end

      # What every row is worked out from, by Window path and Zone path.
      Context = Data.define(:units, :zones, :floors, :inputs) do
        def row(lite)
          unit = units.fetch(lite.dig("unit", "entity_path"))
          facts = facts(lite, unit)
          comfort = Check.comfort(facts, inputs.fetch("heating_99_c"))
          condensation = Check.condensation(facts, inputs.fetch("required_frsi"))
          frame = Check.frame(facts)
          zone = zones[zone_path(unit)]
          { "unit" => lite.fetch("unit"), "element_id" => lite.fetch("element_id"), "name" => unit.fetch("name"),
            "type_name" => lite.fetch("type_name"), "zone_name" => zone && zone.fetch("values").fetch("name"),
            "space_name" => facts.measured.space_name, "head_height_m" => facts.measured.height_m,
            "head_source" => facts.measured.source, "crosses_floor" => facts.measured.crosses_floor,
            "u_w_m2k" => facts.u_value.value_w_m2k, "u_source" => facts.u_value.source,
            "u_allowed_w_m2k" => Check.limits(facts, inputs.fetch("heating_99_c"))&.pass_w_m2k,
            "comfort" => comfort.value, "comfort_reason" => comfort.reason,
            "frame_frsi" => frame&.frsi, "frame_source" => frame && (frame.estimated ? "estimated" : "entered"),
            "glass_frsi" => Check.glass(facts)&.frsi,
            "condensation" => condensation.value, "condensation_reason" => condensation.reason }
        end

        private

        def zone_path(unit)
          unit.fetch("host")&.fetch("zone_path")
        end

        def facts(lite, unit)
          values = UnitValues.of(unit)
          entered = values && values.fetch(lite.fetch("element_id"), {})
          outline_m = lite.fetch("outline_m")
          Check::Lite.new(:entered => entered, :placed => !outline_m.nil?,
                          :sloped => !outline_m.nil? && HeadHeight.sloped?(outline_m),
                          :measured => measured(outline_m, zone_path(unit), entered || {}),
                          :u_value => u_value(lite, entered || {}), :ug_w_m2k => lite.fetch("ug_w_m2k"),
                          :frames => lite.fetch("frames"))
        end

        # A typed height wins; the floor found still names the Space.
        def measured(outline_m, zone_path, entered)
          found = HeadHeight.measure(outline_m, :space_floors => floors.fetch(:space).fetch(zone_path, []),
                                                :zone_floors => floors.fetch(:zone).fetch(zone_path, []))
          typed_m = entered["head_height_m"]
          typed_m ? found.with(:height_m => typed_m, :source => "typed") : found
        end

        def u_value(lite, entered)
          rated = entered["rated_u_w_m2k"]
          return Check::UValue.new(:value_w_m2k => rated, :source => "rated", :other_size => false) if rated

          value = lite.fetch("uw_w_m2k")
          Check::UValue.new(:value_w_m2k => value, :source => value && "calculated",
                            :other_size => lite.fetch("findings").intersect?(OTHER_SIZE))
        end
      end
      private_constant :Entry, :Context
      private_class_method :check, :path, :inside?, :counts, :floors, :zone_path_of
    end
  end
end
