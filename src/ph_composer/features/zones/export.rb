# frozen_string_literal: true

module PhComposer
  module Zones
    module ExportProjection
      SECTION = "ph_composer.zones.export.zones"
      # The Assemblies section whose definitions name the constructions this report counts.
      CONSTRUCTIONS = "ph_composer.assemblies.export.constructions"
      # The option kinds a Zone names, and what the section exports of each choice.
      CHOICE_KINDS = [Options::SEGMENTS, Options::LEVELS].freeze
      CHOICE_FIELDS = %w[name colour export_identifier].freeze
      NO_SEGMENT = "Put at least one Zone in a Building Segment before exporting: Zones in no Building Segment " \
                   "are left out."

      module_function

      def install(feature)
        feature.export_contributor(
          SECTION, :section_version => 2,
                   :preflight => "#{FEATURE_ID}.export_preflight",
                   # What the Zone translation writes on each Room (python/ph_composer_translation/model_sections.py).
                   :user_data_keys => %w[ph_composer.level ph_composer.building_segment],
                   :result => {
                     "construction_usage" => [Export::Privacy.fields(%w[assembly_id face_count gross_area_m2])],
                     "shared_segment_boundaries" => [Export::Privacy.fields(
                       %w[segment_a_export_identifier segment_b_export_identifier face_count gross_area_m2]
                     )],
                     "segment_shading" => [Export::Privacy.fields(
                       %w[export_identifier name shade_component_name face_count gross_area_m2]
                     )]
                   },
                   :requires => [CONSTRUCTIONS], :report => method(:report), :projection => method(:occurrences)
        ) { |reader| records(reader) }
        feature.query("#{FEATURE_ID}.export_preflight", :description => "All-Zone export checks and adjacency repair.",
                                                        :refuses => (Options::Registration::REFUSALS +
                                                                     %w[geometry.invalid]).uniq,
                                                        :params => Shapes::NONE, :result => Export::PREFLIGHT_RESULT,
                                                        :examples => [{}]) { |request| preflight(request) }
      end

      def preflight(request)
        scope = request.scope
        index = Index.for(request)
        zones = index.zones
        findings = []
        if zones.empty?
          findings << { "code" => "zone.none", "section" => SECTION, "object_id" => nil,
                        "message" => "Make at least one Zone before exporting.", "blocks_export" => true }
        elsif zones.none? { |zone| Schema.exported?(zone.record) }
          findings << { "code" => "zone.no_segment", "section" => SECTION, "object_id" => nil,
                        "message" => NO_SEGMENT, "blocks_export" => true }
        end
        valid_exported = []
        zones.each do |zone|
          begin
            Schema.validate!(zone.record)
            # A Zone in no Building Segment leaves export; only whether its record reads is checked.
            next unless Schema.exported?(zone.record)

            check_choices!(request, zone.record)
            resolved = Occurrences.resolve_zone(scope, zone.reference, :index => index)
            Occurrences.exportable_zone!(resolved)
            valid_exported << resolved
          rescue CodedError => error
            findings << { "code" => error.code, "section" => SECTION, "object_id" => zone.record["id"],
                          "message" => error.message, "blocks_export" => true }
          end
        end
        has_exported = zones.any? { |zone| Schema.exported?(zone.record) }
        findings.concat(structural_findings(scope, index))
        findings.concat(open_zone_findings(valid_exported, index))
        findings.concat(unpaired_zone_findings(zones, valid_exported, index))
        exploded_findings, restore_repairs = exploded_zone_results(request, scope, index,
                                                                   :can_offer_restore => has_exported)
        findings.concat(exploded_findings)
        findings.concat(metadata_findings(request, zones.select { |zone| Schema.exported?(zone.record) }))
        findings.concat(left_out_findings(request, zones, index))
        solve = zones.empty? ? [] : [solve_repair(zones, :exploded => !exploded_findings.empty?)]
        { "findings" => findings, "repairs" => restore_repairs + solve }
      end

      def structural_findings(scope, index)
        Occurrences.component_findings(scope, :index => index).map do |finding|
          { "code" => finding.fetch("code"), "section" => SECTION,
            "object_id" => finding.dig("reference", "zone_id"), "message" => finding.fetch("message"),
            "blocks_export" => true }
        end + Occurrences.ownership_findings(scope, :index => index).map do |finding|
          { "code" => finding.fetch("code"), "section" => SECTION,
            "object_id" => finding.dig("reference", "zone_id"), "message" => finding.fetch("message"),
            "blocks_export" => false }
        end
      end

      # An exported Zone whose written Faces do not close as one solid within 1 cm (EnclosedVolume):
      # non-blocking for HBJSON/METr/WUFI, naming the Zone and locating its Faces when it has any.
      def open_zone_findings(zones, index)
        zones.filter_map do |zone|
          next unless index.zone_volume_m3(zone).nil?

          finding = { "code" => "zone.not_closed", "section" => SECTION, "object_id" => zone.record.fetch("id"),
                      "message" => open_zone_message(zone.record.fetch("name")), "blocks_export" => false }
          unless Occurrences.faces(zone, :index => index).empty?
            finding["locate"] = { "name" => "#{Faces::PREFIX}.locate", "params" => { "zones" => [zone.reference] } }
          end
          finding
        rescue CodedError => error
          { "code" => error.code, "section" => SECTION, "object_id" => zone.record.fetch("id"),
            "message" => error.message, "blocks_export" => true }
        end
      end

      def open_zone_message(name)
        "#{safe_zone_label(name)} does not close as one solid, so its volume is unknown. #{EnclosedVolume::ONE_SOLID}."
      end

      # Two exported Zones with touching Faces that Solve would pair now, excluding Faces the user
      # explicitly classified as Adiabatic or AttachedZone: non-blocking, naming both Zones and
      # locating their Faces alongside the solve_all repair.
      def unpaired_zone_findings(all_zones, exported_zones, index)
        Adjacency::Unpaired.zone_pairs(all_zones, exported_zones, index).map do |first, second|
          { "code" => "adjacency.unpaired", "section" => SECTION,
            "object_id" => "#{first.record.fetch('id')}-#{second.record.fetch('id')}",
            "message" => unpaired_zone_message(first.record.fetch("name"), second.record.fetch("name")),
            "blocks_export" => false,
            "locate" => { "name" => "#{Faces::PREFIX}.locate",
                          "params" => { "zones" => [first.reference, second.reference] } } }
        end
      end

      def unpaired_zone_message(first_name, second_name)
        first = safe_zone_label(first_name)
        second = safe_zone_label(second_name, :lowercase => true)
        "#{first} and #{second} touch without a Surface pair. Run Solve adjacencies to pair their shared Faces, " \
          "or classify them as To neighbour (Adiabatic) or Attached zone and clear Re-solve adjacencies before " \
          "export if they should stay separate."
      end

      def safe_zone_label(name, lowercase: false)
        return lowercase ? "a Zone" : "A Zone" if Diagnostics.absolute_path?(name.to_s.strip)

        Records::Names.titled("Zone", name)
      end

      EXPLODED_REFUSALS = {
        "mixed_context" => "its Faces sit in different edit contexts",
        "stamps_conflict" => "its Faces carry conflicting stamps",
        "shared_edge" => "its Faces share an Edge with unstamped geometry"
      }.freeze

      # An exploded Zone whose stamped Faces remain outside any live Zone (Repair.orphans): non-blocking
      # warning per orphaned Zone id, plus an unchecked Restore Zone repair when restore can run cleanly
      # and export is not already blocked by having no exported Zone.
      def exploded_zone_results(request, scope, index, can_offer_restore: true)
        offers = Repair.orphans(scope, :index => index).sort_by { |offer| offer.fetch("zone_id") }
        children = ChildLookup.new
        rows = offers.map do |offer|
          [offer, exploded_zone_summary(offer), exploded_refusal_reason(request, offer, children)]
        end
        restorable_counts = rows.filter_map { |_offer, summary, reason| summary unless reason }.tally
        findings = []
        repairs = []
        rows.each do |offer, summary, reason|
          zone_id = offer.fetch("zone_id")
          findings << { "code" => "zone.exploded", "section" => SECTION, "object_id" => zone_id,
                        "message" => exploded_zone_message(summary, reason, :can_offer_restore => can_offer_restore),
                        "blocks_export" => false }
          next if reason || !can_offer_restore

          repairs << { "id" => "#{FEATURE_ID}.restore.#{zone_id}",
                       "label" => restore_repair_label(summary, zone_id,
                                                       :duplicate => restorable_counts.fetch(summary) > 1),
                       "checked" => false, "action" => "#{FEATURE_ID}.restore",
                       "params" => { "parent_path" => offer.fetch("parent_path"), "zone_id" => zone_id } }
        end
        [findings, repairs]
      end

      def exploded_refusal_reason(request, offer, children)
        refusal = offer.fetch("refusal")
        return EXPLODED_REFUSALS.fetch(refusal, refusal) if refusal
        if Options::Adoption.needs_adoption?(request.engine, offer.fetch("choice_record"))
          return "its copied Building-Segment or Level choices must be adopted first"
        end

        parent_path = offer.fetch("parent_path")
        parent_entities = Repair.path_entities(request.model, parent_path, :children => children)
        parent_issue = exploded_parent_refusal(request.model, parent_path, parent_entities)
        return parent_issue if parent_issue

        members = parent_entities.empty? ? OccurrencePath.root_entities(request.model) : parent_entities.last.entities
        entities = offer.fetch("entity_ids").map { |id| Occurrences.unique_entity(members, id, :children => children) }
        if Records::EntityStore.claimed?(entities + parent_entities) || Records::EntityStore.claimed_within?(entities)
          return "some of its Faces belong to another PH-Composer feature"
        end

        nil
      rescue CodedError => error
        error.message
      end

      def exploded_parent_refusal(model, parent_path, parent_entities)
        if parent_entities.any? { |entity| entity.respond_to?(:locked?) && entity.locked? }
          return "its parent Group is locked"
        end
        if parent_entities.any? { |entity| Occurrences.shared_storage?(entity) }
          return "its parent Group shares its contents with a copy"
        end
        return nil if parent_path == Occurrences.active_path(model)

        edit_context_refusal(parent_path, parent_entities)
      end

      def edit_context_refusal(parent_path, parent_entities)
        if parent_path.empty?
          return "its Faces sit at the Model root while another edit context is open (close the open Group first)"
        end

        parent = parent_entities.last
        name = safe_option_name(parent.respond_to?(:name) ? parent.name : nil)
        if name
          "its parent Group \"#{name}\" is not open for editing (open it first)"
        else
          "its parent Group is not open for editing (open that Group first)"
        end
      end

      def exploded_zone_summary(offer)
        count = offer.fetch("member_count")
        parts = ["#{count} #{count == 1 ? 'Face' : 'Faces'}"]
        segment = safe_option_name(offer["building_segment"])
        level = safe_option_name(offer["level"])
        parts << "Building Segment #{segment}" if segment
        parts << "Level #{level}" if level
        parts.join(", ")
      end

      def safe_option_name(name)
        text = name.to_s.strip
        return nil if text.empty? || Diagnostics.absolute_path?(text)

        OccurrencePath.bounded_names("name" => text).fetch("name")
      end

      def exploded_zone_message(summary, reason, can_offer_restore: true)
        if reason
          "An exploded Zone (#{summary}) has stamped Faces left outside any Zone. Restore Zone cannot regroup " \
            "it automatically because #{reason}; use Undo or regroup the Faces manually."
        elsif !can_offer_restore
          "An exploded Zone (#{summary}) has stamped Faces left outside any Zone. Use Undo, regroup the Faces " \
            "with Make Zone, or invoke #{FEATURE_ID}.restore (recovers the Zone id, Building-Segment and Level only)."
        else
          "An exploded Zone (#{summary}) has stamped Faces left outside any Zone. Use Undo, or run Restore Zone " \
            "before export to regroup it (recovers the Zone id, Building-Segment and Level only)."
        end
      end

      def restore_repair_label(summary, zone_id, duplicate: false)
        prefix = duplicate ? "Restore exploded Zone #{zone_id}" : "Restore exploded Zone"
        "#{prefix} (#{summary}; recovers id, Building-Segment and Level only)"
      end

      # Re-solving every Zone before export. Solve pairs coincident Faces whatever their boundary, so while a Zone
      # is in no Building Segment it would pair again the Faces made its Attached zone, which then refuse, and
      # while an exploded Zone exists a paired counterpart refuses unresolved: the repair is offered unchecked,
      # and says so.
      def solve_repair(zones, exploded: false)
        left_out = zones.any? { |zone| !Schema.exported?(zone.record) }
        reasons = []
        if left_out
          reasons << "this pairs again the Faces made the Attached zone of a Zone in no Building Segment"
        end
        if exploded
          reasons << "an exploded Zone is present; restore it first or clear any unresolved Surface pair"
        end
        label = if reasons.empty?
                  "Re-solve adjacencies before export"
                else
                  "Re-solve adjacencies before export (#{reasons.join('; ')})"
                end
        { "id" => "#{FEATURE_ID}.solve_all", "label" => label, "checked" => reasons.empty?,
          "action" => "#{FEATURE_ID}.solve_adjacency", "params" => { "zones" => zones.map(&:reference) } }
      end

      # A Zone's options as export needs them: adopted in this Model, and each named option present.
      # A Zone in no Building Segment names none, so it passes.
      def check_choices!(request, record)
        if Options::Adoption.needs_adoption?(request.engine, record)
          Options.refuse("zone.options_adoption_required", "Adopt copied choices before export")
        end
        Options.resolve(request.engine, record)
      end

      # What export leaves out, read live: one row naming the Zones in no Building Segment and counting their
      # Faces, and one row per Building Segment no exported Zone names. Neither blocks. Features with records
      # inside a Zone count their own in their preflights, as their sections leave them out.
      def left_out_findings(request, zones, index)
        left_out = zones.reject { |zone| Schema.exported?(zone.record) }
        findings = []
        unless left_out.empty?
          counts = left_out.map { |zone| [zone.record.fetch("name"), Occurrences.faces(zone, :index => index).length] }
          findings << { "code" => "zone.left_out", "section" => SECTION, "object_id" => nil,
                        "message" => left_out_message(counts), "blocks_export" => false }
        end
        named = zones.map { |zone| zone.record["building_segment_id"] }
        findings + empty_segments(live_segments(request.engine), named).map do |id, record|
          { "code" => "zone.segment_empty", "section" => SECTION, "object_id" => id,
            "message" => empty_segment_message(record), "blocks_export" => false }
        end
      end

      # The version's Building Segments by id, as stored; one that cannot be read is left to its own findings.
      def live_segments(engine)
        engine.ids(Options::SEGMENTS.id).to_h do |id|
          [id, engine.raw_read(Options::SEGMENTS.id, id)]
        rescue JSON::ParserError
          [id, nil]
        end
      end

      # The valid Building Segments, by id, that no Zone names, in id order: export leaves each out.
      def empty_segments(choices, named)
        choices.sort.select do |id, record|
          record.is_a?(Hash) && Options::SEGMENTS.problems(record).empty? && !named.include?(id)
        end
      end

      def left_out_message(counts)
        listed = counts.map { |name, faces| "#{name} (#{faces} #{faces == 1 ? 'Face' : 'Faces'})" }.join(", ")
        if counts.length == 1
          "This Zone is in no Building Segment and left out of export with its Faces and everything inside it: " \
            "#{listed}."
        else
          "These Zones are in no Building Segment and left out of export with their Faces and everything inside " \
            "them: #{listed}."
        end
      end

      def empty_segment_message(record)
        "Building Segment #{record.fetch('name')} holds no Zone, so export leaves it out."
      end

      # The metadata extraction refuses, read as `records` reads it: each exported Zone with its user_data passed
      # through, and alone every valid Building-Segment and Level choice, named by a Zone or not, with the
      # settings another feature's export claims on its kind.
      def metadata_findings(request, zones)
        check = Export::MetadataCheck
        check.findings(request, zones.map(&:record), :section => SECTION, :user_data => true,
                                                     :target_kind => REFERENCE_KIND) +
          CHOICE_KINDS.flat_map do |kind|
            check.findings(request, check.definitions(request, kind.id), :section => SECTION, :target_kind => kind.id)
          end
      end

      # Gross area per Assembly over the emitted Faces. Window net areas are the Windows report's.
      def report(result, display_units)
        usage = result.fetch("construction_usage", [])
        return [] if usage.empty?

        names = result.section(CONSTRUCTIONS).fetch("construction_definitions", []).to_h do |row|
          [row.fetch("assembly_id"), row.fetch("name")]
        end
        rows = usage.map do |row|
          area = Units.to_display(row.fetch("gross_area_m2"), :quantity => "area", :system => display_units)
          [names.fetch(row.fetch("assembly_id"), row.fetch("assembly_id")), row.fetch("face_count"),
           format("%.2f", area)]
        end
        heading = "Gross area (#{Units.label(:quantity => 'area', :system => display_units)})"
        table = Export::ReportHtml.table(["Assembly", "Faces", heading], rows)
        [Export::ReportHtml.section("Construction usage", table)]
      end

      # The live Zone occurrences in no Building Segment, which export leaves out with everything inside them. A
      # contributor's preflight passes their entities as `skip` to Export::MetadataCheck.record_carriers, and what
      # that answers to entity_records.
      def left_out_zones(request)
        Index.for(request).zones.reject { |zone| Schema.exported?(zone.record) }
      end

      # Whether the snapshot path `path` is inside a Zone in no Building Segment, so it leaves export with its
      # Zone: a contributor drops such entries before it validates or reads them.
      def left_out?(reader, path)
        left_out = reader.projection(:zone_left_out_paths) do
          zone_occurrences(reader).reject { |_entry, record| Schema.exported?(record) }.map { |entry, _| entry.path }
        end
        left_out.any? { |zone_path| path.length > zone_path.length && path[0, zone_path.length] == zone_path }
      end

      # Whether a container with these detached dictionaries holds a Zone record: the `keep` of a partial
      # snapshot (Export::GeometrySnapshot.capture) that a reader of this section and the Faces section's
      # projection takes when it needs only what is inside Zones. It holds every Zone, in a Building Segment or
      # not, with everything inside it, so the two projections answer for each exported Zone as they do on the
      # whole snapshot.
      def zone_container?(dictionaries)
        ZONE_STORE.carried_by?(dictionaries)
      end

      # Every Zone occurrence in the snapshot as [entry, record], in snapshot order, read once per export and
      # shared by every lookup below. Every caller gets the same pairs: read them, never change them.
      def zone_occurrences(reader)
        reader.projection(:zone_occurrences) { reader.snapshot.records(ZONE_DICTIONARY, :kind => "group") }
      end

      # The Zone occurrences strictly above the snapshot path `path`, outermost first. They are indexed by
      # path once per export, so a lookup reads only the path's own prefixes and never rescans the snapshot.
      def enclosing_zones(reader, path)
        by_path = reader.projection(:zone_occurrences_by_path) do
          zone_occurrences(reader).group_by { |zone_entry, _record| zone_entry.path }
        end
        (1...path.length).flat_map { |length| by_path.fetch(path[0, length], []) }
      end

      # The one Zone occurrence holding the snapshot path `path`, as [entry, record], or nil. Two means a
      # Zone nested in a Zone, which export refuses.
      def zone_owner(reader, path)
        matches = enclosing_zones(reader, path)
        raise Export::Blocked.new("face.wrong_zone", "A Face is contained by more than one Zone.") if matches.length > 1

        matches.first
      end

      # The snapshot Zone a record id names, as [entry, record]; the first in path order for a repeated
      # one, which carries its own finding. Nil when no occurrence holds the id.
      def zone_entry(reader, zone_id)
        by_id = reader.projection(:zone_occurrence_by_id) do
          zone_occurrences(reader).group_by { |_entry, record| record["id"] }
                                  .transform_values { |pairs| pairs.min_by { |entry, _record| entry.path } }
        end
        by_id[zone_id]
      end

      # The snapshot Faces a Zone occurrence owns, at any depth, in snapshot order. One pass files each Face
      # under every Zone above it, so a Face in a Zone nested in a Zone is in both, as each Zone holds it. A Face
      # that has left a Zone's envelope is not that Zone's (`envelope_excluded?`).
      def zone_faces(reader, zone_entry)
        by_zone_path = reader.projection(:zone_faces_by_zone_path) do
          reader.snapshot.entries.each_with_object({}) do |entry, faces|
            next unless entry.kind == "face"

            enclosing_zones(reader, entry.path).map { |zone, _record| zone.path }.uniq.each do |zone_path|
              (faces[zone_path] ||= []) << entry unless envelope_excluded?(reader, entry, zone_path)
            end
          end
        end
        by_zone_path.fetch(zone_entry.path, [])
      end

      # Whether the snapshot Face `entry` has left the envelope of the Zone at `zone_path`: the live rule
      # (Occurrences.envelope_excluded?) over the snapshot entries from inside that Zone down to the Face.
      def envelope_excluded?(reader, entry, zone_path)
        by_path = reader.projection(:zones_entries_by_path) { reader.snapshot.entries.group_by(&:path) }
        inside = ((zone_path.length + 1)..entry.path.length).flat_map do |length|
          by_path.fetch(entry.path[0, length], [])
        end
        return false unless Records::EntityStore.envelope_excluded_entries?(inside)

        !Faces::FACE_STORE.carried_by?(entry.dictionaries) || Records::EntityStore.envelope_excluded_entries?([entry])
      end

      # Whether the snapshot Face `entry` is inside a Zone and has left the envelope of the innermost one, the
      # Zone a live read places it in. A Face outside every Zone is not excluded: it has no envelope to leave.
      def outside_envelope?(reader, entry)
        zone = enclosing_zones(reader, entry.path).last
        !zone.nil? && envelope_excluded?(reader, entry, zone.first.path)
      end

      # The section's registered projection, for a contributor that places its own snapshot entries in a Zone
      # (`reader.section(SECTION)`): one row per Zone occurrence with its id, path, name, Building-Segment
      # name and whether export includes it, as zones.containment names them live. A Zone that names a Building
      # Segment record also carries its id and export identifier, which the HBJSON BldgSegment takes as its
      # identifier. A Zone in no Building Segment keeps its row with `exported` false:
      # the section leaves it out, and a contributor leaves out what it holds, yet still knows the container is
      # a Zone. `wall_thickness_m` is its thickest Wall Assembly's (Faces::WallThickness), nil when none is
      # known. It writes no finding; the section contract validates the same records and refuses a choice it
      # cannot export.
      def occurrences(reader)
        segments = option_choices(reader).fetch(Options::SEGMENTS.id)
        thicknesses = reader.section(CONSTRUCTIONS).transform_values { |row| row.fetch("thickness_m") }
        zone_occurrences(reader).map do |entry, record|
          faces = zone_faces(reader, entry).map { |face| face.record(Faces::FACE_DICTIONARY) }
          record = Names.project(record, entry.native_name)
          segment = segments[record["building_segment_id"]]
          { "zone_id" => record.fetch("id"), "zone_path" => entry.path, "name" => record.fetch("name"),
            "building_segment" => segment&.fetch("name"),
            "building_segment_id" => segment && record["building_segment_id"],
            "building_segment_export_identifier" => segment&.[]("export_identifier"),
            "exported" => Schema.exported?(record),
            "wall_thickness_m" => Faces::WallThickness.thickest(faces, thicknesses) }
        end
      end

      # The version's Building-Segment and Level options by kind id, read once per export.
      def option_choices(reader)
        reader.projection(:zone_option_definitions) do
          CHOICE_KINDS.to_h do |kind|
            dictionary = reader.snapshot.dictionaries_for(kind).fetch(kind.store.dictionary, {})
            [kind.id, dictionary.to_h { |id, text| [id, JSON.parse(text)] }]
          end
        end
      end

      # Every valid Building-Segment and Level choice as the section exports it, by kind id and id. Each passes
      # the metadata boundary once, whether a Zone names it or not, so an unused option's map is reported as
      # omitted as a used one's is, and settings another feature's export claims on the kind (`entity_projections`
      # on the Building Segment kind) are checked rather than left out. An invalid choice is left out, and
      # refuses only when a Zone names it.
      def exported_choices(reader)
        choices = option_choices(reader)
        CHOICE_KINDS.to_h do |kind|
          valid = choices.fetch(kind.id).sort.select { |_id, record| kind.problems(record).empty? }
          [kind.id, valid.to_h do |id, record|
            [id, reader.entity_record(record, :fields => CHOICE_FIELDS, :target_kind => kind.id)]
          end]
        end
      end

      # Hands each exported Building Segment's claimed settings to their claimants, once per Segment in id order:
      # only a Segment an exported Zone names becomes an HBJSON BldgSegment, so an empty one's settings stay home.
      # An invalid Segment is not among `choices`; the Zone naming it refuses below.
      def capture_segment_settings(reader, kept, choices)
        valid = choices.fetch(Options::SEGMENTS.id)
        stored = option_choices(reader).fetch(Options::SEGMENTS.id)
        named = kept.map { |_entry, record| record["building_segment_id"] }.compact.uniq.sort
        named.select { |id| valid.key?(id) }.each do |id|
          reader.capture_record(stored.fetch(id), :target_kind => Options::SEGMENTS.id)
        end
      end

      # The report's notes on what the section left out: each Zone in no Building Segment with its Face count,
      # and each valid Building Segment no Zone names.
      def note_left_out(reader, left_out, choices, kept)
        left_out.each do |entry, record|
          count = zone_faces(reader, entry).length
          reader.note("zone.left_out", record.fetch("id"),
                      "#{Records::Names.titled('Zone', record.fetch('name'))} is in no Building Segment and was " \
                      "left out with its #{count} #{count == 1 ? 'Face' : 'Faces'} and everything inside it.")
        end
        named = (kept + left_out).map { |_entry, record| record["building_segment_id"] }
        choices.fetch(Options::SEGMENTS.id).each do |id, segment|
          reader.note("zone.segment_empty", id, empty_segment_message(segment)) unless named.include?(id)
        end
      end

      def export_choice(choices, kind, id)
        choices.fetch(kind.id).fetch(id) do
          raise Export::Blocked.new("reference.invalid", "Choose a valid #{kind.label} before export.")
        end
      end

      # One record per exported Zone occurrence. A Zone in no Building Segment is left out with a note counting
      # its Faces, and each Building Segment no Zone names is noted as left out; with Zones and none in a
      # Segment, the section refuses.
      def records(reader)
        choices = exported_choices(reader)
        kept, left_out = zone_occurrences(reader).map do |entry, record|
          [entry, Names.project(record, entry.native_name)]
        end.partition { |_entry, record| Schema.exported?(record) }
        raise Export::Blocked.new("zone.no_segment", NO_SEGMENT) if kept.empty? && !left_out.empty?

        note_left_out(reader, left_out, choices, kept)
        capture_segment_settings(reader, kept, choices)
        kept.map do |entry, record|
          Schema.validate!(record)
          owned = zone_faces(reader, entry)
          assigned = owned.map { |face| [face, face.record(Faces::FACE_DICTIONARY)] }
          missing = assigned.select { |_face, assignment| assignment.nil? }
          unless missing.empty?
            raise Export::Blocked.new("face.unclassified",
                                      "Zone #{record.fetch('id')} has #{missing.length} unclassified Faces.")
          end
          ids = assigned.map { |_face, assignment| assignment.fetch("id") }.sort
          exported = reader.entity_record(record, :fields => %w[name],
                                                  :target_kind => REFERENCE_KIND, :path => entry.path,
                                                  :user_data => true)
          segment = export_choice(choices, Options::SEGMENTS, record.fetch("building_segment_id"))
          level = record["level_id"] && export_choice(choices, Options::LEVELS, record.fetch("level_id"))
          exported.merge("building_segment_id" => segment.fetch("id"),
                         "building_segment_export_identifier" => segment.fetch("export_identifier"),
                         "building_segment" => segment.fetch("name"), "level" => level&.fetch("name"),
                         "face_ids" => ids)
        end.sort_by { |record| record.fetch("id") }
      end
    end
  end
end
