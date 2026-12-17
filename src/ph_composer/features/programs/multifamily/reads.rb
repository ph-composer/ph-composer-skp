# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # What the multifamily reads gather from the Model, once: each residential Building Segment's Dwellings (the
      # occupancy read's rows, a single dwelling's house among them), the Spaces of its Zones that are in no Dwelling,
      # its number of floors and its settings; then `Loads` and the workbook list. A Zone in no Segment is left out of
      # the export, so it is never read here, and neither is a Space with no iCFA.
      module Reads
        SPACES = "ph_composer.spaces.all"
        SEGMENT_KIND = Occupancy::SEGMENT_KIND
        Segment = Struct.new(:id, :name, :category, :floors, :settings, :stored, :status, keyword_init: true)
        Gathered = Struct.new(:segments, :zones, :dwellings, :spaces, :programs, :catalog, keyword_init: true)

        module_function

        def gather(request)
          catalog = request.registry.catalog
          spaces = request.query(SPACES)
          sums = spaces.fetch("zones").to_h { |row| [row.fetch("zone_id"), row] }
          rows = OccupancyReads.build(request, :sums => sums)
          segments = request.engine.ids(SEGMENT_KIND).sort.map do |id|
            segment(request.engine.find(SEGMENT_KIND, id), catalog)
          end
          programs = Store.all(request, PROGRAM_KIND).first.to_h { |record| [record.fetch("id"), record] }
          Gathered.new(:segments => segments, :zones => rows.zones, :dwellings => rows.dwellings,
                       :spaces => spaces.fetch("spaces"), :programs => programs, :catalog => catalog)
        end

        def segment(record, catalog)
          data = record.fetch("extension_data", {})
          certification = Certification::Segment.values(Occupancy.payload(data, Certification::Segment::NAMESPACE,
                                                                          catalog))
          envelope = data[Settings::NAMESPACE]
          status = envelope && Records::Extension.status(envelope, catalog.extension(Settings::NAMESPACE))
          Segment.new(:id => record.fetch("id"), :name => record.fetch("name"),
                      :category => certification.fetch("category"),
                      :floors => certification.fetch(Certification::Segment::FLOORS),
                      :settings => Settings.values(data, catalog), :stored => !envelope.nil?, :status => status)
        end

        # ---------------------------------------------------------------- one Segment

        # `multifamily_loads.get`: one Segment's settings, its method and why, and while it is on Multifamily its
        # results with their parts and what is missing, and the workbook list.
        def get(request, id)
          gathered = gather(request)
          segment = gathered.segments.find { |candidate| candidate.id == id }
          raise CodedError.new("target.not_found", "There is no Building Segment with id #{id}.") unless segment

          summary(gathered, segment)
        end

        def summary(gathered, segment)
          base = { "id" => segment.id, "name" => segment.name, "category" => segment.category,
                   "settings" => segment.settings, "stored" => segment.stored, "extension_status" => segment.status }
          unless segment.category == "residential"
            return base.merge("applies" => false, "method" => nil, "method_reason" => "For residential Building " \
                                                                                      "Segments.",
                              "units" => 0, "dwellings" => [], "results" => nil, "workbook" => nil)
          end

          input = input(gathered, segment)
          units = input.dwellings.sum(&:units)
          chosen, reason = method_for(segment.settings["method"], units)
          dwellings = input.dwellings.map do |dwelling|
            { "name" => dwelling.name, "units" => dwelling.units, "bedrooms" => dwelling.bedrooms,
              "icfa_m2" => dwelling.icfa_m2, "high_efficacy" => dwelling.high_efficacy }
          end
          base = base.merge("applies" => true, "method" => chosen, "method_reason" => reason, "units" => units,
                            "dwellings" => dwellings)
          return base.merge("results" => nil, "workbook" => nil) unless chosen == "multifamily"

          loads = Loads.call(input)
          base.merge("results" => loads.fetch("results"), "interior_high_efficacy" => loads["interior_high_efficacy"],
                     "elevator_kwh" => loads["elevator_kwh"],
                     "workbook" => WorkbookList.call(input, loads, :floors => segment.floors))
        end

        # The method that applies and why: the one chosen, else Multifamily for more than one unit.
        def method_for(chosen, units)
          return [chosen, "Chosen in the Building Segment's settings."] if chosen
          return ["multifamily", "Automatic: its Dwellings hold #{units} units."] if units > 1

          ["single_family", "Automatic: its Dwellings hold #{units == 1 ? 'one unit' : 'no units'}."]
        end

        # ---------------------------------------------------------------- inputs

        def input(gathered, segment)
          zones = gathered.zones.select { |row| row.fetch("building_segment_id") == segment.id }
          Loads::Input.new(:settings => segment.settings, :floors => segment.floors,
                           :dwellings => dwellings(gathered, segment, zones),
                           :spaces => common_spaces(gathered, zones).map(&:last))
        end

        def dwellings(gathered, segment, zones)
          ids = zones.map { |row| row.fetch("zone_id") }
          gathered.dwellings.reject { |row| (row.fetch("zone_ids") & ids).empty? }.map do |row|
            members = zones.select { |zone| row.fetch("zone_ids").include?(zone.fetch("zone_id")) }
            fraction, share_reasons = high_efficacy(gathered, members)
            across = row.fetch("building_segment_ids") == [segment.id] ? [] : ["#{row.fetch('name')} holds Zones " \
                                                                               "in more than one Building Segment."]
            Loads::Dwelling.new(:name => row.fetch("name"), :units => row.fetch("units"),
                                :bedrooms => row.fetch("bedrooms"), :icfa_m2 => row.fetch("icfa_m2"),
                                :high_efficacy => fraction, :share_reasons => share_reasons, :reasons => across)
          end
        end

        # A Dwelling's share of high-efficacy interior fixtures: its Zones' Programs' shares, weighted by iCFA, or
        # alike where it has none.
        def high_efficacy(gathered, zones)
          shares = zones.map do |zone|
            program = gathered.programs[zone.fetch("program_id")]
            [program&.dig("lighting", "high_efficacy_fraction"), zone.fetch("icfa_m2"), zone]
          end
          reasons = shares.select { |share, _area, _zone| share.nil? }.map do |_share, _area, zone|
            "#{zone.fetch('name')} has no Program in the Model."
          end
          return [nil, reasons] unless reasons.empty?

          total = shares.sum { |_share, area, _zone| area }
          return [shares.sum(&:first) / shares.length, []] unless total.positive?

          [shares.sum { |share, area, _zone| share * area } / total, []]
        end

        # Each Space with a type, in a Zone of these that is in no Dwelling, as `[row, Loads::Space]`.
        def common_spaces(gathered, zones)
          common = zones.reject { |row| row.fetch("dwelling_id") || row.fetch("single_dwelling") }
                        .map { |row| row.fetch("zone_id") }
          gathered.spaces.filter_map do |row|
            next unless common.include?(row.dig("zone", "zone_id"))

            values = CommonAreas.values_of(row.fetch("extension_data", {}), gathered.catalog)
            area = row.dig("metrics", "weighted_area_m2")
            next if values.fetch("type").nil? || !area&.positive?

            [row, Loads::Space.new(:id => row.fetch("id"), :number => row.dig("values", "number"),
                                   :name => row.dig("values", "name"), :icfa_m2 => area, :values => values)]
          end
        end

        # ---------------------------------------------------------------- every Space

        # `common_areas.list`: every Space occurrence in a Zone of a Building Segment, with its type and values,
        # whether it counts (a Zone in no Dwelling, in a Segment on the Multifamily method), and what it works out to.
        # Loads are kept by occurrence, so a copy still sharing its original's id reads its own.
        def list(request)
          gathered = gather(request)
          zones = gathered.zones.to_h { |row| [row.fetch("zone_id"), row] }
          counted = {}
          methods = {}
          gathered.segments.each do |segment|
            summary = summary(gathered, segment)
            methods[segment.id] = summary.fetch("method")
            next unless summary.fetch("method") == "multifamily"

            members = zones.values.select { |row| row.fetch("building_segment_id") == segment.id }
            common_spaces(gathered, members).each do |row, space|
              counted[row.dig("reference", "entity_path")] = Loads.space_loads(space)
            end
          end
          rows = gathered.spaces.filter_map do |row|
            zone = zones[row.dig("zone", "zone_id")]
            next unless zone && zone.fetch("building_segment_id")

            space_row(gathered, row, zone, methods, counted[row.dig("reference", "entity_path")])
          end
          { "spaces" => rows }
        end

        def space_row(gathered, row, zone, methods, loads)
          data = row.fetch("extension_data", {})
          envelope = data[CommonAreas::NAMESPACE]
          { "space_id" => row.fetch("id"), "reference" => row.fetch("reference"),
            "number" => row.dig("values", "number"), "name" => row.dig("values", "name"),
            "zone_id" => zone.fetch("zone_id"), "zone_name" => zone.fetch("name"),
            "building_segment_id" => zone.fetch("building_segment_id"),
            "method" => methods[zone.fetch("building_segment_id")],
            "in_dwelling" => !zone.fetch("dwelling_id").nil? || zone.fetch("single_dwelling"),
            "icfa_m2" => row.dig("metrics", "weighted_area_m2"),
            "values" => CommonAreas.values_of(data, gathered.catalog), "stored" => !envelope.nil?,
            "extension_status" => envelope &&
              Records::Extension.status(envelope, gathered.catalog.extension(CommonAreas::NAMESPACE)),
            "counted" => !loads.nil?, "lighting_kwh" => loads&.fetch("lighting_kwh"),
            "plug_loads_kwh" => loads&.fetch("plug_loads_kwh"), "missing" => loads ? loads.fetch("missing") : [] }
        end
      end
    end
  end
end
