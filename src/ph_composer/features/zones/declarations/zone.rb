# frozen_string_literal: true

module PhComposer
  module Zones
    # The Zone's public contract: its descriptor and inventory, the list read and the Make and Edit
    # actions. The handlers are Zones module functions (zone/operations.rb).
    module ZoneRegistration
      TARGET = Records::ReferenceTarget.new(
        :id => REFERENCE_KIND, :label => "Zone", :records => Zones.method(:reference_entries),
        :validate => Schema.method(:problems), :schema_version => ZONE_SCHEMA_VERSION, :values => MEMBERSHIP_VALUES,
        :references => Options::CHOICE_REFERENCES,
        :occurrence => ZONE_REFERENCE,
        :locate => Occurrences.method(:locate_zone), :locate_index => Index.method(:new),
        :scoped => true
      )
      EXAMPLE_REFERENCE = { "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201] }.freeze
      EXAMPLE_VALUES = { "name" => "Zone 1", "building_segment_id" => "bsg_Ab12Cd34Ef56", "level_id" => nil,
                         "ground_depth_mm" => 0.0 }.freeze

      MAKE_TARGET = Shapes.object({
        "parent_path" => PATH.merge("description" => "The edit context the Zone is made in."),
        "entity_ids" => { "type" => "array", "items" => { "type" => "integer" }, "minItems" => 1,
                          "description" => "One Group, or loose Faces and Edges, by persistent id." }
      })
      MAKE_PARAMS = Shapes.object(
        MAKE_TARGET.fetch("properties").merge("name" => { "type" => "string", "minLength" => 1,
                                                          "description" => "The new Zone's name; numbered when " \
                                                                           "absent." }), :optional => ["name"]
      ).freeze
      UPDATE_PARAMS = Shapes.object({
        "reference" => ZONE_REFERENCE.merge("description" => "The Zone occurrence to edit, as list returns it."),
        "values" => MEMBERSHIP_VALUES.merge("description" => "The Zone's complete new values."),
        "expected_values" => MEMBERSHIP_VALUES.merge("description" => "The values last read; a change refuses.")
      }).freeze
      DISPLAY = Shapes.object({
        "building_segment" => { "type" => %w[string null] }, "level" => { "type" => %w[string null] },
        "building_segment_colour" => { "type" => %w[string null] }, "level_colour" => { "type" => %w[string null] },
        "building_segment_source" => { "type" => %w[string null] }
      }, :optional => %w[building_segment level building_segment_colour level_colour building_segment_source])
      INDEPENDENCE = Shapes.object({
        "available" => { "type" => "boolean", "description" => "Whether make_independent can act on it." },
        "code" => { "type" => %w[string null], "description" => "The refusal make_independent would give." },
        "reason" => { "type" => %w[string null], "description" => "That refusal's message: what to do first." },
        "retired_pairs" => Shapes::COUNT.merge("description" => "Surface pairs acting would retire.")
      }).merge("type" => %w[object null],
               "description" => "For an occurrence that is not found cleanly, whether Make Zone independent " \
                                "applies; null otherwise.")
      # A Zone read captures each Face's geometry for the area totals, so it answers what a Face read does.
      READ = (Refuses::READ + %w[geometry.invalid]).freeze
      EXTENSION_STATUS = { "type" => "object",
                           "description" => "Each extension envelope's status against what is installed, by " \
                                            "namespace." }.freeze
      AREA_TOTAL = { "type" => "number", "minimum" => 0, "x-unit" => "m2",
                     "description" => "Summed over this occurrence's Faces, each through its own transform." }.freeze
      ZONE_ROW = Shapes.with(TARGET.descriptor.view_schema, "display" => DISPLAY,
                                                            "extension_status" => EXTENSION_STATUS,
                                                            "reference" => ZONE_REFERENCE,
                                                            "state" => { "type" => "string",
                                                                         "enum" => %w[found ambiguous shared_definition
                                                                                      wrong_hierarchy] },
                                                            "face_count" => Shapes::COUNT,
                                                            "face_area_m2" => AREA_TOTAL,
                                                            "unclassified_face_area_m2" => AREA_TOTAL,
                                                            "independence" => INDEPENDENCE)
      OCCURRENCES_RESULT = Shapes.object({
        "zones" => Shapes.list(Shapes.object(ZONE_ROW.fetch("properties").slice("id", "reference", "state", "values",
                                                                                "extension_data")),
                               :description => "Every Zone occurrence, copies and nested Zones included.")
      }).freeze
      # A row as `list` returns it: whole, or with `fields` only its identity, state and those values.
      PROJECTED_ZONE_ROW = ZONE_ROW.merge(
        "required" => %w[id reference state values],
        "properties" => ZONE_ROW.fetch("properties")
                                .merge("values" => MEMBERSHIP_VALUES.reject { |key, _value| key == "required" }),
        "description" => "Whole without fields; with fields, id, reference, state and the named values only."
      )
      VALUE_KEYS = MEMBERSHIP_VALUES.fetch("properties").keys.freeze
      LIST_PARAMS = Shapes.object({
        "ids" => { "type" => "array", "items" => Shapes::ID, "maxItems" => Pages::MAXIMUM_LIMIT,
                   "description" => "Only occurrences of these Zone ids." },
        "paths" => { "type" => "array", "items" => PATH, "maxItems" => Pages::MAXIMUM_LIMIT,
                     "description" => "Only the occurrences at these root-to-Zone paths." },
        "fields" => { "type" => "array", "items" => { "type" => "string", "enum" => VALUE_KEYS },
                      "description" => "Project each row to these values; the whole row when absent." },
        "overview" => { "type" => "string", "enum" => %w[full summary],
                        "description" => "full (the default): the Make Zone target and every restore offer and " \
                                         "Zone finding on every page. summary: their counts instead; " \
                                         "#{Zones::RESTORABLE_LIST} and #{Zones::FINDINGS_LIST} page the offers " \
                                         "and findings, and #{FEATURE_ID}.make_candidates what Make Zone can take." },
        "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR
      }, :optional => %w[ids paths fields overview limit cursor]).freeze
      RESTORABLE = Shapes.object({
        "zone_id" => Shapes::ID, "building_segment" => { "type" => %w[string null] },
        "level" => { "type" => %w[string null] }, "parent_path" => PATH,
        "entity_ids" => { "type" => "array", "items" => { "type" => "integer" } }, "member_count" => Shapes::COUNT,
        "refusal" => { "type" => %w[string null], "enum" => [nil, "mixed_context", "stamps_conflict", "shared_edge"],
                       "description" => "Why Restore would refuse, or null when it can run." },
        "choice_record" => { "type" => "object" },
        "unrecoverable" => Shapes.list({ "type" => "string" }, :description => "Zone fields Restore cannot recover.")
      }, :description => "An exploded Zone whose stamped members Restore can regroup.")
      FINDING = Shapes.object({
        "code" => { "type" => "string", "enum" => %w[zone.component zone.ownership_conflict] },
        "message" => { "type" => "string" },
        "reference" => Shapes.object({ "zone_id" => Shapes::ID, "entity_path" => PATH })
      }, :description => "A Zone record no read takes as a Zone, such as one on a component, with the way back, " \
                         "or a Zone on or inside a Group another feature owns.")
      ALL_RESULT = Shapes.object({
        "zones" => Shapes.list(ZONE_ROW, :description => "Every Zone occurrence, copies and nested Zones included."),
        "make_zone" => MAKE_TARGET.merge("type" => %w[object null],
                                         "description" => "The params Make Zone takes for the current selection, " \
                                                          "or null when the selection cannot become a Zone."),
        "restorable" => Shapes.list(RESTORABLE),
        "findings" => Shapes.list(FINDING),
        "building_segments" => Shapes.list(Shapes.object({
          "key" => { "type" => "string", "description" => "The Segment's id, or an empty string for Zones in no " \
                                                          "Building Segment." },
          "zone_count" => Shapes::COUNT, "face_area_m2" => AREA_TOTAL, "unclassified_face_area_m2" => AREA_TOTAL
        }), :description => "Each Building Segment's Face area over its Zone occurrences."),
        "units" => Shapes.object({ "ground_depth_mm" => { "type" => "string", "enum" => ["mm"] },
                                   "face_area_m2" => { "type" => "string", "enum" => ["m2"] },
                                   "unclassified_face_area_m2" => { "type" => "string", "enum" => ["m2"] } })
      }).freeze
      INVENTORY_RESULT = Shapes.object(ALL_RESULT.fetch("properties").reject { |key, _| key == "make_zone" }).freeze
      LIST_RESULT = Shapes.object(
        ALL_RESULT.fetch("properties").reject { |key, _value| key == "building_segments" }.merge(
          "zones" => Shapes.list(PROJECTED_ZONE_ROW, :description => "One page of Zone occurrences in path order."),
          "restorable_total" => Pages::TOTAL.merge("description" => "With overview summary: how many restore offers."),
          "finding_total" => Pages::TOTAL.merge("description" => "With overview summary: how many Zone findings."),
          "make_zone_entity_count" => { "type" => %w[integer null], "minimum" => 0,
                                        "description" => "With overview summary: how many entities the selection's " \
                                                         "Make Zone target names, or null when it has none." },
          "next_cursor" => Pages::NEXT_CURSOR, "total" => Pages::TOTAL
        ), :optional => %w[make_zone restorable findings restorable_total finding_total make_zone_entity_count]
      ).freeze
      RESTORABLE_ROW = RESTORABLE.merge(
        "required" => RESTORABLE.fetch("required") - Zones::OFFER_DETAIL,
        "properties" => RESTORABLE.fetch("properties").reject { |key, _value| Zones::OFFER_DETAIL.include?(key) }
                                  .merge("truncated" => ContextChildren::TRUNCATED),
        "description" => "A restore offer without its member ids or choice record; #{Zones::RESTORABLE_DETAIL} " \
                         "reads them."
      ).freeze
      ZONE_ID_RESULT = Shapes.object({ "zone_id" => Shapes::ID }).freeze
      MAKE_RESULT = Shapes.object(
        ZONE_ID_RESULT.fetch("properties").merge(
          "version_id" => { "type" => "string", "pattern" => "^bvr_[A-Za-z0-9]{12}$" },
          "version_name" => { "type" => "string" },
          "created_version" => { "type" => "boolean" },
          "adopted_into_version" => { "type" => "boolean" }
        ),
        :optional => %w[version_id version_name created_version adopted_into_version]
      ).freeze
      DRAW_ZONE_ROW = Shapes.object({
        "outline_m" => PlanOutline::OUTLINE_SCHEMA,
        "base_height_m" => { "type" => "number", "x-unit" => "m",
                             "description" => "Floor elevation in metres relative to world Z = 0." },
        "top_height_m" => { "type" => "number", "x-unit" => "m",
                            "description" => "Roof elevation in metres relative to world Z = 0; must exceed " \
                                             "base_height_m." },
        "name" => { "type" => "string", "minLength" => 1,
                    "description" => "The Zone's name; numbered (Zone N) when absent." },
        "building_segment_id" => { "type" => %w[string null], "minLength" => 1,
                                   "description" => "Building Segment id; the default Segment when absent, or null " \
                                                    "for No Building Segment." },
        "level_id" => { "type" => %w[string null], "minLength" => 1,
                        "description" => "Level id; null or absent for no Level." },
        "ground_depth_mm" => { "type" => "number", "x-unit" => "mm",
                               "description" => "Zone ground depth in mm; defaults to 0." }
      }, :optional => %w[name building_segment_id level_id ground_depth_mm]).freeze
      DRAW_PARAMS = Shapes.object({
        "zones" => { "type" => "array", "items" => DRAW_ZONE_ROW, "minItems" => 1, "maxItems" => Draw::LIMIT,
                     "description" => "The Zones to draw from plan outlines, all or none." }
      }).freeze
      DRAW_RESULT = Shapes.object({
        "zone_ids" => Shapes.list(Shapes::ID, :description => "The drawn Zone ids, in request order."),
        "version_id" => { "type" => "string", "pattern" => "^bvr_[A-Za-z0-9]{12}$",
                          "description" => "The Building Version holding the drawn Zones." },
        "version_name" => { "type" => "string", "description" => "That Building Version's name." },
        "created_version" => { "type" => "boolean",
                               "description" => "True when drawing created the Model's first Building Version." }
      }).freeze

      module_function

      def install_reads(feature)
        feature.query("#{FEATURE_ID}.list",
                      :description => "One page of Zone occurrences, filtered and projected, and the Make Zone target.",
                      :refuses => READ + Refuses::PAGE, :params => LIST_PARAMS, :result => LIST_RESULT,
                      :examples => [{}, { "fields" => ["name"], "limit" => 20 }]) { |request| Zones.list(request) }
        feature.query("#{FEATURE_ID}.all",
                      :response => { "bounded" => false, "prefer" => "#{FEATURE_ID}.list" },
                      :description => "Every Zone occurrence and the current Make Zone target. Scripts " \
                                      "page #{FEATURE_ID}.list instead.",
                      :refuses => READ,
                      :params => Shapes::NONE, :result => ALL_RESULT, :examples => [{}]) do |request|
          Zones.all(request)
        end
        feature.query(Zones::INVENTORY_READ,
                      :response => { "bounded" => false, "prefer" => "#{FEATURE_ID}.list" },
                      :description => "Every Zone occurrence, restore offer, finding and Segment sum, for the panel.",
                      :refuses => READ, :params => Shapes::NONE, :result => INVENTORY_RESULT,
                      :examples => [{}]) { |request| Zones.inventory(request) }
        feature.query(Zones::OCCURRENCES_READ,
                      :response => { "bounded" => false, "prefer" => "#{FEATURE_ID}.list" },
                      :description => "Every Zone occurrence's id, reference, state, values and extension data, " \
                                      "without its Faces, so an unreadable Face record does not refuse it: for a " \
                                      "feature that colours or assigns Zones.",
                      :refuses => Refuses::READ, :params => Shapes::NONE, :result => OCCURRENCES_RESULT,
                      :examples => [{}]) { |request| Zones.occurrences(request) }
        install_containment(feature)
        install_make_candidates(feature)
        install_overview_pages(feature)
      end

      # The collections every zones.list page carries, a bounded page at a time.
      def install_overview_pages(feature)
        page = { "next_cursor" => Pages::NEXT_CURSOR, "total" => Pages::TOTAL }
        paging = Shapes.object({ "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR }, :optional => Pages::PAGE_KEYS)
        feature.query(Zones::RESTORABLE_LIST,
                      :description => "One bounded page of the exploded Zones Restore can regroup, by Zone id: " \
                                      "each offer's parent_path and zone_id are #{FEATURE_ID}.restore's params.",
                      :refuses => READ + Refuses::PAGE, :params => paging,
                      :result => Shapes.object({ "restorable" => Shapes.list(RESTORABLE_ROW) }.merge(page)),
                      :examples => [{}, { "limit" => 50 }]) { |request| Zones.restorable(request) }
        feature.query(Zones::RESTORABLE_DETAIL,
                      :description => "One part of one restore offer, exactly, as canonical JSON text in fragments: " \
                                      "join every fragment's text in order, check its sha256 and parse it.",
                      :refuses => READ + %w[query.cursor_expired target.not_found],
                      :params => Shapes.object({ "zone_id" => Shapes::ID.merge("description" => "The offer's zone_id."),
                                                 "path" => Fragments.path_param(RESTORABLE.fetch("properties").keys -
                                                                                ["zone_id"], "[\"entity_ids\"]"),
                                                 "cursor" => Pages::CURSOR }, :optional => ["cursor"]),
                      :result => Shapes.object({ "zone_id" => Shapes::ID, "type" => Fragments::TYPE,
                                                 "fragment" => Fragments::FRAGMENT,
                                                 "next_cursor" => Pages::NEXT_CURSOR }),
                      :examples => [{ "zone_id" => "zon_Ab12Cd34Ef56", "path" => ["entity_ids"] }]) do |request|
          Zones.restorable_detail(request)
        end
        feature.query(Zones::FINDINGS_LIST,
                      :description => "One bounded page of the Zone findings zones.list carries: Zone records no " \
                                      "read takes as a Zone, and Zones on another feature's Group.",
                      :refuses => READ + Refuses::PAGE, :params => paging,
                      :result => Shapes.object({ "findings" => Shapes.list(FINDING) }.merge(page)),
                      :examples => [{}]) { |request| Zones.findings(request) }
      end

      # The two edits of an existing Zone occurrence: its values, and its metadata.
      def declare_edits(feature)
        feature.action("#{FEATURE_ID}.update", :description => "Update one explicit Zone occurrence.",
                                               :refuses => Options::Registration::REFUSALS,
                                               :params => UPDATE_PARAMS, :result => ZONE_ID_RESULT,
                                               :undo_name => "Edit Zone",
                                               :examples => [{
                                                 "reference" => EXAMPLE_REFERENCE,
                                                 "values" => EXAMPLE_VALUES.merge("level_id" => "lvl_Ab12Cd34Ef56"),
                                                 "expected_values" => EXAMPLE_VALUES
                                               }],
                                               :side_effects => "Updates Zone values and membership stamps.") do |
                                                    request, proposal|
          Zones.update(request, proposal,
                       :reference => request.params.fetch("reference"),
                       :values => request.params.fetch("values"),
                       :expected_values => request.params.fetch("expected_values"))
        end
        feature.action("#{FEATURE_ID}.update_metadata",
                       :description => "Replace the user_data and installed extension payloads of explicit Zone " \
                                       "occurrences, guarded by the metadata last read.",
                       :refuses => (Refuses::ZONE_TARGET + Refuses::METADATA).uniq,
                       :params => Shapes.metadata_updates(ZONE_REFERENCE, Pages::MAXIMUM_LIMIT),
                       :result => Shapes.metadata_result(ZONE_REFERENCE), :undo_name => "Edit Zone Metadata",
                       :examples => [{ "updates" => [{ "reference" => EXAMPLE_REFERENCE,
                                                       "user_data" => { "example" => { "note" => "kept" } },
                                                       "expected_metadata" => { "user_data" => {},
                                                                                "extension_data" => {} } }] }],
                       :side_effects => "Rewrites only the named Zones' metadata.") do |request, proposal|
          Zones.update_metadata(request, proposal, :updates => request.params.fetch("updates"))
        end
      end

      REFUSAL = { "type" => %w[object null], "additionalProperties" => false, "required" => %w[code message],
                  "properties" => { "code" => { "type" => "string" }, "message" => { "type" => "string" } } }.freeze
      CONTAINMENT_PARAMS = Shapes.object({
        "paths" => { "type" => "array", "items" => PATH.merge("minItems" => 1), "minItems" => 1,
                     "maxItems" => Pages::MAXIMUM_LIMIT,
                     "description" => "Root-to-entity persistent-id paths, as a pick or a selection holds them." }
      }).freeze
      CONTAINMENT_RESULT = Shapes.object({
        "paths" => Shapes.list(Shapes.object({
          "path" => PATH,
          "zone" => {
            "type" => %w[object null], "additionalProperties" => false,
            "required" => %w[zone_id zone_path name building_segment level],
            "properties" => { "zone_id" => { "type" => "string" }, "zone_path" => PATH,
                              "name" => { "type" => "string" },
                              "building_segment" => { "type" => %w[string null] },
                              "level" => { "type" => %w[string null] } },
            "description" => "The Zone occurrence holding the entity, or null with a reason."
          },
          "entity_path" => PATH.merge("type" => %w[array null],
                                      "description" => "The path from inside the Zone to the entity; null " \
                                                       "with no Zone."),
          "reason" => { "type" => %w[string null],
                        "enum" => [nil, "not_found", "not_a_drawing_element", "cutting_instance", "outside_zone",
                                   "outside_envelope"],
                        "description" => "Why no Zone holds it: a step missing or repeated, not a drawing " \
                                         "element, under a cutting component, outside every Zone, or a Face " \
                                         "inside a Zone that is not part of its envelope. Null with a Zone." },
          "write_refusal" => REFUSAL.merge("description" => "The refusal a write through this path meets from " \
                                                            "the path alone (a shared, nested or locked Zone, " \
                                                            "locked or shared storage), or null. A duplicated " \
                                                            "Zone id needs a walk; the write still resolves " \
                                                            "strictly.")
        }))
      }).freeze

      MAKE_CANDIDATE = Shapes.object({
        "path" => PATH.merge("description" => "The Group's root-to-Group path."),
        "name" => { "type" => "string", "description" => "The Group's instance name; empty if none." },
        "hidden" => { "type" => "boolean", "description" => "Hidden itself, or on a hidden tag or tag folder." },
        "make_zone" => MAKE_TARGET.merge("description" => "The params #{FEATURE_ID}.make takes for this Group."),
        "refusal" => REFUSAL.merge("description" => "The refusal Make Zone gives this Group in this context, or " \
                                                    "null when it would make the Zone."),
        "truncated" => ContextChildren::TRUNCATED
      }, :optional => ["truncated"])
      MAKE_CANDIDATES_RESULT = Shapes.object({
        "parent_path" => PATH,
        "open_required" => { "type" => "boolean",
                             "description" => "Make Zone runs in the open edit context: true when this one is not " \
                                              "open, so ph_composer.context.open with parent_path comes first." },
        "candidates" => Shapes.list(MAKE_CANDIDATE, :description => "This page of the Groups directly in the " \
                                                                    "context, by persistent id."),
        "next_cursor" => Pages::NEXT_CURSOR, "total" => Pages::TOTAL,
        "loose_faces" => Shapes::COUNT.merge("description" => "Faces loose in the context, which Make Zone also " \
                                                              "takes by id; ph_composer.context.children lists them."),
        "loose_edges" => Shapes::COUNT.merge("description" => "Edges loose in the context.")
      }).freeze

      def install_make_candidates(feature)
        feature.query(MakeCandidates::QUERY,
                      :description => "One page of the Groups directly in one edit context, the root when " \
                                      "parent_path is absent, that Make Zone could take, each with the refusal it " \
                                      "would give there. Needs no selection; selects and opens nothing.",
                      :refuses => (READ + Refuses::PAGE + %w[target.not_found]).uniq,
                      :params => Shapes.object({ "parent_path" => PATH.merge("description" => "The edit context " \
                                                                                              "to look in; the root " \
                                                                                              "when absent."),
                                                 "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR },
                                               :optional => %w[parent_path limit cursor]),
                      :result => MAKE_CANDIDATES_RESULT,
                      :examples => [{}, { "parent_path" => [1201], "limit" => 50 }]) do |request|
          MakeCandidates.read(request)
        end
      end

      def install_containment(feature)
        feature.query("#{FEATURE_ID}.containment",
                      :description => "The Zone occurrence holding the entity at each explicit native path, for a " \
                                      "feature storing records on geometry inside Zones. Scans only each path, " \
                                      "never the whole Model.",
                      :refuses => %w[record.unreadable validation.failed], :params => CONTAINMENT_PARAMS,
                      :result => CONTAINMENT_RESULT,
                      :examples => [{ "paths" => [[1201, 1202]] }]) do |request|
          Zones.containment(request, :paths => request.params.fetch("paths"))
        end
      end

      def install(feature)
        feature.reference_target(TARGET)
        ColourModes.install(feature)
        install_reads(feature)
        feature.action("#{FEATURE_ID}.make",
                       :description => "Make one Zone from explicit entities in one edit context.",
                       :refuses => (Options::Registration::REFUSALS + %w[target.edit_path_changed]).uniq,
                       :params => MAKE_PARAMS, :result => MAKE_RESULT, :undo_name => "Make Zone",
                       :examples => [{ "parent_path" => [], "entity_ids" => [1201] }],
                       :side_effects => "Groups loose geometry when needed and writes a Zone " \
                                        "record.") do |request, proposal|
          Zones.make(request, proposal,
                     :parent_path => request.params.fetch("parent_path"),
                     :entity_ids => request.params.fetch("entity_ids"), :name => request.params["name"])
        end
        feature.action("#{FEATURE_ID}.draw",
                       :description => "Draw one or more closed Zone prisms from 2D plan outlines and elevation " \
                                       "bounds in one Undo step. On an unversioned Model, creates the first " \
                                       "Building Version (\"Building\"); otherwise draws into the active Building " \
                                       "Version. Classifies new Faces when suggest_on_make is enabled.",
                       :refuses => (Options::Registration::REFUSALS +
                                    %w[geometry.failed geometry.invalid session.inactive]).uniq,
                       :params => DRAW_PARAMS, :result => DRAW_RESULT, :undo_name => "Draw Zones",
                       :examples => [{
                         "zones" => [{
                           "outline_m" => [[0.0, 0.0], [10.0, 0.0], [10.0, 8.0], [0.0, 8.0]],
                           "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "Level 1"
                         }]
                       }],
                       :side_effects => "Closes any open Group, builds each Zone prism Group in the active " \
                                        "Building Version (creating the first when absent), writes Zone records, " \
                                        "and classifies Faces when suggest_on_make is enabled.") do |request, proposal|
          Draw.call(request, proposal, :zones => request.params.fetch("zones"))
        end
        declare_edits(feature)
      end

      # Install after the Face inventory so a cold panel can reuse its measured areas.
      def install_overview(feature)
        feature.snapshot_section("#{FEATURE_ID}.overview", :query => Zones::INVENTORY_READ, :dependencies => [:model],
                                                           :row_field => "zones")
      end
    end
  end
end
