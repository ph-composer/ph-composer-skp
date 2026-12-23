# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The Fan export (context/CONTRACTS.md, "Mechanical equipment"): one record per (Fan, exported Zone) pair, as
    # FanPlan works it out, for the Python section that adds each fan to its served Room as an exhaust ventilator and,
    # when the fan has Power, a linked PhSupportiveDevice of type 10 under the same identifier
    # (python/ph_composer_translation/mechanical_sections.py). The Serves payload is claimed once, by the Ventilator
    # export, whose projection gives every Zone with its slots; this section requires that one and reads it. It reads
    # each fan with its `user_data`, which both objects carry.
    #
    # The preflight's Fan rows come from the same plan (`preflight_rows`).
    module FanExport
      SECTION = "#{FEATURE_ID}.export.fans"
      ZONES = Zones::ExportProjection::SECTION
      # The exporter whose file the quantity warning is about, by its registered name.
      METR_EXPORTER = "metr"
      # One result row per pair: what conformance reads back. `digest` is the SHA-256 of the exhaust ventilator's
      # honeybee-ph dictionary as translated and `supportive_device_digest` the supportive device's (null without
      # Power), which conformance compares with each reloaded Room's own. The flow is the exhaust ventilator's, in
      # m3/s. The Python section's test holds its rows to these keys (tests/fixtures/mechanical/fan_result_fields.json).
      ROW_FIELDS = %w[id item_id zone_id zone_name display_name identifier exhaust_type quantity exhaust_flow_rate_m3s
                      annual_runtime_minutes norm_energy_demand_w in_conditioned_space annual_period_operation_khrs
                      digest supportive_device_digest].freeze
      RESULT_FIELDS = { "fans" => ROW_FIELDS }.freeze
      RESULT = RESULT_FIELDS.transform_values { |keys| [PhComposer::Export::Privacy.fields(keys)] }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 1,
                                            :requires => [ZONES, VentilationExport::SECTION],
                                            :result => RESULT) { |reader| records(reader) }
      end

      # The pairs, once the plan finds nothing blocking; every other finding is a note.
      def records(reader)
        fans = reader.records(FAN_KIND, :user_data => true).to_h { |row| [row.fetch("id"), row] }
        plan = FanPlan.call(:zones => reader.section(VentilationExport::SECTION), :fans => fans)
        VentilationExport.raise_blocking!(plan.findings)
        plan.findings.each { |finding| reader.note(finding.code, finding.record_id, finding.message) }
        plan.pairs
      end

      # The preflight's Fan rows: a blocking row for each unreadable fan and each metadata problem the export refuses
      # (a reserved `user_data` key, an extension payload it cannot leave out), then the plan's findings over the live
      # Model, each with the code and object the export notes. `zones` are the live ExportZones and `references` each
      # Zone's occurrence reference by id.
      def preflight_rows(request, zones, references)
        engine = request.engine
        records, unreadable = DefinitionLists.read(engine, FAN_KIND, engine.ids(FAN_KIND).sort)
        rows = unreadable.map do |row|
          Preflight.row(row.fetch("code"), SECTION, row.fetch("id"), row.fetch("message"), true)
        end
        rows.concat(Export::MetadataCheck.findings(request, records, :section => SECTION, :user_data => true))
        fans = records.to_h { |record| [record.fetch("id"), record] }
        plan = FanPlan.call(:zones => zones, :fans => fans,
                            :unreadable => unreadable.map { |row| row.fetch("id") })
        rows += plan.findings.map do |found|
          Preflight.row(found.code, SECTION, found.record_id, found.message, found.blocks,
                        Locate.row_locate(found.record_id, references))
        end
        rows + metr_quantity_rows(cased_pairs(request, plan.pairs, zones), references)
      end

      # The pairs whose Zone is in a certified Building Segment, the only ones METr gets a case for.
      def cased_pairs(request, pairs, zones)
        cased = zones.select(&:exported).group_by(&:segment_id)
                     .select { |segment_id, _zones| Certification::Segment.certified?(request, segment_id) }
                     .values.flatten.to_set(&:id)
        pairs.select { |pair| cased.include?(pair.fetch("zone_id")) }
      end

      # One METr warning per exported kitchen hood or dryer of quantity above 1: the pinned PHX writes one
      # range hood and one dryer per Building Segment, each at the average flow of one Fan (the Phius Certification
      # Guidebook's rule) and with no quantity, and only the supportive device its Power makes keeps the
      # quantity. A user-defined Fan's flow reaches METr times its quantity, so nothing is lost and it has no row.
      def metr_quantity_rows(pairs, references)
        counted = pairs.uniq { |pair| pair.fetch("item_id") }.select do |pair|
          pair.fetch("quantity") > 1 && pair.fetch("exhaust_type") != "user_defined"
        end
        counted.map do |pair|
          quantity = pair.fetch("quantity")
          power = pair.fetch("norm_energy_demand_w") ? " Its Power keeps quantity #{quantity}." : ""
          message = "#{Records::Names.titled('Fan', pair.fetch('display_name'), pair.fetch('item_id'))} has " \
                    "quantity #{quantity}. METr receives one range hood and one dryer per Building Segment, each " \
                    "at the average flow of one Fan.#{power}"
          Preflight.row(Codes::FAN_QUANTITY_NOT_IN_METR, SECTION, pair.fetch("item_id"), message, false,
                        Locate.row_locate(pair.fetch("item_id"), references))
                   .merge("exporters" => [METR_EXPORTER])
        end
      end
    end
  end
end
