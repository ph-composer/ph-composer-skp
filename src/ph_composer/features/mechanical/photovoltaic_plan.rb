# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The photovoltaic export worked out once, in pure Ruby over plain values, so the export contributor, the preflight
    # and the reads give the same records and the same findings (context/CONTRACTS.md, "Mechanical equipment"). The
    # Python section builds honeybee-ph objects from the records and computes nothing.
    #
    # One record per Array that a Building Segment with an exported Zone has, with a production above 0 and its factor
    # or off-site kind. PV serves the case, and PHX makes one case per Segment and reads every Room's devices, so each
    # Array goes on one Room: the Segment's exported Zone with the lowest id. Its identifier is its id, so PHX keys one
    # device.
    #
    # The program checks read the Segment's Phius program and category (2024 Certification Guidebook v25.1.0,
    # 1.4.4.14 and N-4.2): CORE credits on-site renewables only, and asks for METr's PV utilization calculator for a
    # residential Segment and an entered factor for a non-residential one; ZERO asks for an entered factor on site.
    # Neither leaves the Array out.
    module PhotovoltaicPlan
      ARRAY_IDS = SegmentPhotovoltaics::ARRAY_IDS
      # One Building Segment with an exported Zone: `zone_ids` are those Zones', `array_ids` its Arrays. `category`
      # is `residential` or `non_residential`, `program` its Phius program's label and `level` that program's `core`
      # or `zero`, or nil for neither; all three nil where its certification settings cannot be read.
      Segment = Struct.new(:id, :name, :zone_ids, :array_ids, :category, :program, :level, keyword_init: true) do
        def titled
          Records::Names.titled("Building Segment", name, id)
        end
      end
      # Findings that keep the Array in the export.
      NOTES = [Codes::PV_CAPACITY_MISSING, Codes::PV_OFFSITE_CORE, Codes::PV_UTILIZATION_METHOD].freeze
      GUIDEBOOK = "Phius Certification Guidebook v25.1.0"
      Finding = ExportZones::Finding
      # What an incomplete Array's finding asks for, by the value it lacks.
      WANTED = { "annual_production_kwh" => "its annual production, above 0",
                 "utilization_factor" => "its utilization factor", "offsite_kind" => "its off-site kind" }.freeze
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
        found = missing.empty? ? [] : [incomplete(id, name, missing)]
        found << capacity_missing(id, name) if missing.empty? && values["capacity_kw"].nil?
        found + program_findings(id, name, values, holders.first)
      end

      # Whether a finding keeps its Array out of the export; a missing capacity and the program checks do not.
      def leaves_out?(finding)
        !NOTES.include?(finding.code)
      end

      # What the Segment's program asks of the Array and it does not do: an off-site Array on CORE, and an on-site
      # Array whose utilization is not found the way the program and category ask.
      def program_findings(id, name, values, segment)
        if Photovoltaics.location(values) == "off_site"
          segment.level == "core" ? [offsite_core(id, name, segment)] : []
        else
          wanted = wanted_method(segment)
          method = Photovoltaics.onsite_method(values)
          wanted.nil? || wanted == method ? [] : [utilization_method(id, name, segment, wanted)]
        end
      end

      # The on-site method Phius asks for: the calculator for CORE residential, an entered factor for CORE
      # non-residential and for ZERO; nil for a program of neither or a Segment whose settings cannot be read.
      def wanted_method(segment)
        case segment.level
        when "core" then segment.category == "residential" ? "calculator" : "entered"
        when "zero" then "entered"
        end
      end

      def offsite_core(id, name, segment)
        Finding.new(:code => Codes::PV_OFFSITE_CORE, :record_id => id, :blocks => false,
                    :message => "#{name} is off site, and #{segment.titled} is on #{segment.program}, which credits " \
                                "on-site renewables only (#{GUIDEBOOK}, 1.4.4.14). Choose On-site, or a ZERO program.")
      end

      def utilization_method(id, name, segment, wanted)
        has = wanted == "calculator" ? "has an entered utilization factor" : "uses METr's PV utilization calculator"
        Finding.new(:code => Codes::PV_UTILIZATION_METHOD, :record_id => id, :blocks => false,
                    :message => "#{name} #{has}. #{segment.titled} is #{asks(segment)}.")
      end

      # The Segment's category and program, and what Phius asks for there.
      def asks(segment)
        if segment.level == "zero"
          "on #{segment.program}, for which Phius asks for an entered factor, 100% on site (#{GUIDEBOOK}, N-4.2): " \
            "choose Enter a factor"
        elsif segment.category == "residential"
          "residential on #{segment.program}, for which Phius asks for METr's PV utilization calculator " \
            "(#{GUIDEBOOK}, 1.4.4.14): choose PV utilization calculator"
        else
          "non-residential on #{segment.program}, for which Phius asks for an entered factor, 75% or the one Phius " \
            "gave you (#{GUIDEBOOK}, 1.4.4.14): choose Enter a factor"
        end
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
        wanted = missing.map { |key| WANTED.fetch(key) }
        Finding.new(:code => Codes::PV_INCOMPLETE, :record_id => id, :blocks => false,
                    :message => "#{name} needs #{wanted.join(' and ')}, so the export leaves it out.")
      end

      def capacity_missing(id, name)
        Finding.new(:code => Codes::PV_CAPACITY_MISSING, :record_id => id, :blocks => false,
                    :message => "#{name} has no capacity. Phius asks for it in the device's name; the array still " \
                                "exports.")
      end

      # The Array's record: on its Segment's exported Zone with the lowest id, a blank capacity as 0, its location,
      # and the on-site method or the off-site kind, whichever applies, the other null. Its factor is the entered one,
      # or 1.0 where METr credits it.
      def record(id, values, segment)
        on_site = Photovoltaics.location(values) == "on_site"
        row = { "id" => id, "zone_id" => segment.zone_ids.min, "building_segment_id" => segment.id,
                "segment" => segment.name, "identifier" => id, "display_name" => Photovoltaics.export_name(values),
                "capacity_kw" => values["capacity_kw"] || 0.0,
                "annual_production_kwh" => values.fetch("annual_production_kwh"),
                "utilization_factor" => Photovoltaics.exported_factor(values),
                "location" => Photovoltaics.location(values),
                "onsite_method" => on_site ? Photovoltaics.onsite_method(values) : nil,
                "offsite_kind" => on_site ? nil : values.fetch("offsite_kind") }
        values.key?("user_data") ? row.merge("user_data" => DeepCopy.call(values.fetch("user_data"))) : row
      end
    end
  end
end
