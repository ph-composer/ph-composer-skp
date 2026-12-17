# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # Pure: what the Program export does for a residential Building Segment on the Multifamily method
      # (context/CONTRACTS.md, "Multifamily loads"), over ExportPlan's rows. The export reads its inputs from the
      # snapshot and the preflight reads them live; both hand them here through ExportPlan, so the loads, the devices
      # they replace and the findings are the same either way, and the same as `multifamily_loads.get` reads them.
      #
      # On Multifamily the Segment's Zones export none of the four Phius single-family lighting and plug load devices,
      # from their Equipment Sets or their Program's lighting. Its first exported Zone by id carries its five loads,
      # each a user-defined annual device of quantity 1 and 0 W for EnergyPlus, and each Room a plain load for its
      # Dwelling's or its own common areas' plug loads. A load of 0 kWh, or one that cannot be worked out, exports none.
      module ExportLoads
        # What ExportPlan's input carries for it: each Segment's settings and its number of floors as entered, by
        # Segment id, and each exported Zone's Spaces, by Zone id, each `{ "id", "number", "name", "icfa_m2",
        # "values" }` with its common-area values.
        Input = Struct.new(:settings, :floors, :spaces, keyword_init: true)
        # One residential Segment as the export reads it: the method that applies, and on Multifamily its loads
        # (Loads.call), the Zone that carries them and the inputs they come from.
        Segment = Struct.new(:id, :name, :method, :units, :input, :loads, :carrier_id, keyword_init: true) do
          def multifamily?
            method == "multifamily"
          end
        end

        # The Equipment Set devices the five loads stand in for.
        SINGLE_FAMILY = %w[phius_mel phius_lighting_interior phius_lighting_exterior phius_lighting_garage].freeze
        # A custom device that may count what the five loads already hold.
        CUSTOM = %w[custom_annual_lighting custom_annual_mel].freeze
        # Each load's device type, name, comment and whether it is in conditioned space (2024 Guidebook 1.4.4.8).
        DEVICES = {
          "interior_lighting" => ["custom_annual_lighting", "Interior lighting", "Interior", true],
          "exterior_lighting" => ["custom_annual_lighting", "Exterior lighting", "Exterior", false],
          "garage_lighting" => ["custom_annual_lighting", "Garage lighting", "Garage", false],
          "plug_loads" => ["custom_annual_mel", "Plug loads", "Plug loads", true],
          "plug_loads_outside" => ["custom_annual_mel", "Plug loads outside", "Plug loads outside", false]
        }.freeze
        DEVICE_ID = "dev_MULTIFAMILY"
        HOURS_PER_YEAR = Derive::HOURS_PER_YEAR
        NAMED = 5

        module_function

        # ---------------------------------------------------------------- the Segments

        # Each residential Segment with an exported Zone, by id. `groups` are ExportPlan's Dwelling groups.
        def segments(rows, groups, input)
          rows.group_by { |row| row.zone.segment_id }.each_with_object({}) do |(id, members), found|
            segment = members.first.segment
            next unless segment && segment.category == "residential"

            found[id] = segment(segment, members, groups, input.multifamily)
          end
        end

        def segment(segment, members, groups, multifamily)
          settings = multifamily.settings.fetch(segment.id) { DeepCopy.call(Settings::DEFAULTS) }
          dwellings = groups.values.select { |group| group.any? { |row| row.zone.segment_id == segment.id } }
                            .map { |group| dwelling(group, segment.id) }
          input = Loads::Input.new(:settings => settings, :floors => multifamily.floors[segment.id],
                                   :dwellings => dwellings, :spaces => common_spaces(members, multifamily))
          units = dwellings.sum(&:units)
          method, = Reads.method_for(settings["method"], units)
          Segment.new(:id => segment.id, :name => segment.name, :method => method, :units => units, :input => input,
                      :loads => method == "multifamily" ? Loads.call(input) : nil,
                      :carrier_id => members.min_by { |row| row.zone.id }.zone.id)
        end

        # A Dwelling as Loads counts it, from its exported Zones: its units, its counts (ExportPlan.counts), its iCFA
        # over every Zone, and its Zones' Programs' shares of high-efficacy interior fixtures weighted by iCFA, as
        # `multifamily_loads.get` reads them.
        def dwelling(group, segment_id)
          dwelling = group.first.dwelling
          members = group.select { |row| row.zone.segment_id == segment_id }
          share, share_reasons = high_efficacy(members)
          across = group.map { |row| row.zone.segment_id }.uniq == [segment_id] ? [] : [
            "#{dwelling.fetch('name')} holds Zones in more than one Building Segment."
          ]
          Loads::Dwelling.new(:name => dwelling.fetch("name"), :units => dwelling.fetch("units"),
                              :bedrooms => ExportPlan.counts(group)["bedrooms"],
                              :icfa_m2 => group.sum { |row| row.input.icfa_m2 }, :high_efficacy => share,
                              :share_reasons => share_reasons, :reasons => across)
        end

        def high_efficacy(members)
          shares = members.map { |row|
            [row.program&.dig("lighting", "high_efficacy_fraction"), row.input.icfa_m2, row]
          }
          reasons = shares.select { |share, _area, _row| share.nil? }.map do |_share, _area, row|
            "#{row.zone.name} has no Program in the Model."
          end
          return [nil, reasons] unless reasons.empty?

          total = shares.sum { |_share, area, _row| area }
          return [shares.sum(&:first) / shares.length, []] unless total.positive?

          [shares.sum { |share, area, _row| share * area } / total, []]
        end

        # Each Space with a type and an iCFA in the Segment's Zones that are in no Dwelling.
        def common_spaces(members, multifamily)
          members.reject(&:dwelling).flat_map { |row| typed_spaces(row, multifamily) }
        end

        def typed_spaces(row, multifamily)
          multifamily.spaces.fetch(row.zone.id, []).filter_map do |space|
            next if space.dig("values", "type").nil? || !space.fetch("icfa_m2").positive?

            Loads::Space.new(:id => space.fetch("id"), :number => space["number"], :name => space["name"],
                             :icfa_m2 => space.fetch("icfa_m2"), :values => space.fetch("values"))
          end
        end

        # ---------------------------------------------------------------- findings

        LABELS = { "interior_lighting" => "interior lighting", "exterior_lighting" => "exterior lighting",
                   "garage_lighting" => "garage lighting", "plug_loads" => "plug loads",
                   "plug_loads_outside" => "plug loads outside" }.freeze

        # Every warning the multifamily loads give, as ExportPlan findings; none blocks the export. `catalog` gives
        # each Zone's Equipment Set.
        def findings(rows, plans, catalog, multifamily)
          found = one_unit_findings(plans)
          plans.each_value do |plan|
            next unless plan.multifamily?

            members = rows.select { |row| row.zone.segment_id == plan.id }
            found.concat(space_findings(plan, members, multifamily))
            found.concat(value_findings(plan))
            found.concat(custom_device_findings(plan, members, catalog))
          end
          found
        end

        # Two or more residential Segments of one unit each, on Automatic: one building modelled a house per Segment
        # exports single-family devices for each, which Phius asks of no building with more than one unit.
        def one_unit_findings(plans)
          single = plans.values.select do |plan|
            plan.units == 1 && plan.input.settings["method"].nil?
          end
          return [] if single.length < 2

          names = single.map(&:name)
          listed = names.first(NAMED).join(", ") + (names.length > NAMED ? " and #{names.length - NAMED} more" : "")
          [ExportPlan.warn("programs.multifamily_one_unit_segments", single.first.id,
                           "#{listed} each hold one dwelling unit, with their lighting and plug loads on Automatic, " \
                           "so each exports the Phius single-family devices. If they are one building, choose " \
                           "Multifamily in each one's settings.", [], single.first.id)]
        end

        # A Space in no Dwelling with no type, which counts nothing; and a Space with a type in a Dwelling's Zone,
        # which counts as part of the Dwelling.
        def space_findings(plan, members, multifamily)
          untyped, typed = [], []
          members.each do |row|
            multifamily.spaces.fetch(row.zone.id, []).each do |space|
              next unless space.fetch("icfa_m2").positive?

              type = space.dig("values", "type")
              untyped << [row, space] if row.dwelling.nil? && type.nil?
              typed << [row, space] if row.dwelling && type
            end
          end
          found = []
          unless untyped.empty?
            found << ExportPlan.warn("programs.multifamily_common_area_missing", plan.id,
                                     "#{labels(untyped)} in #{plan.name} #{verb(untyped, 'has', 'have')} no " \
                                     "common-area type, so #{verb(untyped, 'it exports', 'they export')} no lighting " \
                                     "or plug loads. Choose one in the Common areas view.", zone_ids(untyped))
          end
          unless typed.empty?
            found << ExportPlan.warn("programs.multifamily_common_area_in_dwelling", plan.id,
                                     "#{labels(typed)} in #{plan.name} #{verb(typed, 'has', 'have')} a common-area " \
                                     "type but #{verb(typed, 'is', 'are')} in a Dwelling's Zone, so " \
                                     "#{verb(typed, 'it counts', 'they count')} as part of the Dwelling. Clear the " \
                                     "type, or take the Zone out of the Dwelling.", zone_ids(typed))
          end
          found
        end

        # A load that cannot be worked out, left out of the export; and typed loads with no source.
        def value_findings(plan)
          results = plan.loads.fetch("results")
          found = results.filter_map do |load, result|
            next unless result.fetch("kwh").nil?

            ExportPlan.warn("programs.multifamily_value_missing", plan.id,
                            "#{Words.possessive(plan.name)} #{LABELS.fetch(load)} cannot be worked out: " \
                            "#{result.fetch('missing').join(' ')} It is left out of the export until the value is " \
                            "entered or the result typed.", [], plan.id)
          end
          settings = plan.input.settings
          if results.any? { |_load, result| result.fetch("typed_kwh") } && settings["typed_source"].to_s.strip.empty?
            found << ExportPlan.warn("programs.multifamily_no_source", plan.id,
                                     "#{plan.name} has typed lighting or plug loads with no source. Say where the " \
                                     "numbers come from.", [], plan.id)
          end
          found
        end

        # An Equipment Set a Zone here exports with a custom lighting or plug load device, which may count again what
        # the five loads hold.
        def custom_device_findings(plan, members, catalog)
          members.group_by { |row| ExportPlan.equipment_set_id(row, catalog) }.filter_map do |set_id, used|
            set = set_id && catalog.equipment_sets[set_id]
            next unless set && set.fetch("devices").any? { |device| CUSTOM.include?(device.fetch("type")) }

            ExportPlan.warn("programs.multifamily_custom_device", set_id,
                            "#{set.fetch('name')} has a custom lighting or plug load device, which exports beside " \
                            "#{Words.possessive(plan.name)} multifamily loads and may count them twice.",
                            used.map { |row| row.zone.id })
          end
        end

        def labels(pairs)
          names = pairs.map { |_row, space| Loads::Space.new(:number => space["number"], :name => space["name"]).label }
          listed = names.first(NAMED).join(", ")
          names.length > NAMED ? "#{listed} and #{names.length - NAMED} more" : listed
        end

        def verb(pairs, one, many)
          pairs.length == 1 ? one : many
        end

        def zone_ids(pairs)
          pairs.map { |row, _space| row.zone.id }.uniq
        end

        # ---------------------------------------------------------------- the Rooms

        # Whether the Zone's Phius single-family devices give way: it is in a Segment on Multifamily.
        def replaces?(plans, row)
          plans[row.zone.segment_id]&.multifamily? || false
        end

        # Whether the Zone is on the Multifamily side of a Dwelling whose Zones are in Segments on different methods.
        def split?(plans, row, group)
          replaces?(plans, row) && group.any? { |member| !replaces?(plans, member) }
        end

        # The five loads, on the Segment's carrier Room only: each worked out or typed and above 0 kWh, a
        # user-defined annual device of quantity 1, 0 W for EnergyPlus. The identifier names the Segment, so PHX,
        # which adds up quantities by identifier, never adds one to another Segment's.
        def devices(plans, row, export_identifier)
          plan = plans[row.zone.segment_id]
          return [] unless plan&.multifamily? && plan.carrier_id == row.zone.id

          plan.loads.fetch("results").filter_map do |load, result|
            kwh = result.fetch("kwh")
            next unless kwh&.positive?

            type, name, comment, inside = DEVICES.fetch(load)
            device = EquipmentTypes.device(type, DEVICE_ID, "display_name" => name, "comment" => comment,
                                                            "in_conditioned_space" => inside,
                                                            "energy_demand" => kwh.to_f)
            EquipmentTypes.hbph(device, 1).merge("identifier" => "#{export_identifier}-multifamily-#{load}",
                                                 "process_id" => "#{row.zone.id}-multifamily-#{load}",
                                                 "occupants" => 0.0, "bedrooms" => 0.0, "floor_area_ft2" => 0.0,
                                                 "watts" => 0.0, "load" => load)
          end
        end

        # A Room's plain plug load for EnergyPlus, W: its Dwelling's plug loads on the Dwelling's largest Room, or the
        # plug loads of its own Spaces with a common-area type, over the year. Nil off Multifamily, and where there
        # is none or it cannot be worked out. PHX reads no plain load in a residential Segment.
        def plug_load_w(plans, row, group, largest, multifamily)
          return nil unless replaces?(plans, row)

          kwh = if row.dwelling
                  dwelling_plug_loads(group) if largest
                else
                  typed_spaces(row, multifamily).sum { |space| Loads.space_loads(space).fetch("plug_loads_kwh") }
                end
          kwh&.positive? ? kwh * 1000.0 / HOURS_PER_YEAR : nil
        end

        def dwelling_plug_loads(group)
          bedrooms = ExportPlan.counts(group)["bedrooms"]
          return nil if bedrooms.nil?

          Derive.misc_electrical_kwh(bedrooms, group.sum { |row| row.input.icfa_m2 } * Loads::FT2_PER_M2,
                                     group.first.dwelling.fetch("units"))
        end

        # What the export report reads for a Segment on Multifamily: its five loads, how each was found, the source of
        # the typed ones and the workbook version. Nil on any other method.
        def record(plan, text)
          return nil unless plan&.multifamily?

          settings = plan.input.settings
          { "typed_source" => written(settings["typed_source"], text),
            "workbook_version" => written(settings["workbook_version"], text),
            "loads" => plan.loads.fetch("results").map do |load, result|
              { "load" => load, "kwh" => result.fetch("kwh"), "source" => result.fetch("source") }
            end }
        end

        # A typed text as the record carries it: null when blank, or when it reads as a local file path.
        def written(value, text)
          kept = text.call(value, nil)
          kept.to_s.strip.empty? ? nil : kept
        end

        # The [Segment id, text] pairs a Segment on Multifamily writes, for the export's local-path check.
        def texts(plans)
          plans.values.select(&:multifamily?).flat_map do |plan|
            plan.input.settings.values_at("typed_source", "workbook_version").compact.map { |value| [plan.id, value] }
          end
        end
      end
    end
  end
end
