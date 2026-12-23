# frozen_string_literal: true

require "set"

module PhComposer
  module Spaces
    # The Spaces export section (context/CONTRACTS.md, "Translation sections and artifacts"): one record per
    # Space occurrence, read from the export snapshot and never the live Model, for the Python section that
    # attaches each honeybee-ph Space to its Zone's Room. A Floor Segment's loops are projected onto the
    # horizontal plane at its outer loop's mean height, so the area honeybee-ph reads back is the plan area the
    # metrics use, and each Volume carries its preview prism (Prism) as its geometry. Airflows leave as stored,
    # an absent rate absent, with each Space's Zone's airflow mode (`airflow_mode`, section version 2), which
    # the translation follows and never derives.
    #
    # The preflight reports every finding the Spaces read gives a row, with whether it blocks export, where to
    # find it, and the repair its finding names. The contract itself refuses a structure it cannot write.
    module ExportProjection
      SECTION = "#{FEATURE_ID}.export.spaces"
      PREFLIGHT = "#{FEATURE_ID}.export_preflight"
      ZONES_SECTION = "ph_composer.zones.export.zones"
      # The most Zone occurrences the Faces Locate takes at once; a copied Zone past it is located by its first.
      LOCATE_ZONES = 500
      # The exporter a Zone with no Spaces, or a Space with no floor area, blocks, by its registered name.
      METR_EXPORTER = "metr"
      # The findings that leave a Space no floor area when every one of its Volumes shows one: the pinned PHX
      # divides by a Space's floor area and fails the METr conversion (context/CONTRACTS.md, "Translation
      # sections and artifacts").
      FLOORLESS = %w[space.empty space.volume_empty].freeze
      TOTALS = %w[floor_area_m2 weighted_area_m2 net_volume_m3].freeze
      SCHEDULE = (%w[space_id zone_id zone_name building_segment number name height_m offset_from_zone] + TOTALS +
                  AIRFLOWS).freeze
      # The schedule's columns: heading, field and quantity (nil for text).
      COLUMNS = [["No.", "number", nil], ["Name", "name", nil], ["Floor area", "floor_area_m2", "area"],
                 ["Weighted area (iCFA)", "weighted_area_m2", "area"], ["Height", "height_m", "length"],
                 ["Net volume", "net_volume_m3", "volume"], ["Supply", "v_sup_m3h", "airflow"],
                 ["Extract", "v_eta_m3h", "airflow"], ["Transfer", "v_tran_m3h", "airflow"]].freeze
      # The batch repair a finding's `repair` names: the action, the param its reference goes in, whether the
      # preflight ticks it by default, and its label.
      Repair = Struct.new(:action, :param, :checked, :label, keyword_init: true)
      REPAIRS = {
        "unhost" => Repair.new(:action => "#{FEATURE_ID}.unhost", :param => "space", :checked => false,
                               :label => "Remove the Space from its missing Zone"),
        "make_independent" => Repair.new(:action => "#{FEATURE_ID}.make_independent", :param => "reference",
                                         :checked => false, :label => "Make the copy independent"),
        "adopt_outside" => Repair.new(:action => "#{FEATURE_ID}.adopt_outside", :param => "space", :checked => false,
                                      :label => "Move the Space into the building"),
        "restore_position" => Repair.new(:action => "#{FEATURE_ID}.volumes.restore_position", :param => "volume",
                                         :checked => true, :label => "Restore the Volume's position")
      }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 2, :preflight => PREFLIGHT,
                                            :requires => [ZONES_SECTION],
                                            :result => {
                                              "space_zone_totals" => [Export::Privacy.fields(%w[zone_id] + TOTALS)],
                                              "space_segment_totals" => [
                                                Export::Privacy.fields(%w[building_segment] + TOTALS)
                                              ],
                                              "space_schedule" => [Export::Privacy.fields(SCHEDULE)]
                                            }, :report => method(:report),
                                            :projection => method(:zone_totals)) { |reader| records(reader) }
        feature.query(PREFLIGHT, :description => "Spaces export checks: every finding with where it is and its repair.",
                                 :refuses => [], :params => Shapes::NONE, :result => Export::PREFLIGHT_RESULT,
                                 :examples => [{}]) { |request| preflight(request) }
      end

      # The Spaces schedule: per Zone, the table's columns and the Zone's totals, then the totals per
      # Building-Segment, and one line naming any Space drawn off to the side of its Zone. A Space in a By
      # Program Zone shows "By Program" in its airflow columns.
      def report(result, display_units)
        rows = result.fetch("space_schedule", [])
        return [] if rows.empty?

        headings = COLUMNS.map { |heading, _field, quantity|
          quantity ? unit_heading(heading, quantity, display_units) : heading
        }
        zone_totals = result.fetch("space_zone_totals", []).to_h { |row| [row.fetch("zone_id"), row] }
        html = rows.group_by { |row| [row.fetch("zone_name"), row.fetch("zone_id")] }.map do |(name, zone_id), spaces|
          body = spaces.map { |row|
            COLUMNS.map { |_heading, field, quantity|
              cell(row, field, quantity, display_units)
            }
          }
          body << total_row("Zone total", zone_totals.fetch(zone_id, {}), spaces, display_units)
          Export::ReportHtml.heading(3, name) + Export::ReportHtml.table(headings, body)
        end.join
        by_segment = rows.group_by { |row| row["building_segment"] }
        segments = result.fetch("space_segment_totals", []).map do |row|
          total_row(row.fetch("building_segment"), row, by_segment.fetch(row.fetch("building_segment"), []),
                    display_units)
        end
        unless segments.empty?
          html += Export::ReportHtml.heading(3, "Building-Segments") + Export::ReportHtml.table(headings, segments)
        end
        offset = rows.select { |row| row["offset_from_zone"] }
        unless offset.empty?
          names = offset.map { |row|
            "#{[row['number'], row['name']].reject(&:empty?).join(' ')} (#{row['zone_name']})"
          }
          html += Export::ReportHtml.paragraph("Drawn outside its Zone by more than a wall's thickness and exported " \
                                               "as drawn, so a viewer shows it beside the building: " \
                                               "#{names.join(', ')}.")
        end
        [Export::ReportHtml.section("Spaces", html)]
      end

      def unit_heading(heading, quantity, display_units)
        "#{heading} (#{PhComposer::Units.label(:quantity => quantity, :system => display_units)})"
      end

      def cell(row, field, quantity, display_units)
        value = row[field]
        return value.to_s unless quantity
        return "By Program" if value.nil? && quantity == "airflow"
        return "" if value.nil?

        format("%.2f", PhComposer::Units.to_display(value, :quantity => quantity, :system => display_units))
      end

      # A total row: the reported area and volume totals, and the airflows summed over its Spaces, a dash while
      # any of them is in a By Program Zone.
      def total_row(label, totals, spaces, display_units)
        by_program = spaces.any? { |row| AIRFLOWS.all? { |key| row[key].nil? } }
        COLUMNS.map do |_heading, field, quantity|
          next label if field == "number"
          next cell(totals, field, quantity, display_units) if TOTALS.include?(field) && totals.key?(field)
          next "" unless AIRFLOWS.include?(field) && !spaces.empty?
          next "\u2014" if by_program

          cell({ field => spaces.sum { |row| row[field].to_f } }, field, quantity, display_units)
        end
      end

      def preflight(request)
        read = request.query("#{FEATURE_ID}.all")
        findings = []
        repairs = []
        # A Space in a Zone export leaves out goes with it, and nothing about it is checked.
        exported, zones = Zones::Index.for(request).zones.partition { |zone| Zones::Schema.exported?(zone.record) }
        no_case = zones_with_no_case(request, exported)
        left_out = zones.to_h { |zone| [zone.record.fetch("id"), zone.record.fetch("name")] }
        owners = read.fetch("spaces").to_h do |space|
          [space, left_out_owner(space.dig("zone", "zone_id"), Array(space.dig("reference", "entity_path")), zones)]
        end
        spaces, gone = read.fetch("spaces").partition { |space| owners.fetch(space).nil? }
        rows = spaces.flat_map do |space|
          [space] + space.fetch("volumes").flat_map { |volume| [volume] + volume.fetch("floor_segments") }
        end
        # A Space, Volume or Floor Segment row, or a stray record, carries its reference: it is located, and
        # offers the repair its finding names.
        strays = read.fetch("findings").reject do |finding|
          path = Array(finding.dig("reference", "entity_path"))
          zones.any? { |zone| path.length > zone.path.length && path[0, zone.path.length] == zone.path }
        end
        floorless = floorless_rows(spaces, no_case).to_set
        located = rows.flat_map { |row|
          Array(row["findings"]).map { |finding|
            [finding, row.fetch("reference"), floorless.include?(row.object_id) && FLOORLESS.include?(finding["code"])]
          }
        } + strays.map { |finding| [finding, finding.fetch("reference"), false] }
        located.each do |finding, reference, blocks_metr|
          row = finding_row(finding, reference, reference_id(reference))
          findings << (blocks_metr ? row.merge("blocks" => [METR_EXPORTER]) : row)
          repair = repair_row(finding, reference)
          repairs << repair if repair
        end
        findings.concat(offset_findings(request.scope, zones, Zones::Faces::WallThickness.by_assembly(request),
                                        :index => Zones::Index.for(request), :scan => Occurrences.shared(request)))
        findings.concat(metadata_findings(request))
        findings.concat(left_out_findings(gone.map { |space| owners.fetch(space) }, left_out))
        findings.concat(without_spaces_findings(read.fetch("zones"), no_case.merge(left_out.keys),
                                                gone.map { |space| space.dig("zone", "zone_id") }.compact.tally))
        { "findings" => findings, "repairs" => repairs.uniq { |row| row.fetch("id") } }
      rescue CodedError => error
        { "findings" => [{ "code" => error.code, "section" => SECTION, "object_id" => nil,
                           "message" => error.message, "blocks_export" => true }], "repairs" => [] }
      end

      # The ids of the exported Zones in a Building Segment that is not certified: METr and WUFI-Passive get no case
      # for it, so no floor area of theirs is missing from either file.
      def zones_with_no_case(request, exported)
        ids = exported.group_by { |zone| zone.record.fetch("building_segment_id") }
                      .reject { |segment_id, _zones| Certification::Segment.certified?(request, segment_id) }
        ids.values.flatten.to_set { |zone| zone.record.fetch("id") }
      end

      # The object ids of the Space rows, and their Volume rows, of every Space with no Floor Segment in any
      # Volume: no floor area. A Space in a `no_case` Zone is none of METr's.
      def floorless_rows(spaces, no_case)
        spaces.reject { |space| no_case.include?(space.dig("zone", "zone_id")) }
              .select { |space| space.fetch("volumes").all? { |volume| volume.fetch("floor_segments").empty? } }
              .flat_map { |space| [space.object_id] + space.fetch("volumes").map(&:object_id) }
      end

      # One warning per exported Zone of a certified Building Segment no Space names, from the Spaces read's Zone
      # rows: a copied Zone's rows are read together by id, as its Spaces' membership is. It does not block the
      # HBJSON, which WUFI-Passive opens with no iCFA, net volume or ventilation for the Zone; it blocks the METr
      # exporter, whose file would carry no floor area for it. `skipped` holds the Zones in no certified Building
      # Segment. `gone` counts, by the Zone each names, the Spaces that leave export inside a left-out Zone, which the
      # read's Zone rows still count. The row's Locate frames every occurrence of the Zone by its Faces (zone_locate).
      def without_spaces_findings(zone_rows, skipped, gone = {})
        zone_rows.group_by { |zone| zone.fetch("zone_id") }.filter_map do |zone_id, rows|
          kept = rows.sum { |zone| zone.fetch("space_count") } - gone.fetch(zone_id, 0)
          next if skipped.include?(zone_id) || kept.positive?

          row = { "code" => "space.zone_without_spaces", "section" => SECTION, "object_id" => zone_id,
                  "message" => without_spaces_message(rows.first["name"]), "blocks_export" => false,
                  "blocks" => [METR_EXPORTER] }
          zones = rows.filter_map { |zone| zone["zone_path"] && zone.slice("zone_id", "zone_path") }.first(LOCATE_ZONES)
          zones.empty? ? row : row.merge("locate" => zone_locate(zones))
        end
      end

      # The Zones feature's Faces Locate over every Face of the Zone occurrences `zones` names, every
      # occurrence of a copied Zone included; the Faces are read when the user asks, not by the preflight.
      def zone_locate(zones)
        { "name" => "#{Zones::Faces::PREFIX}.locate", "params" => { "zones" => zones } }
      end

      def without_spaces_message(zone_name)
        "#{Records::Names.titled('Zone', zone_name)} has no Spaces. It exports its geometry, but WUFI-Passive and " \
          "METr give it no iCFA, net volume or ventilation. Add Spaces before calculating."
      end

      # The metadata extraction refuses, read as `records` reads each Space, Volume, Space Floor and Floor
      # Segment: user_data passed through, and the envelopes another contributor claims on each kind. Nothing
      # inside a Zone in no Building Segment is read: it never leaves.
      def metadata_findings(request)
        check = Export::MetadataCheck
        skip = Zones::ExportProjection.left_out_zones(request).map(&:entity)
        carriers = check.record_carriers(request, :skip => skip)
        floors = check.entity_records(carriers, VOLUME_STORE).map { |volume| floor_part(volume) }
        { SPACE_STORE => SPACE_KIND, VOLUME_STORE => VOLUME_KIND, FLOOR_SEGMENT_STORE => FLOOR_SEGMENT_KIND }
          .flat_map do |store, kind|
            check.findings(request, check.entity_records(carriers, store),
                           :section => SECTION, :user_data => true, :target_kind => kind)
          end + check.findings(request, floors, :section => SECTION, :user_data => true)
      end

      # The id of the Zone in no Building Segment, of the occurrences `zones`, that a Space naming Zone `zone_id`
      # at entity path `path` names or sits inside, or nil.
      def left_out_owner(zone_id, path, zones)
        zones.find do |zone|
          zone.record.fetch("id") == zone_id ||
            (path.length > zone.path.length && path[0, zone.path.length] == zone.path)
        end&.record&.fetch("id")
      end

      # One row per left-out Zone counting the Spaces that go with it, from the Zone id of each.
      def left_out_findings(zone_ids, left_out)
        zone_ids.tally.sort.map do |zone_id, count|
          { "code" => "space.zone_left_out", "section" => SECTION, "object_id" => zone_id,
            "message" => left_out_message(left_out.fetch(zone_id), count), "blocks_export" => false }
        end
      end

      def left_out_message(zone_name, count)
        "#{count} #{count == 1 ? 'Space' : 'Spaces'} in #{Records::Names.titled('Zone', zone_name)}, which is in no " \
          "Building Segment, #{count == 1 ? 'is' : 'are'} left out of export with it."
      end

      def finding_row(finding, reference, object_id)
        row = { "code" => finding.fetch("code"), "section" => SECTION, "object_id" => object_id,
                "message" => finding.fetch("message"), "blocks_export" => finding.fetch("blocks_export") }
        reference ? row.merge("locate" => { "name" => "#{FEATURE_ID}.locate",
                                            "params" => { "reference" => reference } }) : row
      end

      # A Space drawn off to the side of its Zone exports as drawn; the preflight says so, without blocking. A
      # Space that names or sits inside one of the left-out Zone occurrences `left_out_zones` does not export.
      # `thicknesses` is each Assembly's, in metres by id, for the wall each Zone allows (Extents). `index` and
      # `scan` are walks of the same Scope the caller already has.
      def offset_findings(scope_or_model, left_out_zones = [], thicknesses = {}, index: nil, scan: nil)
        scope = Scope.coerce(scope_or_model)
        left_out_ids = left_out_zones.to_set { |zone| zone.record.fetch("id") }
        zones = Zones::Occurrences.zones(scope, :index => index)
                                  .reject { |zone| left_out_ids.include?(zone.record.fetch("id")) }
        zones_by_id = zones.group_by { |zone| zone.record.fetch("id") }
                           .transform_values { |candidates| candidates.min_by(&:path) }
        spaces = (scan || Occurrences.scan(scope, :strict => false)).spaces
        space_paths = spaces.to_set(&:path)
        faces_by_path = {}
        spaces.filter_map do |space|
          next if left_out_owner(space.record["zone_id"], space.path, left_out_zones)

          zone = zones_by_id[space.record["zone_id"]]
          next unless zone

          zone_points, wall_m = faces_by_path[zone.path] ||= begin
            faces = own_faces(zone, space_paths, index)
            [faces.flat_map { |face| FaceCapture.call(face.entity, face.transform).loops_m.first },
             Zones::Faces::WallThickness.of_faces(faces, thicknesses)]
          end
          space_points = space.volumes.flat_map(&:segments).flat_map do |segment|
            FaceCapture.call(segment.entity, segment.transform).loops_m.first
          end
          next unless Extents.outside?(space_points, zone_points, wall_m)

          finding_row({ "code" => "space.offset_from_zone", "blocks_export" => false,
                        "message" => "#{label(space.record)} is drawn outside its Zone by more than a wall's " \
                                     "thickness. It exports as drawn; a viewer shows it beside the building." },
                      space.reference, space.record.fetch("id"))
        end
      end

      # The Zone's own Faces: none inside a Space, should one be put in a Zone Group natively.
      def own_faces(zone, space_paths, index)
        Zones::Occurrences.faces(zone, :index => index).reject do |face|
          full = zone.path + face.path
          (1..full.length).any? { |length| space_paths.include?(full[0, length]) }
        end
      end

      def label(record)
        text = [record["number"], record["name"]].map(&:to_s).reject(&:empty?).join(" ")
        text.empty? ? "A Space" : "Space #{text}"
      end

      def reference_id(reference)
        reference.values_at("space_id", "volume_id", "floor_segment_id").compact.first
      end

      def repair_row(finding, reference)
        repair = REPAIRS[finding["repair"]]
        return unless repair && reference

        { "id" => "#{repair.action}:#{reference.fetch('entity_path').join('/')}", "label" => repair.label,
          "checked" => repair.checked, "action" => repair.action, "params" => { repair.param => reference } }
      end

      def records(reader)
        snapshot = reader.snapshot
        # What sits inside a Zone in no Building Segment leaves with it, before anything about it is checked.
        kept = lambda do |dictionary, kind|
          snapshot.records(dictionary, :kind => kind)
                  .reject { |entry, _record| Zones::ExportProjection.left_out?(reader, entry.path) }
        end
        note_left_out(reader)
        spaces = unique!(kept.call(SPACE_STORE.dictionary, "group"), "Space")
        volumes = unique!(kept.call(VOLUME_STORE.dictionary, "group"), "Volume")
        segments = unique!(kept.call(FLOOR_SEGMENT_STORE.dictionary, "face"), "Floor Segment")
        structure!(spaces, volumes, segments)
        # Each Volume and Floor Segment filed under the path of the container it sits directly in, and each
        # Zone's own-Face extents, once per export: per Space, a lookup and not a pass over the snapshot.
        volumes_in = volumes.group_by { |volume, _| volume.path[0...-1] }
        segments_in = segments.group_by { |segment, _| segment.path[0...-1] }
        space_paths = spaces.to_h { |space, _| [space.path, true] }
        zone_bounds = {}
        walls = reader.section(ZONES_SECTION).to_h { |row| [row.fetch("zone_path"), row["wall_thickness_m"]] }
        # Every Space record, left out or not, as the reads take the mode, so the table and the export agree.
        modes = Metrics.zone_modes(snapshot.records(SPACE_STORE.dictionary, :kind => "group").map(&:last))
        left_out = Hash.new { |hash, key| hash[key] = [] }
        rows = spaces.filter_map do |entry, record|
          zone = hosting_zone(reader, record)
          # A Space in a Zone in no Building Segment leaves with its Zone: not at all.
          unless Zones::Schema.exported?(zone.last)
            left_out[zone.last] << record
            next
          end

          Spaces.validate!(SPACE, record)
          own = volumes_in.fetch(entry.path, [])
          exported = reader.entity_record(record, :fields => %w[name number] + AIRFLOWS, :target_kind => SPACE_KIND,
                                                  :path => entry.path, :user_data => true)
          bounds = zone_bounds.fetch(zone.first.path) do
            zone_bounds[zone.first.path] = Extents.bounds(own_face_points(reader, zone.first, space_paths))
          end
          exported.merge("zone_id" => zone.last.fetch("id"), "airflow_mode" => modes.fetch(record["zone_id"]),
                         "offset_from_zone" => Extents.outside_bounds?(floor_points(own, segments_in), bounds,
                                                                       walls[zone.first.path]),
                         "volumes" => own.map { |volume| volume_record(reader, volume, segments_in) }
                                         .sort_by { |row| row.fetch("id") })
        end
        left_out.each do |zone, records|
          reader.note("space.zone_left_out", zone.fetch("id"), left_out_message(zone.fetch("name"), records.length))
        end
        rows.sort_by { |row| row.fetch("id") }
      end

      # The section's registered projection, for a contributor that needs each exported Zone's Spaces
      # (`reader.section(SECTION)`): one row per exported Zone that holds a Space, in Zone id order, with how many
      # Spaces name it (`space_count`), their `airflow_mode` (`Metrics.zone_modes`) and the sums of its
      # Volumes' floor area, weighted floor area (iCFA) and net volume as the metrics measure them (net volume is net
      # floor area times average clear ceiling height), which is what honeybee-ph and PHX read back; zero for a Zone
      # whose Spaces hold no Volume. What sits in a Zone in no Building Segment is left out with it, and a Volume with
      # no height counts no volume here: the section's records refuse it. `spaces` lists each Space occurrence it
      # holds, `{ id, path, name, number, weighted_area_m2 }` in path order, for a feature that claims a Space payload
      # and works per Space (the Programs export's multifamily loads).
      def zone_totals(reader)
        snapshot = reader.snapshot
        kept = lambda do |dictionary, kind|
          snapshot.records(dictionary, :kind => kind)
                  .reject { |entry, _record| Zones::ExportProjection.left_out?(reader, entry.path) }
        end
        # A Space beside its Zone, naming one in no Building Segment, leaves with it before anything in it is
        # measured, as the records leave it out.
        exported = Hash.new do |hash, zone_id|
          found = Zones::ExportProjection.zone_entry(reader, zone_id)
          hash[zone_id] = found ? Zones::Schema.exported?(found.last) : false
        end
        spaces = kept.call(SPACE_STORE.dictionary, "group").to_h { |entry, record| [entry.path, record] }
                     .select { |_path, record| record["zone_id"] && exported[record["zone_id"]] }
        segments_in = kept.call(FLOOR_SEGMENT_STORE.dictionary, "face").group_by { |entry, _| entry.path[0...-1] }
        totals = Hash.new { |hash, key| hash[key] = TOTALS.to_h { |total| [total, 0.0] } }
        weighted = Hash.new(0.0)
        kept.call(VOLUME_STORE.dictionary, "group").each do |entry, record|
          space_path = entry.path[0...-1]
          zone_id = spaces[space_path]&.fetch("zone_id", nil)
          next unless zone_id

          metrics = segments_in.fetch(entry.path, []).map do |segment, segment_record|
            Metrics.segment(segment.geometry.loops_m, segment.geometry.normal, segment_record)
          end
          volume = Metrics.volume(record, metrics)
          TOTALS.each { |total| totals[zone_id][total] += volume.fetch(total) || 0.0 }
          weighted[space_path] += volume.fetch("weighted_area_m2") || 0.0
        end
        # Space occurrences per Zone id: a Zone copied but not yet made independent counts its Spaces once a copy.
        counts = spaces.values.map { |record| record["zone_id"] }.tally
        modes = Metrics.zone_modes(spaces.values)
        held = spaces.sort_by { |path, _record| path }.group_by { |_path, record| record["zone_id"] }
        (counts.keys | totals.keys).sort.map do |zone_id|
          { "zone_id" => zone_id, "space_count" => counts.fetch(zone_id, 0),
            "airflow_mode" => modes[zone_id],
            "spaces" => held.fetch(zone_id, []).map do |path, record|
              { "id" => record.fetch("id"), "path" => path, "name" => record["name"], "number" => record["number"],
                "weighted_area_m2" => weighted[path] }
            end }.merge(totals[zone_id])
        end
      end

      # One note per Zone in no Building Segment counting the Spaces inside it that leave with it.
      def note_left_out(reader)
        gone = reader.snapshot.records(SPACE_STORE.dictionary, :kind => "group").filter_map do |entry, _record|
          next unless Zones::ExportProjection.left_out?(reader, entry.path)

          Zones::ExportProjection.enclosing_zones(reader, entry.path).first&.last
        end
        gone.group_by { |zone| zone.fetch("id") }.sort.each do |zone_id, rows|
          reader.note("space.zone_left_out", zone_id, left_out_message(rows.first.fetch("name"), rows.length))
        end
      end

      # The outer-loop points of the Floor Segments in these Volumes.
      def floor_points(volumes, segments_in)
        volumes.flat_map do |volume, _|
          segments_in.fetch(volume.path, []).flat_map { |segment, _| segment.geometry.loops_m.first }
        end
      end

      # The snapshot Zone the record names. Blocked when it names none, or one that is gone.
      def hosting_zone(reader, record)
        zone_id = record["zone_id"]
        raise Export::Blocked.new("space.outside_zone", "Space #{record.fetch('id')} is in no Zone.") unless zone_id

        found = Zones::ExportProjection.zone_entry(reader, zone_id)
        return found if found

        raise Export::Blocked.new("space.zone_missing",
                                  "Space #{record.fetch('id')} names a Zone that is no longer in the Model.")
      end

      # The outer-loop points of the Zone's own Faces, those inside no Space: the extents the preflight's offset
      # rule measures a Space's Floor Segments against, from the snapshot.
      def own_face_points(reader, zone_entry, space_paths)
        own = Zones::ExportProjection.zone_faces(reader, zone_entry).reject do |face|
          (1...face.path.length).any? { |length| space_paths.key?(face.path[0, length]) }
        end
        own.flat_map { |face| face.geometry.loops_m.first }
      end

      def volume_record(reader, (entry, record), segments_in)
        Spaces.validate!(VOLUME, record)
        height = record["avg_ceiling_height_m"]
        unless height
          raise Export::Blocked.new("space.height_missing", "Volume #{record.fetch('id')} has no average clear " \
                                                            "ceiling height.")
        end

        # An empty Volume is a warning, not a block: it leaves with no Floor Segment and no prism.
        own = segments_in.fetch(entry.path, [])
        rows = own.map { |segment| segment_record(reader, segment) }.sort_by { |row| row.fetch("id") }
        prisms = Prism.call(own.map { |segment, _| segment.geometry.loops_m }, height)
        floor = reader.entity_record(floor_part(record), :fields => [], :user_data => true)
        reader.entity_record(record, :fields => %w[display_name avg_ceiling_height_m floor_id],
                                     :target_kind => VOLUME_KIND, :path => entry.path, :user_data => true)
              .merge(floor.key?("user_data") ? { "floor_user_data" => floor.fetch("user_data") } : {})
              .merge("floor_segments" => rows, "geometry" => prisms.flat_map(&:polygons))
      end

      # A Volume's Space Floor as the part its map belongs to: it leaves on the honeybee-ph SpaceFloor, never on
      # the Volume, under the same reserved-key rule.
      def floor_part(volume)
        { "id" => volume["floor_id"], "user_data" => volume.fetch("floor_user_data", {}) }
      end

      def segment_record(reader, (entry, record))
        Spaces.validate!(FLOOR_SEGMENT, record)
        reader.entity_record(record, :fields => %w[display_name weighting_factor net_area_factor],
                                     :target_kind => FLOOR_SEGMENT_KIND, :path => entry.path, :user_data => true)
              .merge("loops_m" => projected(entry.geometry.loops_m))
      end

      # Every loop at the outer loop's mean height: the plan the metrics measure.
      def projected(loops_m)
        z = loops_m.first.sum { |point| point[2] } / loops_m.first.length
        loops_m.map { |loop| loop.map { |x, y, _z| [x, y, z] } }
      end

      # A copied identity is two occurrences with one id, which one record cannot stand for.
      def unique!(entries, label)
        repeated = entries.group_by { |_entry, record| record["id"] }.select { |_id, rows| rows.length > 1 }.keys
        unless repeated.empty?
          message = "A #{label} id is carried by a copy: #{repeated.sort.join(', ')}. Make the copy independent."
          raise Export::Blocked.new("space.duplicate_identity", message)
        end

        entries
      end

      # A Volume sits directly in a Space, a Floor Segment directly in a Volume, and no Space inside another.
      def structure!(spaces, volumes, segments)
        space_paths = spaces.to_h { |entry, _| [entry.path, true] }
        nested = space_paths.keys.any? do |inner|
          (1...inner.length).any? { |length| space_paths.key?(inner[0, length]) }
        end
        raise Export::Blocked.new("space.nested", "A Space is inside another Space.") if nested

        unless volumes.all? { |entry, _| space_paths.key?(entry.path[0...-1]) }
          raise Export::Blocked.new("space.volume_nested", "A Volume is not directly inside a Space.")
        end

        volume_paths = volumes.to_h { |entry, _| [entry.path, true] }
        return if segments.all? { |entry, _| volume_paths.key?(entry.path[0...-1]) }

        raise Export::Blocked.new("space.segment_misplaced", "A Floor Segment is not directly inside a Volume.")
      end
    end
  end
end
