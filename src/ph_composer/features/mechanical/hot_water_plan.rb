# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The hot water export worked out once, in pure Ruby over plain values, so the export contributor and the
    # preflight read the same pairs and the same findings (context/CONTRACTS.md, "Mechanical equipment"). The Python
    # section builds honeybee-ph objects from the pairs and computes nothing.
    #
    # One pair per (Hot Water System, exported Zone) the System serves. Every pair of one System carries the same
    # values: its tap points, its Tanks in the slots Slotting gives them and its Heaters, each under the identifier
    # of its own record, so honeybee-ph holds equal systems on every Room and PHX keys each tank and heater once. A
    # System that serves no Zone, and a Zone in no Building Segment, give no pair; each has its finding.
    module HotWaterPlan
      SLOT = "hot_water_system_id"
      # A Tank's values each slot carries, as the Tank stores them.
      TANK_FIELDS = %w[tank_type quantity in_conditioned_space solar_connection solar_losses_w storage_loss_rate_w_k
                       storage_capacity_l standby_losses_w_k standby_fraction room_temp_c water_temp_c].freeze
      # A Heater's values each pair carries; the efficiency values its variant does not take are null.
      HEATER_FIELDS = (%w[variant percent_coverage in_conditioned_space] +
                       HotWater::Heaters::EFFICIENCY_FIELDS - HotWater::EfficiencyRating::FIELDS).freeze
      # An electric Heater with an EF or UEF is written as honeybee-ph's user-defined heater, with these; null on any
      # other. Its `rating` is what they come from, for the report.
      RATED_VARIANT = "user_defined"
      RATED_FIELDS = %w[performance_ratio source_energy_factor co2e_factor].freeze
      # The factors of grid electricity a Building Segment exports.
      Electricity = Struct.new(:source_energy, :co2e_g_kwh, keyword_init: true) do
        def to_s
          "source energy #{Units.format_number(source_energy, 4)}, CO2e #{Units.format_number(co2e_g_kwh, 4)} g/kWh"
        end
      end
      # A pooling note names this many Systems, and counts the rest.
      NAMES_SHOWN = 5
      Finding = ExportZones::Finding
      Plan = Struct.new(:pairs, :findings, keyword_init: true)

      module_function

      # `zones` are ExportZones::Zone values, one per Zone id. `systems` maps each stored System's id to its values
      # with its name; `heaters` and `tanks` are the stored Heaters and Tanks, each with its `user_data` where the
      # caller passes it through. `unreadable` are the ids of stored Systems that cannot be read, which the caller
      # reports itself: a Zone naming one is not missing one. `electricity` is each exported Building Segment's
      # Electricity by its record id.
      def call(zones:, systems:, heaters:, tanks:, electricity:, unreadable: [])
        exported, left_out = zones.sort_by(&:id).partition(&:exported)
        by_system = members(systems, heaters, tanks)
        served = exported.map { |zone| zone.slot(SLOT) }.compact.uniq.select { |id| systems.key?(id) }
        Plan.new(:pairs => pairs(exported, systems, by_system, electricity),
                 :findings => zone_findings(exported, systems, unreadable) +
                              ExportZones.item_findings(exported, left_out, systems, SLOT, "Hot Water System") +
                              incomplete_heaters(by_system, served) +
                              factors_differ(exported, by_system, electricity) + unslotted(served.sort, by_system) +
                              pooled(exported, systems) + mixed_methods(exported, systems) +
                              fixtures_not_exported(exported, systems) +
                              route_allowances(systems))
      end

      # Each System's Heaters in name order and its Tanks' slots, by System id.
      def members(systems, heaters, tanks)
        by_system = ->(rows) { rows.group_by { |row| row.fetch(SLOT) } }
        heaters_of = by_system.call(heaters)
        tanks_of = by_system.call(tanks)
        systems.keys.to_h do |id|
          [id, { :heaters => heaters_of.fetch(id, []).sort_by { |row| [row.fetch("name"), row.fetch("id")] },
                 :slots => HotWater::Slotting.call(tanks_of.fetch(id, [])) }]
        end
      end

      def pairs(zones, systems, members, electricity)
        zones.filter_map do |zone|
          id = zone.slot(SLOT)
          systems.key?(id) && pair(id, systems.fetch(id), members.fetch(id), zone, electricity)
        end.sort_by { |row| row.fetch("id") }
      end

      def pair(item_id, system, members, zone, electricity)
        row = { "id" => "#{item_id}_#{zone.id}", "item_id" => item_id, "zone_id" => zone.id,
                "system_identifier" => item_id, "display_name" => system.fetch("name"),
                "number_tap_points" => system.fetch("number_tap_points", nil),
                "piping_calc_method" => system.fetch("piping_calc_method", nil),
                "fixture_effectiveness" => system.fetch("fixture_effectiveness", nil),
                "fixture_effectiveness_value" => system.fetch("fixture_effectiveness_value", nil) }
        members.fetch(:slots).slots.each { |slot, tank| row[slot] = tank && member(tank, TANK_FIELDS) }
        row.merge("heaters" => members.fetch(:heaters).map { |heater| heater(heater, electricity[zone.segment_id]) })
      end

      # A Heater as its honeybee-ph object carries it. One with an EF or UEF takes its Building Segment's grid
      # electricity factors, since WUFI-Passive and METr hold a user-defined heater's own. Only the preflight, which
      # writes no pair, can have none to give.
      def heater(record, electricity)
        row = member(record, HEATER_FIELDS).merge(RATED_FIELDS.to_h { |key| [key, nil] }).merge("rating" => nil)
        rated = HotWater::EfficiencyRating.result(record)
        return row unless rated

        kind, value = record.values_at(*HotWater::EfficiencyRating::FIELDS)
        row.merge("variant" => RATED_VARIANT, "performance_ratio" => rated.performance_ratio,
                  "source_energy_factor" => electricity&.source_energy, "co2e_factor" => electricity&.co2e_g_kwh,
                  "rating" => { "kind" => kind, "value" => value, "energy_factor" => rated.energy_factor })
      end

      # A Tank or Heater as its honeybee-ph object carries it: the record's id as its identifier, its name, its
      # values and its `user_data` where the caller passed it through.
      def member(record, fields)
        row = { "identifier" => record.fetch("id"), "display_name" => record.fetch("name") }
        fields.each { |key| row[key] = record.fetch(key, nil) }
        record.key?("user_data") ? row.merge("user_data" => DeepCopy.call(record.fetch("user_data"))) : row
      end

      # An exported Zone with no Hot Water System, or one naming a System that is not stored.
      def zone_findings(zones, systems, unreadable)
        zones.filter_map do |zone|
          id = zone.slot(SLOT)
          if id.nil?
            Finding.new(:code => Codes::ZONE_NO_HOT_WATER, :record_id => zone.id, :blocks => false,
                        :message => "#{zone.titled} has no Hot Water System.")
          elsif !systems.key?(id) && !unreadable.include?(id)
            Finding.new(:code => Codes::ITEM_MISSING, :record_id => zone.id, :blocks => true,
                        :message => "#{SLOT} on #{zone.titled} names #{id}, which is not in the Model.")
          end
        end
      end

      # A draft remains visible in preflight even when its System is left out. A served System needs all its
      # Heaters, so the export blocks before translation if any is incomplete.
      def incomplete_heaters(members, served)
        exported_systems = served.to_h { |id| [id, true] }
        members.keys.sort.flat_map do |id|
          members.fetch(id).fetch(:heaters).filter_map do |heater|
            message = HotWater::Heaters.performance_problem(heater)
            next unless message

            Finding.new(:code => Codes::HOT_WATER_HEATER_INCOMPLETE, :record_id => heater.fetch("id"),
                        :blocks => exported_systems.key?(id), :message => message)
          end
        end
      end

      # Each Heater with an EF or UEF whose System serves Building Segments with different grid electricity factors.
      # Every Room of one System has to carry one equal system, so the Heater cannot have each Segment's own. A
      # Segment whose factors the caller could not read is not compared.
      def factors_differ(zones, members, electricity)
        zones.group_by { |zone| zone.slot(SLOT) }.sort_by { |id, _zones| id.to_s }.flat_map do |id, served|
          rated = members.fetch(id, { :heaters => [] }).fetch(:heaters).reject do |heater|
            heater[HotWater::EfficiencyRating::KIND].nil?
          end
          factors = served.to_h { |zone| [zone.segment, electricity[zone.segment_id]] }.compact
          next [] if rated.empty? || factors.values.uniq.length < 2

          named = factors.sort.map { |segment, values| "#{segment} (#{values})" }.join(", ")
          rated.map do |heater|
            Finding.new(:code => Codes::HOT_WATER_FACTORS_DIFFER, :record_id => heater.fetch("id"), :blocks => true,
                        :message => "Hot Water Heater #{Records::Names.quoted(heater.fetch('name'))} has an EF or " \
                                    "UEF, so it exports with its Building Segment's grid electricity factors, and it " \
                                    "serves Building Segments with different ones: #{named}. Give each its own Hot " \
                                    "Water System, or the same factors in their settings.")
          end
        end
      end

      # Each Tank of an exported System its role has no free slot for: the export leaves it out.
      def unslotted(system_ids, members)
        system_ids.flat_map do |id|
          members.fetch(id).fetch(:slots).unslotted.map do |tank|
            Finding.new(:code => Codes::TANK_UNSLOTTED, :record_id => tank.fetch("id"), :blocks => false,
                        :message => HotWater::Reads.unslotted_message(tank))
          end
        end
      end

      # Report each System's allowances once, even when several Rooms share it or none are exported.
      def route_allowances(systems)
        systems.sort.filter_map do |id, system|
          lengths = system["fixture_route_allowances_m"]
          next unless lengths

          total_m = lengths.sum(0.0)
          total = total_m.finite? ? format("%.6g m total", total_m) : "total exceeds the numeric range"
          route_word = lengths.one? ? "length" : "lengths"
          Finding.new(:code => Codes::FIXTURE_ROUTE_ALLOWANCES, :record_id => id, :blocks => false,
                      :message => "#{system.fetch('name')} has #{lengths.length} preliminary fixture route " \
                                  "#{route_word} (#{total}). Only connected distribution routes enter HBJSON.")
        end
      end

      # Each System that shares a Building Segment with another served System, once per Segment: PHX writes one
      # Variant per Segment, so WUFI-Passive and METr pool those Systems' tanks and heaters. `zones`
      # are exported Zones. The message names at most NAMES_SHOWN Systems and counts the rest.
      def pooled(zones, systems)
        served(zones, systems).flat_map do |segment, ids|
          next [] if ids.length < 2

          names = ids.map { |id| systems.fetch(id).fetch("name") }.sort
          shown = names.first(NAMES_SHOWN).join(", ")
          shown += " and #{names.length - NAMES_SHOWN} more" if names.length > NAMES_SHOWN
          ids.sort.map do |id|
            Finding.new(:code => Codes::HOT_WATER_POOLED, :record_id => id, :blocks => false,
                        :message => "#{shown} serve Building Segment #{segment}; WUFI-Passive and METr pool their " \
                                    "tanks and heaters.")
          end
        end
      end

      # Each System of a Building Segment whose served Systems set more than one piping calculation method, or one
      # method with different fixtures, once per Segment: PHX reads one method per Variant, ignores Systems that set
      # none, and falls back to its default, the floor method (4) with low flow fixtures, when the rest disagree; METr,
      # which has no floor method, gets the unit method (3). `zones` are exported Zones.
      def mixed_methods(zones, systems)
        served(zones, systems).flat_map do |segment, ids|
          methods = ids.to_h { |id| [id, HotWater::Fixtures.method_of(systems.fetch(id))] }.compact
          next [] if methods.values.uniq.length < 2

          same_number = methods.values.map(&:first).uniq.one?
          named = methods.map do |id, (method, setting)|
            "#{systems.fetch(id).fetch('name')} (#{same_number ? "#{method}, #{setting}" : method})"
          end.sort
          shown = named.first(NAMES_SHOWN).join(", ")
          shown += " and #{named.length - NAMES_SHOWN} more" if named.length > NAMES_SHOWN
          message = "#{shown} serve Building Segment #{segment} with different " \
                    "#{same_number ? 'fixtures' : 'piping calculation methods'}; WUFI-Passive gets the floor " \
                    "method (4) and METr the unit method (3)" \
                    "#{", both with #{HotWater::Fixtures::DEFAULT} fixtures" if same_number}."
          methods.keys.sort.map do |id|
            Finding.new(:code => Codes::HOT_WATER_METHOD_MIXED, :record_id => id, :blocks => false,
                        :message => message)
          end
        end
      end

      # Each System whose fixture choice is not what its Building Segment is written with, once per Segment. A choice
      # of low flow where low flow is written anyway gives none.
      def fixtures_not_exported(zones, systems)
        served(zones, systems).flat_map do |segment, ids|
          used = HotWater::Fixtures.used(ids.map { |id| systems.fetch(id) })
          ids.sort.filter_map do |id|
            system = systems.fetch(id)
            chosen = HotWater::Fixtures.chosen(system)
            next if chosen.nil? || chosen == used

            Finding.new(:code => Codes::HOT_WATER_FIXTURES_NOT_EXPORTED, :record_id => id, :blocks => false,
                        :message => "#{system.fetch('name')} has #{chosen} fixtures, but WUFI-Passive and METr get " \
                                    "#{used} for Building Segment #{segment}. #{fixtures_remedy(system)}")
          end
        end
      end

      def fixtures_remedy(system)
        method = system["piping_calc_method"]
        choose = "Choose Piping per unit (3) or Piping per floor (4)."
        return "It sets no calculation method. #{choose}" if method.nil?
        return "Its calculation method (#{method}) takes no fixtures. #{choose}" unless
          HotWater::Fixtures::METHODS.include?(method)

        "Give every Hot Water System there the same calculation method and fixtures."
      end

      # The stored Systems serving each Building Segment's `zones`, as `[segment, ids]` in Segment order.
      def served(zones, systems)
        zones.group_by(&:segment).sort_by { |segment, _zones| segment.to_s }.map do |segment, group|
          [segment, group.map { |zone| zone.slot(SLOT) }.compact.uniq.select { |id| systems.key?(id) }]
        end
      end
    end
  end
end
