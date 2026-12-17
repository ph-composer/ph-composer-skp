# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The photovoltaic export worked out once, in pure Ruby over plain values, so the export contributor, the preflight
    # and the reads give the same records and the same findings (context/CONTRACTS.md, "Mechanical equipment"). The
    # Python section builds honeybee-ph objects from the records and computes nothing.
    #
    # One record per Array that a Building Segment with an exported Zone has, with a production above 0 and a factor.
    # PV serves the case, and PHX makes one case per Segment and reads every Room's devices, so each Array goes on one
    # Room: the Segment's exported Zone with the lowest id. Its identifier is its id, so PHX keys one device.
    module PhotovoltaicPlan
      ARRAY_IDS = SegmentPhotovoltaics::ARRAY_IDS
      # One Building Segment with an exported Zone: `zone_ids` are those Zones', `array_ids` its Arrays.
      Segment = Struct.new(:id, :name, :zone_ids, :array_ids, keyword_init: true) do
        def titled
          Records::Names.titled("Building Segment", name, id)
        end
      end
      Finding = ExportZones::Finding
      Plan = Struct.new(:records, :findings, keyword_init: true) do
        # The findings about one Array, as a read row gives them.
        def about(id)
          findings.select { |found| found.record_id == id }
        end
      end

      module_function

      # `segments` are the Segments with an exported Zone; `arrays` maps each stored Array's id to its values, with its
      # `name` and, where the caller passes it through, its `user_data`. `unreadable` are the ids of stored Arrays
      # that cannot be read, which the caller reports itself: a Segment naming one is not missing one.
      def call(segments:, arrays:, unreadable: [])
        segments = segments.sort_by(&:id)
        holders = arrays.keys.to_h { |id| [id, segments.select { |segment| segment.array_ids.include?(id) }] }
        findings = missing(segments, arrays, unreadable)
        records = holders.keys.sort.filter_map do |id|
          found = array_findings(id, arrays.fetch(id), holders.fetch(id))
          findings.concat(found)
          record(id, arrays.fetch(id), holders.fetch(id).first) if found.none? { |row| leaves_out?(row) }
        end
        Plan.new(:records => records, :findings => findings)
      end

      # Each id a Segment's list names that is not a stored Array: the export cannot say what it is.
      def missing(segments, arrays, unreadable)
        segments.flat_map do |segment|
          segment.array_ids.reject { |id| arrays.key?(id) || unreadable.include?(id) }.map do |id|
            Finding.new(:code => Codes::ITEM_MISSING, :record_id => segment.id, :blocks => true,
                        :message => "#{ARRAY_IDS} on #{segment.titled} names #{id}, which is not in the Model.")
          end
        end
      end

      def array_findings(id, values, holders)
        name = Records::Names.titled("Array", values.fetch("name"), id)
        return [unassigned(id, name)] if holders.empty?
        return [across(id, name, holders)] if holders.length > 1

        missing = Photovoltaics.missing(values)
        return [incomplete(id, name, missing)] unless missing.empty?

        values["capacity_kw"].nil? ? [capacity_missing(id, name)] : []
      end

      # Whether a finding keeps its Array out of the export; a missing capacity does not.
      def leaves_out?(finding)
        finding.code != Codes::PV_CAPACITY_MISSING
      end

      def unassigned(id, name)
        Finding.new(:code => Codes::PV_UNASSIGNED, :record_id => id, :blocks => false,
                    :message => "#{name} is in no Building Segment with an exported Zone, so the export leaves it " \
                                "out. Choose its Building Segment.")
      end

      def across(id, name, holders)
        names = holders.map(&:name).sort
        Finding.new(:code => Codes::PV_ACROSS_SEGMENTS, :record_id => id, :blocks => true,
                    :message => "#{name} is in #{holders.length} Building Segments (#{names.join(', ')}), so its " \
                                "production would count twice. Choose one.")
      end

      def incomplete(id, name, missing)
        wanted = missing.map do |key|
          key == "utilization_factor" ? "its utilization factor" : "its annual production, above 0"
        end
        Finding.new(:code => Codes::PV_INCOMPLETE, :record_id => id, :blocks => false,
                    :message => "#{name} needs #{wanted.join(' and ')}, so the export leaves it out.")
      end

      def capacity_missing(id, name)
        Finding.new(:code => Codes::PV_CAPACITY_MISSING, :record_id => id, :blocks => false,
                    :message => "#{name} has no capacity. Phius asks for it in the device's name; the array still " \
                                "exports.")
      end

      # The Array's record: on its Segment's exported Zone with the lowest id, a blank capacity as 0.
      def record(id, values, segment)
        row = { "id" => id, "zone_id" => segment.zone_ids.min, "building_segment_id" => segment.id,
                "segment" => segment.name, "identifier" => id, "display_name" => Photovoltaics.export_name(values),
                "capacity_kw" => values["capacity_kw"] || 0.0,
                "annual_production_kwh" => values.fetch("annual_production_kwh"),
                "utilization_factor" => values.fetch("utilization_factor") }
        values.key?("user_data") ? row.merge("user_data" => DeepCopy.call(values.fetch("user_data"))) : row
      end
    end
  end
end
