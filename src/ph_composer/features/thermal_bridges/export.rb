# frozen_string_literal: true

module PhComposer
  module ThermalBridges
    # The thermal-bridge export section (context/CONTRACTS.md, "Translation sections and artifacts"): one record
    # per run, read from the export snapshot and never the live Model, for the Python section that adds each
    # honeybee-ph PhThermalBridge to its Zone's Building-Segment. The runs come from the same Runs functions
    # the schedule uses, over facts the snapshot gives instead of the live walk: the assigned Edge entries,
    # the Zones section's Zone occurrences and the Faces section's classification. The Apertures section's
    # Window outlines add the window-perimeter finding.
    #
    # A missing type or psi-value refuses the section: no canonical pair is written. Every other finding is a
    # non-blocking note, so it reaches the report, and an Edge no Zone holds is left out with its note. The
    # preflight reads the same findings live, with the Edges each one locates.
    module ExportProjection
      SECTION = "#{FEATURE_ID}.export.thermal_bridges"
      PREFLIGHT = "#{FEATURE_ID}.export_preflight"
      # The exporter whose file the quantity warning is about, by its registered name.
      METR_EXPORTER = "metr"
      ZONES = "ph_composer.zones.export.zones"
      FACES = "ph_composer.zones.faces.export.faces"
      APERTURES = "ph_composer.windows.export.apertures"
      OUTLINES = "ph_composer.windows.units.outlines"
      RUN_FIELDS = %w[identifier display_name zone_id type_id type_name group psi_w_mk quantity length_m
                      heat_loss_w_k].freeze
      RESULT = { "thermal_bridge_runs" => [Export::Privacy.fields(RUN_FIELDS)] }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 1, :preflight => PREFLIGHT,
                                            :requires => [ZONES, FACES, APERTURES],
                                            :user_data_keys => ["ph_composer.thermal_bridge_type_id"],
                                            :result => RESULT,
                                            :report => method(:report)) { |reader| records(reader) }
        feature.query(PREFLIGHT, :description => "Thermal-bridge export checks: each run's and assigned Edge's " \
                                                 "findings, with the Edges each one locates.",
                                 :refuses => ScheduleRegistration::READ, :params => Shapes::NONE,
                                 :result => Export::PREFLIGHT_RESULT, :examples => [{}]) do |request|
          preflight(request)
        end
      end

      # Every finding the schedule gives, the window-perimeter warning included, and each unreadable assignment
      # as a blocking row, each locating its Edges with runs.locate.
      def preflight(request)
        facts, unreadable = Scan.call(request)
        names = Zones::Occurrences.zones(request.model).reject { |zone| Zones::Schema.exported?(zone.record) }
                                  .to_h { |zone| [zone.record.fetch("id"), zone.record.fetch("name")] }
        facts, gone = split_left_out(facts, names.keys)
        outlines, skipped = facts.empty? ? [[], nil] : outlines(request)
        schedule = Runs::Schedule.call(facts, :types => Scan.types(request.engine), :outlines => outlines)
        findings = skipped ? [skipped] : []
        findings += schedule.fetch("runs").flat_map do |run|
          run.fetch("findings").map do |finding|
            preflight_row(finding, run.fetch("identifier"), "#{run.fetch('display_name')}: ")
          end
        end
        findings += schedule.fetch("runs").filter_map { |run| metr_quantity_row(run) }
        ids = facts.to_h { |fact| [fact.path, fact.record_id] }
        findings += schedule.fetch("edge_findings").map do |finding|
          preflight_row(finding, ids[finding.fetch("path")])
        end
        findings += unreadable.map do |row|
          preflight_row({ "code" => row.fetch("code"), "blocks_export" => true,
                          "message" => "An assigned Edge's record cannot be read: #{row.fetch('message')} To " \
                                       "discard it, #{Assignment::Repair::ROUTE}.",
                          "locate" => { "edge_paths" => [row.fetch("path")] } }, nil)
        end
        counts = gone.map { |fact| fact.zone.fetch("zone_id") }.tally
        findings += left_out_counts(counts, names).map do |zone_id, message|
          { "code" => "thermal_bridge.zone_left_out", "section" => SECTION, "object_id" => zone_id,
            "message" => message, "blocks_export" => false }
        end
        { "findings" => findings + metadata_findings(request), "repairs" => [] }
      rescue CodedError => error
        { "findings" => [{ "code" => error.code, "section" => SECTION, "object_id" => nil,
                           "message" => error.message, "blocks_export" => true }], "repairs" => [] }
      end

      # The metadata extraction refuses, read as `records` and `facts` read it: each Type, and each Edge's
      # assignment with the envelopes another contributor claims on it.
      def metadata_findings(request)
        check = Export::MetadataCheck
        check.findings(request, check.definitions(request, TYPE_KIND), :section => SECTION) +
          check.findings(request,
                         check.entity_records(request.model, Assignment::STORE, :skip => left_out_entities(request)),
                         :section => SECTION, :target_kind => EDGE_KIND)
      end

      # The Zone Groups in no Building Segment, live: nothing inside them is read.
      def left_out_entities(request)
        Zones::ExportProjection.left_out_zones(request.model).map(&:entity)
      end

      # A METr warning for a run whose quantity is not 1: the pinned PHX writes METr each run's length once, with
      # no quantity. PHX merges only bridges of one name, and run names differ, so no merge carries it. A run
      # that blocks the export reaches no file and has its own finding.
      def metr_quantity_row(run)
        quantity = run.fetch("quantity")
        return nil if quantity == 1 || run.fetch("findings").any? { |finding| finding["blocks_export"] }

        shown = quantity == quantity.to_i ? quantity.to_i : quantity
        message = "#{Records::Names.titled('Thermal Bridge', run.fetch('display_name'))} has quantity #{shown}. " \
                  "METr receives its length once, with no quantity."
        preflight_row({ "code" => "thermal_bridge.quantity_not_in_metr", "message" => message,
                        "blocks_export" => false, "locate" => { "edge_paths" => run.fetch("edge_paths") } },
                      run.fetch("identifier")).merge("exporters" => [METR_EXPORTER])
      end

      def preflight_row(finding, object_id, prefix = "")
        { "code" => finding.fetch("code"), "section" => SECTION, "object_id" => object_id,
          "message" => prefix + finding.fetch("message"), "blocks_export" => finding.fetch("blocks_export"),
          "locate" => { "name" => ScheduleRegistration::LOCATE, "params" => finding.fetch("locate") } }
      end

      # Every placed Window's world outline, through Windows' published read, in as many pages as it takes, and
      # nil; or none and a non-blocking row saying the window-perimeter check was skipped, when Windows cannot
      # answer. Windows' own preflight reports why, so the thermal-bridge findings stand without it.
      def outlines(request)
        rows = []
        params = { "limit" => Pages::MAXIMUM_LIMIT }
        loop do
          page = request.query(OUTLINES, params)
          rows.concat(page.fetch("units").map { |row| row.fetch("outline_m") })
          break unless page["next_cursor"]

          params = params.merge("cursor" => page["next_cursor"])
        end
        [rows, nil]
      rescue CodedError => error
        [[], { "code" => error.code, "section" => SECTION, "object_id" => nil, "blocks_export" => false,
               "message" => "The window-perimeter check was skipped: #{error.message}" }]
      end

      def records(reader)
        types = reader.records(TYPE_KIND).to_h { |row| [row.fetch("id"), row] }
        left_out = reader.section(ZONES).reject { |row| row.fetch("exported") }
        facts = facts(reader)
        gone = reader.snapshot.records(Assignment::STORE.dictionary, :kind => "edge").filter_map do |entry, _record|
          left_out.find { |row| inside?(row.fetch("zone_path"), entry.path) }&.fetch("zone_id")
        end
        names = left_out.to_h { |row| [row.fetch("zone_id"), row.fetch("name")] }
        left_out_counts(gone.tally, names).each do |zone_id, message|
          reader.note("thermal_bridge.zone_left_out", zone_id, message)
        end
        outlines = reader.section(APERTURES).map { |row| row.fetch("outline_m") }
        schedule = Runs::Schedule.call(facts, :types => types, :outlines => outlines)
        blocking = schedule.fetch("runs").flat_map { |run| run.fetch("findings") }.find { |row| row["blocks_export"] }
        raise Export::Blocked.new(blocking.fetch("code"), blocking.fetch("message")) if blocking

        ids = facts.to_h { |fact| [fact.path, fact.record_id] }
        schedule.fetch("edge_findings").each do |finding|
          reader.note(finding.fetch("code"), ids[finding.fetch("path")], finding.fetch("message"))
        end
        schedule.fetch("runs").map do |run|
          run.fetch("findings").each do |finding|
            reader.note(finding.fetch("code"), run.fetch("identifier"),
                        "#{run.fetch('display_name')}: #{finding.fetch('message')}")
          end
          { "id" => run.fetch("identifier"), "zone_id" => run.dig("zone", "zone_id") }
            .merge(run.slice(*%w[display_name type_id type_name group psi_w_mk quantity closed points_m]))
        end.sort_by { |record| record.fetch("id") }
      end

      # Each assigned Edge occurrence in the snapshot as a Runs::Fact: its Zone from the Zones section, the
      # values of its Zone Faces from the Faces section, and whether a ComponentInstance holds it. The snapshot
      # keeps no Group's definition, so a copied Group whose storage two Groups still share reads as unshared
      # here, where the live schedule says shared. Its record passes the metadata boundary like any entity
      # record; its user_data stays in the Model, since a run joins many Edges and no one Edge's data stands
      # for it.
      def facts(reader)
        snapshot = reader.snapshot
        zones = reader.section(ZONES)
        faces = reader.section(FACES).to_h { |row| [row.fetch("path"), row] }
        storage = snapshot.entries.select { |entry| entry.kind == "component_instance" }
                          .to_h { |entry| [entry.path, true] }
        snapshot.records(Assignment::STORE.dictionary, :kind => "edge").filter_map do |entry, record|
          # An Edge in a Zone in no Building Segment leaves with its Zone, unread.
          next if Zones::ExportProjection.left_out?(reader, entry.path)

          begin
            Assignment.validate!(record)
          rescue CodedError => error
            raise Export::Blocked.new(error.code, error.message)
          end
          reader.entity_record(record, :fields => %w[thermal_bridge_type_id quantity], :target_kind => EDGE_KIND,
                                       :path => entry.path)
          zone, reason = owner(zones, entry.path)
          geometry = entry.geometry
          Runs::Fact.new(:path => entry.path, :zone => zone, :reason => reason,
                         :record_id => record.fetch("id"), :type_id => record.fetch("thermal_bridge_type_id"),
                         :quantity => record.fetch("quantity"), :points_m => geometry.points_m,
                         :vertex_ids => geometry.vertex_ids,
                         :faces => face_values(faces, entry.path[0...-1], geometry.face_ids),
                         :shared => (1...entry.path.length).any? { |length| storage.key?(entry.path[0, length]) })
        end
      end

      # The Zone occurrence that owns an Edge at `path`, as `{zone_id, zone_path, name, building_segment}`, or nil
      # and why: `outside_zone`. Zones' own rule, read from its projection; a Zone inside a Zone refuses, as the
      # Zones section does.
      def owner(zones, path)
        holding = zones.select { |zone| inside?(zone.fetch("zone_path"), path) }
        if holding.length > 1
          raise Export::Blocked.new("face.wrong_zone", "An assigned Edge is contained by more than one Zone.")
        end
        return [nil, "outside_zone"] if holding.empty?

        [holding.first.slice("zone_id", "zone_path", "name", "building_segment"), nil]
      end

      # The facts whose Edge sits in a Zone export includes, and those in a Zone `left_out` names by id, which
      # leave with their Zone and are neither scheduled nor checked.
      def split_left_out(facts, left_out)
        facts.partition { |fact| !left_out.include?(fact.zone&.fetch("zone_id")) }
      end

      # Per left-out Zone, by id, the sentence counting the assigned Edges that went with it, from their counts by
      # Zone id.
      def left_out_counts(counts, names)
        counts.sort.map do |zone_id, count|
          zone = Records::Names.titled("Zone", names.fetch(zone_id))
          [zone_id, "#{count} assigned #{count == 1 ? 'Edge' : 'Edges'} in #{zone}, which is in no Building " \
                    "Segment, #{count == 1 ? 'is' : 'are'} left out of export with it."]
        end
      end

      def inside?(parent, path)
        path.length > parent.length && path[0, parent.length] == parent
      end

      # As ph_composer.zones.faces.host_context reads them live: a Zone Face's recorded values, empty when it is
      # unclassified, and nothing for a Face that is not a Zone Face.
      def face_values(faces, container, face_ids)
        face_ids.filter_map do |id|
          row = faces[container + [id]]
          next unless row

          row["record"] ? row["record"].slice("face_type", "boundary_condition") : {}
        end
      end

      # The runs exported, by type and by group, from the run's result rows: length and psi times length times
      # quantity.
      def report(result, display_units)
        rows = result.fetch("thermal_bridge_runs", [])
        return [] if rows.empty?

        length = PhComposer::Units.label(:quantity => "length", :system => display_units)
        loss = PhComposer::Units.label(:quantity => "heat_loss_rate", :system => display_units)
        by_type = rows.group_by { |row| row.fetch("type_id") }.map do |_id, typed|
          group = typed.first.fetch("group")
          [typed.first.fetch("type_name"), Type::GROUP_WORDS.fetch(group, group),
           typed.length, figure(typed.sum { |row| row.fetch("length_m") }, "length", display_units),
           figure(typed.sum { |row| row.fetch("heat_loss_w_k") }, "heat_loss_rate", display_units)]
        end.sort_by(&:first)
        by_group = Type::GROUP_WORDS.map do |group, words|
          [words, figure(rows.select { |row| row.fetch("group") == group }.sum { |row| row.fetch("heat_loss_w_k") },
                         "heat_loss_rate", display_units)]
        end
        html = Export::ReportHtml.table(["Type", "Group", "Runs", "Length (#{length})", "Heat loss (#{loss})"],
                                        by_type) +
               Export::ReportHtml.table(["Group", "Heat loss (#{loss})"], by_group)
        [Export::ReportHtml.section("Thermal bridges", html)]
      end

      def figure(value, quantity, display_units)
        Kernel.format("%.3f", PhComposer::Units.to_display(value, :quantity => quantity, :system => display_units))
      end
    end
  end
end
