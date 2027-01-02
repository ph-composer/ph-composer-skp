# frozen_string_literal: true

module PhComposer
  # The public application interface (context/CONTRACTS.md, "Public interface";
  # context/AGENT_INTERFACE.md). The panel, Ruby scripts and future external adapters all call these
  # methods; none of them needs the panel open.
  #
  #   found = PhComposer::API.discover
  #   context = PhComposer::API.connect(session_id: found["sessions"].first["id"])
  #   page = PhComposer::API.query(context: context, name: "ph_composer.records.list",
  #                                params: { "kind" => "example.foundation.part" })
  #   result = PhComposer::API.invoke(context: context, name: "example.foundation.update_parts",
  #                                   params: { "edits" => [...] },
  #                                   request: { "sequence" => 1, "expected_revision" => page["revision"] })
  #
  # Every call except `discover`, `describe` and `connect` answers with the Outcome shape
  # (shell/outcome.rb). Values cross this boundary as JSON: string keys, SI numbers, record ids,
  # never live SketchUp objects.
  module API
    MAJOR = 1
    MINOR = 211
    # One line per shape change under this major, newest last (context/CONTRACTS.md, "Public
    # interface"); the generated reference lists them.
    CHANGES = [
      { "minor" => 1, "date" => "2026-10-18",
        "change" => "describe adds capability, preview_capability, a view command's side_effects, preconditions " \
                    "and a query's response and while_busy; discover adds schemas; ph_composer.context.read is new." },
      { "minor" => 2, "date" => "2026-10-18",
        "change" => "ph_composer.spaces.list answers bounded summaries with fields, the Model's sums before any " \
                    "filter and the sums of the page's Zones and Building-Segments; spaces.volumes.list, " \
                    "spaces.floor_segments.list and spaces.findings.list are new, Floor Segment loops only when " \
                    "fields asks." },
      { "minor" => 3, "date" => "2026-10-18",
        "change" => "ph_composer.spaces.candidate_faces.list is new; spaces.update and spaces.batch_update type " \
                    "values and expected_values by field, with units, and refuse unknown keys at the schema." },
      { "minor" => 4, "date" => "2026-10-18",
        "change" => "ph_composer.context.open and ph_composer.context.root are new view commands; the Spaces context " \
                    "commands and both locate commands declare side_effects." },
      { "minor" => 5, "date" => "2026-10-18",
        "change" => "ph_composer.context.read answers the camera; the view generation also advances when the " \
                    "camera changes." },
      { "minor" => 6, "date" => "2026-10-18",
        "change" => "The Outcome schema gains an optional sequence, set only by the agent connection's invoke and " \
                    "outcome results." },
      { "minor" => 7, "date" => "2026-10-18",
        "change" => "export_status and latest_export give the caller that started a task its written pair's paths, " \
                    "SHA-256 and sizes as outcome.value.artifacts." },
      { "minor" => 8, "date" => "2026-10-18",
        "change" => "The capture capability and ph_composer.view.capture are new; describe names the grant a view " \
                    "command declares when it is not view." },
      { "minor" => 9, "date" => "2026-10-21",
        "change" => "ph_composer.view.capture no longer answers window_state: every window state measured gives the " \
                    "current view." },
      { "minor" => 10, "date" => "2026-10-25",
        "change" => "ph_composer.thermal_bridges is new: the Thermal Bridge Type kind, types.list, types.all and its " \
                    "snapshot section, and types.create, types.update, types.duplicate and types.delete." },
      { "minor" => 11, "date" => "2026-10-25",
        "change" => "ph_composer.zones.containment is new. ph_composer.thermal_bridges.edges.assign, edges.clear, " \
                    "edges.selection (bounded), edges.selection_all and the edges.selected snapshot section are " \
                    "new, over the ph_composer.thermal_bridges.edge reference target; types.delete takes " \
                    "replacement_id." },
      { "minor" => 12, "date" => "2026-10-25",
        "change" => "ph_composer.thermal_bridges.schedule.list (bounded) and schedule.all are new: thermal-bridge " \
                    "runs with lengths, heat loss, findings and totals. " \
                    "ph_composer.thermal_bridges.runs.locate is a new view command. ph_composer.zones.containment, " \
                    "and so ph_composer.thermal_bridges.edges.selection, answers each Zone's name." },
      { "minor" => 13, "date" => "2026-10-26",
        "change" => "ph_composer.thermal_bridges.edge_tool.choose and edge_tool.stop are new view commands, with " \
                    "edge_tool.state and the edge_tool snapshot section: the pointer route to edges.assign." },
      { "minor" => 14, "date" => "2026-10-26",
        "change" => "ph_composer.windows.units.outlines (bounded) is new: each placed Window's world outline. " \
                    "ph_composer.thermal_bridges.export_preflight is new, with the " \
                    "ph_composer.thermal_bridges.export.thermal_bridges export section and the " \
                    "thermal_bridge.on_window_perimeter code." },
      { "minor" => 15, "date" => "2026-10-26",
        "change" => "The definition lists (ph_composer.assemblies.materials.list and assemblies.list, the Window " \
                    "product and Type lists, ph_composer.thermal_bridges.types.list) take fields, keeping kind, id " \
                    "and schema_version on every row, and cut each page by size as well as by limit." },
      { "minor" => 16, "date" => "2026-11-07",
        "change" => "A Face record gains assembly_reversed, true on the counterpart side of a Surface pair. " \
                    "ph_composer.zones.faces.assign_assembly, and classify with an assembly_id intent, also write " \
                    "the counterpart (its face_ids include it). face.assembly_pair_mismatch now blocks export; " \
                    "construction.missing no longer applies to a Surface Face whose pair is within one " \
                    "Building-Segment." },
      { "minor" => 17, "date" => "2026-11-08",
        "change" => "An unexpected failure's detail gains error_class beside incident. " \
                    "ph_composer.zones.solve_adjacency's result gains already_paired. An Assembly's Layer, " \
                    "Layer-Segment and air-barrier ids and its Material references state their pattern in every " \
                    "schema that names them." },
      { "minor" => 18, "date" => "2026-11-08",
        "change" => "ph_composer.windows.units.return_to_host is new. It puts a Window that has left its Face back " \
                    "on the nearest Face of its Zone, and adds window.no_host_face." },
      { "minor" => 19, "date" => "2026-11-08",
        "change" => "ph_composer.windows.settings gains default_psi_install_w_mk, 0.04 W/mK unless set: what an " \
                    "edge with no Psi-Install Type inherits when the Model has no default Type." },
      { "minor" => 20, "date" => "2026-11-08",
        "change" => "The thermal-bridge schedule and export count one Type on Edges two Zones of one " \
                    "Building-Segment share once. thermal_bridge.coincident_conflict replaces " \
                    "thermal_bridge.counted_twice for coincident Edges that differ." },
      { "minor" => 21, "date" => "2026-11-08",
        "change" => "ph_composer.spaces.all no longer answers a Zone's imbalanced or findings, and " \
                    "space.airflow_imbalance is gone: supply and extract balance per ventilator, not per Zone." },
      { "minor" => 22, "date" => "2026-11-08",
        "change" => "A Frame gains brand, an optional text field, in ph_composer.windows.frames and the frames " \
                    "library kind." },
      { "minor" => 23, "date" => "2026-11-08",
        "change" => "A Window Unit reads its native name in ph_composer.windows.units.list and .all; " \
                    "ph_composer.windows.units.rename and ph_composer.windows.units.selection are new." },
      { "minor" => 24, "date" => "2026-11-09",
        "change" => "ph_composer.windows.units.convert_review is new: which drawn rectangles Convert to Window Type " \
                    "would take, as Type layouts, and why it leaves the others out." },
      { "minor" => 25, "date" => "2026-11-09",
        "change" => "ph_composer.windows.units.convert is new: reviewed drawn rectangles become Window Types and " \
                    "placed Windows in one Undo step." },
      { "minor" => 26, "date" => "2026-11-09",
        "change" => "ph_composer.windows.units.convert_review's groups gain default_name, and it leaves out " \
                    "rectangles overlapping across Groups as window.overlap; convert's groups take " \
                    "copy_from_type_id. ph_composer.windows.convert_dialog.open, close and state are new, with " \
                    "the convert_dialog snapshot section and the convert_menu menu item." },
      { "minor" => 27, "date" => "2026-11-09",
        "change" => "A Space's Zone is the record's zone_id, a core reference; ph_composer.spaces.move_to_zone is a " \
                    "record edit and no longer refuses space.context_open. ph_composer.spaces.unhost and the " \
                    "space.zone_missing finding are new; ph_composer.zones.make_independent takes copy_added and " \
                    "ph_composer.zones.isolate_copied_group is new, for a plain Group copied whole." },
      { "minor" => 28, "date" => "2026-11-09",
        "change" => "ph_composer.spaces.create and create_preview take faces as root-to-Face paths and work in any " \
                    "edit context; create takes an optional zone; create_preview answers zone and height_m, and " \
                    "left_out rows carry path. create_review.open takes faces and revision and the review carries " \
                    "zones and height_m. ph_composer.zones.stamp_container and the nested_container reason are gone; " \
                    "zones export rows lose container_paths." },
      { "minor" => 29, "date" => "2026-11-09",
        "change" => "The ph_composer.spaces.labels readout is now ph_composer.spaces.show, on by default in every " \
                    "Model session; it draws each Volume's preview outline with the Space labels." },
      { "minor" => 30, "date" => "2026-11-09",
        "change" => "ph_composer.spaces.remove is new: a Space's records go and its floor Faces stay as plain " \
                    "geometry, in one Undo step." },
      { "minor" => 31, "date" => "2026-11-09",
        "change" => "A Volume whose Floor Segments overlap in plan reads the space.floor_overlap finding, a warning " \
                    "that does not block export." },
      { "minor" => 32, "date" => "2026-11-09",
        "change" => "ph_composer.spaces.create and volumes.create make one Volume per set of Faces joined by shared " \
                    "Edges and answer volumes, a list of volume_id and floor_segment_ids, in place of volume_id and " \
                    "floor_segment_ids. A Volume whose Floor Segments are not all joined reads the " \
                    "space.floor_disconnected finding, a warning that does not block export. The add_volume_menu " \
                    "menu item is new, and create_menu is no longer offered inside a Space." },
      { "minor" => 33, "date" => "2026-11-10",
        "change" => "ph_composer.spaces.volumes.delete is new: it erases one Volume and its floor Faces in one Undo " \
                    "step, where volumes.remove keeps the Faces. The delete_volume_menu menu item is new." },
      { "minor" => 34, "date" => "2026-11-10",
        "change" => "ph_composer.spaces.create answers accepted and left_out as create_preview does, and each new " \
                    "Volume of create and volumes.create answers faces, its source Face paths. spaces.delete, " \
                    "remove, volumes.delete and volumes.remove refuse target.foreign_records while another " \
                    "feature's records are on or inside the Group. Make Zone refuses a Group holding a claimed " \
                    "object at any depth (target.wrong_hierarchy) and Restore a claimed member (target.wrong_kind); " \
                    "zones.list, zones.all and export preflight read the zone.ownership_conflict finding, which " \
                    "does not block export. A Face reference with a null entity_id refuses target.changed on every " \
                    "Face write once the Face has a record, and zones.update and update_metadata refuse a locked " \
                    "Zone (target.locked) as update_field does." },
      { "minor" => 35, "date" => "2026-11-10",
        "change" => "discover adds library_kinds, and describe answers a library kind by name (its wire kind and " \
                    "version, and its assignment target schema and examples or that it has none) and an installed " \
                    "extension by namespace. The agent connection's discover takes section, owner, limit, cursor " \
                    "and topic for bounded pages of operations, record kinds, reference targets, extensions, " \
                    "library kinds, common refusals with their meanings, contracts and the operating guide; " \
                    "initialize names the guide. ph_composer.library.copy's generation says it is required, as " \
                    "its schema already did." },
      { "minor" => 36, "date" => "2026-11-10",
        "change" => "Selection-free reads at an explicit path: ph_composer.context.children pages the entities " \
                    "directly in the root or one Group or component, with their state and records; " \
                    "zones.make_candidates, windows.units.convert_candidates and windows.units.restore_candidates " \
                    "list what Make Zone, Convert and Restore could take there; thermal_bridges.edges.at and " \
                    "edges.candidates read Edges by path in edges.selection's rows plus endpoints_m; and " \
                    "spaces.candidate_faces.list takes context for a first Space. A name over 256 characters is " \
                    "cut and named in the row's truncated. edges.selection's copied flag no longer refuses for an " \
                    "unreadable record on another Edge." },
      { "minor" => 37, "date" => "2026-11-10",
        "change" => "Complete reads of large definitions and metadata: ph_composer.records.detail answers one value " \
                    "of a record exactly in fragments with its size and SHA-256; records.list pages by size and " \
                    "takes metadata summary; assemblies.assemblies.layers.list and segments.list, " \
                    "windows.types.elements.list, assemblies.materials.uses.list and windows.<collection>.uses.list " \
                    "page a definition's parts and derived results; and preview takes within and preview_part, so " \
                    "a preview larger than a reply keeps its proposal_digest and is read by part." },
      { "minor" => 38, "date" => "2026-11-10",
        "change" => "Complete reads of large occurrence, geometry and schedule data: windows.units.list takes fields " \
                    "and metadata summary and windows.units.detail reads one Unit's part in fragments; " \
                    "units.host_extent takes geometry summary beside host_extent.holes and .points; " \
                    "units.face_areas.list and units.unhosted.list page the glazed area table; convert_review " \
                    "takes compact and convert_review.detail reads a group's sources; zones.list takes overview " \
                    "summary beside zones.restorable.list, restorable.detail and zones.findings.list; " \
                    "zones.options.adoption_sources.list and .detail, zones.faces.assembly_usage.list and .faces; " \
                    "thermal_bridges.schedule.list takes compact beside runs.members.list, " \
                    "schedule.by_type.list, schedule.edge_findings.list and schedule.unreadable.list; and " \
                    "spaces.detail reads a Space's, Volume's or Floor Segment's part, loops included." },
      { "minor" => 39, "date" => "2026-11-10",
        "change" => "Complete reads of library catalogs and exports: library.load, catalog, in_file, export_preview " \
                    "and export_file take compact, which counts notes and omissions and summarizes rows; " \
                    "library.warnings.list and unavailable.list page a catalog's notes; library.catalog.detail and " \
                    "in_file.detail read one row's part in fragments; library.export_preview.omissions pages an " \
                    "export's omissions against its projection_digest; export_file answers destination_state." },
      { "minor" => 40, "date" => "2026-11-10",
        "change" => "Complete export QA and repair: export_preflight takes compact (counts by owner and code) and " \
                    "part (a filtered page of findings or repairs, or one row whole); preflights report the " \
                    "metadata extraction refuses; export_status and latest_export take compact, every task names " \
                    "its source and diagnostics, and export_status with part reads an ended task's findings, " \
                    "report and result, refusing task.running before it ends; " \
                    "thermal_bridges.edges.repair_candidates and edges.repair remove an unreadable or stranded " \
                    "Edge assignment." },
      { "minor" => 41, "date" => "2026-11-10",
        "change" => "The Agent Access dialog's catalog adds agent_access.connection_changed, refused when a " \
                    "connection profile is bound to another token than the one shown; no operation changes." },
      { "minor" => 42, "date" => "2026-11-10",
        "change" => "ph_composer.spaces.context.open declares session.inactive: it, context.open, " \
                    "spaces.context.close and spaces.locate refuse to move the edit path of a Model SketchUp is " \
                    "not showing. An agent call whose client closed the connection before it ran is not run." },
      { "minor" => 43, "date" => "2026-11-11",
        "change" => "Every action refuses session.busy, before it takes a sequence, while the user is partway " \
                    "through a Move in SketchUp, which its commit would cancel; context readiness and discover's " \
                    "session busy say so. Reads and the Line tool are unaffected. An agent invoke answered busy " \
                    "releases its idempotency_key for the retry." },
      { "minor" => 44, "date" => "2026-11-11",
        "change" => "Every invoke refused before acceptance releases the idempotency_key it bound; access.revoked " \
                    "joins every kind's common refusals. thermal_bridges.edges.clear and types.delete pass over " \
                    "Edges whose text is not a JSON object, leave it and name them in a " \
                    "thermal_bridge.unreadable_skipped finding. zones.repair_identity refuses a locked Zone." },
      { "minor" => 45, "date" => "2026-11-11",
        "change" => "A create or duplicate names its records from the session, revision, action and params, so a " \
                    "preview run again and its invoke name the same ids and a create's preview parts read across " \
                    "calls. Registration refuses a feature id, name, wire kind or code longer than 1,024 bytes " \
                    "as registration.schema_invalid." },
      { "minor" => 46, "date" => "2026-11-11",
        "change" => "Every action also refuses session.busy while the user is partway through a Scale in " \
                    "SketchUp, as for a Move; context readiness and discover's session busy say so." },
      { "minor" => 47, "date" => "2026-11-11",
        "change" => "Every action also refuses session.busy while the Rotate tool is selected in SketchUp, idle " \
                    "or partway, since SketchUp does not report a turn in progress; context readiness and " \
                    "discover's session busy say so." },
      { "minor" => 48, "date" => "2026-11-12",
        "change" => "With more than one Model open, a change no PH-Composer operation owns advances every open " \
                    "session's revision, since SketchUp does not say which Model an outside script changed; " \
                    "an invoke resting on an earlier read of any of them refuses revision.stale." },
      { "minor" => 49, "date" => "2026-11-12",
        "change" => "start_export takes expected_revision: a Model at another revision refuses revision.stale and " \
                    "starts nothing, and one that changes before the run has read it fails the task " \
                    "revision.stale." },
      { "minor" => 50, "date" => "2026-11-12",
        "change" => "API.outcomes is new: the caller's own retained change outcomes, newest first and paged, " \
                    "each with its sequence, operation, status, effect, code, revision, recorded time and first " \
                    "affected references, never its value or params. The agent outcome tool lists them when " \
                    "given neither sequence nor idempotency_key, with each row's key." },
      { "minor" => 51, "date" => "2026-11-12",
        "change" => "ph_composer.view.capture takes inline and then answers the PNG itself as inline_image, which " \
                    "the agent connection sends as an image content block outside the reply budget; " \
                    "capture.too_large names a smaller width and height. export_status takes part file for a " \
                    "completed task: the written HBJSON's text in fragments with the receipt's hash, refusing " \
                    "artifact.none for a task that wrote no file and artifact.changed for a file that no longer " \
                    "matches its receipt." },
      { "minor" => 52, "date" => "2026-11-14",
        "change" => "ph_composer.records.update_metadata is new: it replaces the user_data and installed extension " \
                    "payloads of records of any kind records.list reads, in one Undo step, guarded by " \
                    "expected_metadata, refusing target.wrong_kind for Building Segments, Levels and Zone option " \
                    "settings. The update actions of Materials, Assemblies, Frames, Glazings, Psi-Install Types, " \
                    "Window Types and Thermal Bridge Types, the update rows of windows.types.installs.save and an " \
                    "attached_zone.save with id no longer take user_data; their create actions still do." },
      { "minor" => 53, "date" => "2026-11-14",
        "change" => "Assembly Layers and Layer-Segments take an optional user_data map. A " \
                    "ph_composer.records.update_metadata reference takes part_ids to write the map of one part, such " \
                    "as [Layer id, Layer-Segment id]; a part takes user_data only. describe on a record kind lists " \
                    "its parts. Assembly gestures keep each surviving part's map, a new part starts without one, " \
                    "and Duplicate copies the maps under new part ids." },
      { "minor" => 54, "date" => "2026-11-14",
        "change" => "Window Elements take an optional user_data map, written by " \
                    "ph_composer.records.update_metadata with part_ids [element id] and read by " \
                    "windows.types.elements.list. windows.types.grid.merge keeps the top-left element's map and " \
                    "returns removed_user_data, each other merged element whose map was not empty with its " \
                    "top-level keys, and removed_user_data_total. Split copies the map into every piece, a kind " \
                    "change, flip, installs save, Duplicate and new_flipped_type keep it, and an inserted element " \
                    "starts without one." },
      { "minor" => 55, "date" => "2026-11-14",
        "change" => "ph_composer.records.update_metadata writes Building Segment and Level maps and rewrites the " \
                    "copy each adopted Zone and member stamp keeps in the same Undo step; it may refuse " \
                    "target.locked. Zone option settings still refuse as target.wrong_kind. " \
                    "zones.options.manage, remove and merge keep the survivor's map and return removed_user_data, " \
                    "each removed option whose map was not empty with its top-level keys, and " \
                    "removed_user_data_total. A RecordKind may declare metadata_follow_up." },
      { "minor" => 56, "date" => "2026-11-14",
        "change" => "thermal_bridges.edges.selection, selection_all, at and candidates rows carry user_data, " \
                    "extension_data and extension_status. New ph_composer.thermal_bridges.edges.update_metadata " \
                    "replaces the metadata of assigned Edges by occurrence, guarded by expected_metadata, at most " \
                    "250 Edges in one Undo step; an Edge with no assignment refuses." },
      { "minor" => 57, "date" => "2026-11-14",
        "change" => "ph_composer.model.detail and ph_composer.model.update_metadata are new: the Model's own " \
                    "user_data and extension_data, in the ph_composer.model dictionary, read as {} until written and " \
                    "replaced under expected_metadata in one Undo step. Volume rows carry floor, the Space Floor's " \
                    "reference and its own user_data (a ph_composer.spaces.volumes.list field, not a default), and " \
                    "spaces.update_metadata writes that map by floor_id. Clearing a map a record never stored writes " \
                    "nothing in every owner's update_metadata." },
      { "minor" => 58, "date" => "2026-11-14",
        "change" => "Export carries the Model's user_data to the HBJSON Model, a Space Floor's to its SpaceFloor, " \
                    "an Assembly Layer's to its material (the hybrid host when divided) and a divided Layer's " \
                    "Layer-Segments' to their cell materials; a ph_composer key in any of them blocks the export, " \
                    "and the new ph_composer.model.export_preflight reports it for the Model. The extraction gains " \
                    "the ph_composer.model.export.model section and a Volume's floor_user_data. Window Element, " \
                    "Attached zone, membrane Layer and undivided Layer-Segment maps stay in the Model with an " \
                    "export.metadata_omitted finding, and each finding is listed once." },
      { "minor" => 59, "date" => "2026-11-14",
        "change" => "An export.metadata_omitted finding about a record part (an Assembly Layer or Layer-Segment, " \
                    "or a Window Element) gains reference, the {kind, id, part_ids} " \
                    "ph_composer.records.update_metadata takes, and its message names the record that holds the " \
                    "part. A contributor's " \
                    "Engine#propose_update no longer takes user_data: ph_composer.records.update_metadata " \
                    "(Engine#propose_metadata_update) is the one write route for an existing record's map." },
      { "minor" => 60, "date" => "2026-11-14",
        "change" => "An update that rebuilds a record's parts, such as windows.types.update with elements, keeps " \
                    "each surviving part's user_data by id whether or not it sends it, starts a new part without " \
                    "one, and refuses params.invalid for a part map that differs from the stored one. The deletes of " \
                    "Materials, Assemblies, Frames, Glazings, Psi-Install Types, Window Types, Thermal Bridge Types " \
                    "and Attached zones return removed_user_data and removed_user_data_total, each part listed by " \
                    "part_ids. ph_composer.model.detail takes metadata summary, ph_composer.model.fragment is new, " \
                    "and ph_composer.model.update_metadata returns extension_status only. thermal_bridges.edges." \
                    "selection, at and candidates take metadata summary, and thermal_bridges.edges.detail is new. " \
                    "Export reports an unused Building Segment's or Level's map as omitted. A part declaration " \
                    "needs a required string id and an optional object user_data. Engine#propose_update takes " \
                    "derived_part_maps and Engine#propose_delete returns the removal report." },
      { "minor" => 61, "date" => "2026-11-14",
        "change" => "Every delete and merge that returns removed_user_data also returns " \
                    "removed_user_data_truncated, and its rows stay within 8192 bytes: each listed map keeps its " \
                    "address and user_data_key_total, and its keys fill in while they fit. The new reference " \
                    "target ph_composer.model.metadata puts the Model's extension payloads in the incoming-reference " \
                    "check, so a record a Model payload names refuses deletion as reference.in_use. A membrane " \
                    "Layer's Layer-Segment map stays in the Model with an export.metadata_omitted finding even " \
                    "with a steel stud spacing." },
      { "minor" => 62, "date" => "2026-11-17",
        "change" => "The ph_composer.climate feature is new, requiring ph_composer.zones. " \
                    "ph_composer.climate.site.get and site.update read and set the Model's site (latitude, " \
                    "longitude and elevation together, a climate-zone code and hours from UTC); " \
                    "ph_composer.climate.design_temperatures.get and design_temperatures.update read and set the " \
                    "ASHRAE 99% heating and 1% cooling dry bulbs and a source note, any field alone; " \
                    "ph_composer.climate.summary.get backs the ph_composer.climate.summary snapshot section. " \
                    "climate.heating_not_below_cooling is new, a warning the design-temperature read carries." },
      { "minor" => 63, "date" => "2026-11-17",
        "change" => "The ph_composer.climate.climate record kind is new, one climate per Model. " \
                    "ph_composer.climate.climate.get reads it with its state, what is missing, the edited cells " \
                    "and the Phius limit check against the site; climate.enter_values enters one by hand with " \
                    "gaps allowed, climate.save_values edits its values and rewrites its provenance, " \
                    "climate.restore_original copies the station file's values back, and climate.clear deletes " \
                    "it, each guarded by the editable fields last read. ph_composer.climate.site.update's " \
                    "result gains limit_check, ph_composer.climate.site.preview_limit_check is new, and the " \
                    "summary gains the climate card. climate.not_found and climate.no_original are new." },
      { "minor" => 64, "date" => "2026-11-18",
        "change" => "The climate data folders on this computer, kept in PH-Composer's own settings file: " \
                    "ph_composer.climate.folders.list reads them with a display location that is never an " \
                    "absolute path; the setup commands folders.add and folders.locate take a folder the user " \
                    "chooses, and folders.rename, folders.remove and folders.remember_dataset take its id. " \
                    "climate.settings_unreadable, climate.settings_unavailable, climate.folder_not_found and " \
                    "climate.folder_overlaps are new." },
      { "minor" => 65, "date" => "2026-11-18",
        "change" => "The Phius station reader. ph_composer.climate.folders.list gives each folder's format, station " \
                    "and state counts and files not read by extension; ph_composer.climate.stations.list pages one " \
                    "folder's stations nearest the site first with each one's Phius limit check; " \
                    "climate.attach_station and climate.replace_station take a folder id and a station key and " \
                    "read the file in Ruby; climate.source_status says whether the attached station's file is on " \
                    "this computer. climate.site_not_set, climate.station_not_found and climate.station_unreadable " \
                    "are new. A station climate's provenance station_name is its file name's stem." },
      { "minor" => 66, "date" => "2026-11-18",
        "change" => "The Site export section. ph_composer.climate.export_preflight is new and answers the export " \
                    "findings climate.incomplete, climate.zone_not_set, climate.utc_offset_not_set, " \
                    "climate.outside_phius_limits and climate.not_checked, which are new, and " \
                    "climate.site_not_set; none blocks the export. The export writes the site and a complete " \
                    "climate as honeybee-ph's Site on every Building Segment." },
      { "minor" => 67, "date" => "2026-11-18",
        "change" => "ph_composer.climate.site.geolocation is new: what SketchUp reports for the Model's " \
                    "geolocation, latitude and longitude only when SketchUp reports the Model geolocated, and no " \
                    "elevation or offset. The snapshot sections ph_composer.climate.site and " \
                    "ph_composer.climate.design_temperatures carry the site and design-temperature reads for the " \
                    "Climate tab." },
      { "minor" => 68, "date" => "2026-11-18",
        "change" => "ph_composer.climate.stations.all is new: one climate data folder's stations in one unbounded " \
                    "read, nearest the site first, in stations.list's rows, for the station picker; scripts page " \
                    "stations.list." },
      { "minor" => 69, "date" => "2026-11-19",
        "change" => "The Shading feature. ph_composer.shading.assign and ph_composer.shading.clear mark and unmark " \
                    "explicit Faces, Groups and components by root-to-entity path, each one Undo step, answering " \
                    "assigned or cleared, unchanged and left_out; ph_composer.shading.selection and " \
                    "ph_composer.shading.list read the selection and every mark and shading component. " \
                    "shading.face_classified, shading.zone_target, shading.inherited and shading.cutting_component " \
                    "are new." },
      { "minor" => 70, "date" => "2026-11-19",
        "change" => "A Face inside a Zone that is shading, or inside a shading Group or component there, is not part " \
                    "of the Zone's envelope: Zones reads, writes, Solve, Colour-by and export leave it out, and an " \
                    "explicit reference to it refuses face.outside_envelope; zones.containment answers it with the " \
                    "reason outside_envelope. ph_composer.zones.faces.clear_classification is new: it removes Face " \
                    "records in one Undo step, refusing face.surface_paired and face.aperture_host. " \
                    "ph_composer.shading.export_preflight is new and notes shading.zone_inside and " \
                    "shading.classified_inside. shading.assign refuses a Group inside a Zone that holds classified " \
                    "Faces with shading.face_classified; a classified Face leaves the envelope only by its own mark." },
      { "minor" => 71, "date" => "2026-11-19",
        "change" => "Export writes each Shading Face as an orphaned honeybee Shade in the new optional section " \
                    "ph_composer.shading.export.shades, named for its shading component, with the section's result " \
                    "fields shading_components, shade_count and area_m2 and a Shading report section. " \
                    "ph_composer.shading.export_preflight now runs with every export and also lists the Faces export " \
                    "leaves out (shading.geometry_invalid, target.ambiguous), unreadable marks (record.unreadable) " \
                    "and a mark's extension data the left-out rules refuse; every row names its path and carries the " \
                    "object id the export's note uses. A shading component name that reads as a local file path " \
                    "counts as no name." },
      { "minor" => 72, "date" => "2026-11-19",
        "change" => "ph_composer.shading.export_preflight gives a marked Group or component inside a Zone both " \
                    "shading.zone_inside and shading.classified_inside when it holds a Zone, a claimed object or a " \
                    "cutting component beside classified Faces; before, the first note hid the second." },
      { "minor" => 73, "date" => "2026-11-20",
        "change" => "Zone schema 3: building_segment_id may be null, No Building Segment; Zones write schema 3 and " \
                    "schema 2 still reads. ph_composer.zones.update_field and ph_composer.zones.update accept a null " \
                    "building_segment. ph_composer.zones.options.manage and remove accept a null replacement for a " \
                    "used Building Segment, which moves its Zones to No Building Segment; removing the default moves " \
                    "it to the replacement, else to the first remaining Segment; removing the last Segment refuses " \
                    "zone.option_last_segment. manage, remove and merge results add removed_extensions and " \
                    "removed_extensions_total. Colour-by Building Segment shows Zones in no Segment as one neutral " \
                    "No Building Segment row. Until export leaves them out, such a Zone blocks export." },
      { "minor" => 74, "date" => "2026-11-20",
        "change" => "ph_composer.zones.save_segment_settings is new: one Building Segment's name, colour, default " \
                    "and a settings payload per extension namespace in one Undo step, emitting " \
                    "ph_composer.zones.segment_settings_saved. ph_composer.zones.create_segment is new: a Segment " \
                    "under the first free default name with named Zones moved in. A Zone's choice evidence keeps " \
                    "its Building Segment's values only, so a Segment metadata write no longer rewrites its Zones " \
                    "and adoption brings no Segment settings. ph_composer.zones.all adds building_segments, each " \
                    "Segment's Face area; ph_composer.spaces.all and list add airflows and inheriting_count to " \
                    "each building_segments row." },
      { "minor" => 75, "date" => "2026-11-20",
        "change" => "Export leaves a Zone in no Building Segment out with its Faces, Spaces, assigned Edges and the " \
                    "Window Units on its Faces, and a Building Segment no Zone names; export preflight refuses " \
                    "zone.no_segment when Zones exist and none is in a Segment, no longer refuses such a Zone with " \
                    "reference.invalid, refuses face.partner_left_out on a Surface pair across that boundary, and " \
                    "adds the info rows zone.left_out, zone.segment_empty, space.zone_left_out, " \
                    "thermal_bridge.zone_left_out and window.zone_left_out. " \
                    "ph_composer.zones.faces.attached_zone.offer is new: the Faces a Zone moved out shares with " \
                    "exported Zones, both sides, for create_and_assign or classify. An AttachedZone Face exports as " \
                    "honeybee-ph PhAdditionalZone." },
      { "minor" => 76, "date" => "2026-11-20",
        "change" => "ph_composer.certification is a new feature: the ph_composer.certification.segment extension on " \
                    "each Building Segment (category, program, use, status, type), saved through " \
                    "zones.save_segment_settings, read by ph_composer.certification.segment.get with its defaults, " \
                    "and exported to the BldgSegment's phius_certification. An export contributor may claim an " \
                    "extension on a catalog record kind; its rows carry a null path, and Zones' export and preflight " \
                    "now check a claimed envelope on every valid Building Segment instead of leaving it out. The " \
                    "Zones section's projection rows add building_segment_id and building_segment_export_identifier, " \
                    "and translation sections may attach at the segment host." },
      { "minor" => 77, "date" => "2026-11-20",
        "change" => "A Space's airflow mode is its Zone's: by_program until any Space in the Zone has a rate, then " \
                    "detailed, when every Space exports its own rates with 0 for a blank. ph_composer.spaces.all " \
                    "and list add airflow_mode to each Zone row; all's Zone rows drop inheriting_count, and each " \
                    "building_segments row replaces inheriting_count with by_program_zone_count. A Space row's " \
                    "airflow_mode takes by_program or detailed (was inheriting or user_specified), a copy of its " \
                    "Zone's kept for this minor version; read the Zone row's. " \
                    "ph_composer.spaces.clear_zone_airflows is new: From Program, every Space's rates in the named " \
                    "Zones cleared in one Undo step. The Spaces export section moves to version 2, each record " \
                    "carrying airflow_mode, and its preflight adds space.zone_without_spaces, a warning that does " \
                    "not block." },
      { "minor" => 78, "date" => "2026-11-20",
        "change" => "ph_composer.programs is a new feature: the ph_composer.programs.airtightness extension on each " \
                    "Building Segment (basis n50 or q50, value or null, wind_exposure), saved through " \
                    "zones.save_segment_settings, read by ph_composer.programs.airtightness.get with its defaults, " \
                    "and exported to each Zone's Infiltration and the BldgSegment's wind exposure. Export refuses " \
                    "airtightness.no_net_volume and airtightness.no_exposed_face. The Spaces export section " \
                    "registers a projection of each Zone's net volume." },
      { "minor" => 79, "date" => "2026-11-20",
        "change" => "ph_composer.programs adds the Program, Schedule and Equipment Set record kinds with create, " \
                    "update, duplicate, delete, list and all reads; equipment_sets.add_device, update_device, " \
                    "delete_device and device_types; schedules.profile; settings.get and settings.update for the " \
                    "Model's default Program and Equipment Set; and reset_default. Reads answer PH-Composer's " \
                    "residential default Program, its Schedules and the default Equipment Set until a write stores " \
                    "them. Deleting a default without a replacement refuses programs.default_in_use." },
      { "minor" => 80, "date" => "2026-11-20",
        "change" => "The programs, schedules and equipment_sets library kinds: ph_composer.library.copy copies a " \
                    "library Program with every Schedule it names, reusing a local copy of each from the same " \
                    "source, in one Undo step, and a Program or Equipment Set copy may assign itself as the " \
                    "Model's default (mode model_default). A library kind may declare dependencies, which describe " \
                    "names; copy answers dependencies, each record of another kind it copied or reused, and refuses " \
                    "library.dependency_missing when the loaded catalog of that kind does not hold one. Library " \
                    "export writes each dependency of a written row, whatever kinds or records select, and refuses " \
                    "library.dependency_missing for one it cannot write; its omissions list a declared part's map " \
                    "the file leaves out as <path>.user_data, such as devices[].user_data." },
      { "minor" => 81, "date" => "2026-11-20",
        "change" => "Dwellings and occupancy. The ph_composer.programs.dwelling kind with dwellings.list, all, " \
                    "create, update, duplicate and delete; the ph_composer.programs.zone_assignment extension on " \
                    "Zones and ph_composer.programs.segment on Building Segments, both local_only; " \
                    "programs.assign_program, assign_dwelling (shared, each, none or existing; an emptied Dwelling " \
                    "is deleted and its map reported), set_counts and assign_equipment_set, each one Undo step, " \
                    "refusing programs.single_dwelling and programs.dwelling_across_segments; the programs.zones, " \
                    "programs.dwellings and programs.single_dwelling_preview reads with their findings. Switching " \
                    "Single dwelling in zones.save_segment_settings clears or writes the Segment's Zone assignments " \
                    "and Dwellings in the same Undo step. The proposal participant ph_composer.zones.stage_extension " \
                    "stages a feature's payload on Zones and Segments; save_segment_settings names it for its " \
                    "transition's contributors. An Equipment Set delete with a replacement moves Dwellings to it." },
      { "minor" => 82, "date" => "2026-11-20",
        "change" => "The Zones / Programs view's reads and the library Program on Zones. " \
                    "programs.assign_library_program copies a library Program with its Schedules, or reuses its " \
                    "local copy, through ph_composer.library.copy_into_proposal and assigns it to Zones in one Undo " \
                    "step; the programs feature now requires ph_composer.library. programs.zones answers every " \
                    "Dwelling (dwellings, as programs.dwellings answers them, each with its floor_area_m2 and " \
                    "icfa_m2), each Zone's dwelling_units and missing (why each null people, lighting_w or " \
                    "ventilation_m3h is unknown), and each Building Segment's sums for its heading row." },
      { "minor" => 83, "date" => "2026-11-20",
        "change" => "The Program export. Four export sections, programs.export.rooms, schedules, program_types and " \
                    "set_points, write each exported Zone's ProgramType, People counts, Dwelling and Equipment Set " \
                    "devices and each Building Segment's set points; the programs.zone_assignment and " \
                    "programs.segment extensions are now required, claimed by programs.export.rooms. " \
                    "programs.export_preflight is new, with codes programs.value_missing, " \
                    "programs.set_points_inverted, programs.rule_without_dwelling, programs.counts_missing, " \
                    "programs.equipment_set_non_residential and programs.text_left_out, and the view command " \
                    "programs.locate opens the Zones / Programs view with Zones checked. The Spaces export " \
                    "projection adds each Zone's floor_area_m2 and weighted_area_m2; the certification export " \
                    "section registers its records as its projection." },
      { "minor" => 84, "date" => "2026-11-20",
        "change" => "The Programs tab's reads and a delete with a replacement. programs.delete and " \
                    "equipment_sets.delete with a replacement_id move every Zone assignment and Building Segment " \
                    "setting naming the record to the replacement, through ph_composer.zones.stage_extension, in " \
                    "the same Undo step, and refuse as a Zone write does (target.locked, " \
                    "target.shared_definition). The snapshot sections ph_composer.programs.programs, schedules and " \
                    "equipment_sets carry each collection's all read. A programs.list and programs.all row adds " \
                    "missing: each value its ProgramType would lack, by load and field, as the export preflight " \
                    "reports it." },
      { "minor" => 85, "date" => "2026-11-21",
        "change" => "A Schedule's profile (programs.schedules.profile and each schedules row's profile) adds " \
                    "weekdays, the days its operating day applies on, Monday first. An " \
                    "equipment_sets.device_types field adds applies_when where it means something only under " \
                    "another field's values: a clothes dryer's gas_consumption and gas_efficiency_factor, under " \
                    "dryer_type gas_exhaust_air." },
      { "minor" => 86, "date" => "2026-11-21",
        "change" => "ph_composer.zones.save_segment_settings also emits ph_composer.zones.segment_settings_saving, " \
                    "before it stages the payloads, with building_segment_id and extension_payloads; a Segment's " \
                    "occupancy settings naming an unwritten default Program or Equipment Set store it in the same " \
                    "step." },
      { "minor" => 87, "date" => "2026-11-23",
        "change" => "The ph_composer.mechanical feature and its Ventilator kind (ph_composer.mechanical.ventilator, " \
                    "vnt_). ph_composer.mechanical.ventilators.create, update, duplicate and delete are new, with " \
                    "the reads ventilators.list and ventilators.all, whose rows carry export_ready and " \
                    "export_blockers, and the snapshot section ph_composer.mechanical.ventilators." },
      { "minor" => 88, "date" => "2026-11-23",
        "change" => "What serves each Zone: the extension ph_composer.mechanical.zone_serves on the Zone record, " \
                    "ph_composer.mechanical.serves.assign and serves.clear, the reads serves.list and serves.all " \
                    "with the snapshot section ph_composer.mechanical.serves, and the codes mechanical.slot_filled, " \
                    "zone_unventilated, item_unserved, item_missing and zone_left_out. ventilators.list and " \
                    "ventilators.all rows carry zones and findings; ventilators.delete takes replacement_id, an id " \
                    "or null, and refuses reference.in_use naming the Zones without one." },
      { "minor" => 89, "date" => "2026-11-24",
        "change" => "The Ventilator export: the section ph_composer.mechanical.export.ventilation writes one " \
                    "ventilation system per served Zone and claims ph_composer.mechanical.zone_serves, now " \
                    "required for export. ph_composer.mechanical.preflight is new; mechanical.item_missing blocks " \
                    "export and mechanical.item_across_segments is a new code." },
      { "minor" => 90, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.ventilators.all and .list rows gain balance, the airflow balance over " \
                    "the Zones each Ventilator serves, and ph_composer.mechanical requires ph_composer.programs. " \
                    "ph_composer.mechanical.serves rows gain building_segment, the Segment's name. " \
                    "ph_composer.zones.occurrences is new: every Zone occurrence without its Faces. " \
                    "ph_composer.mechanical.locate is new, and ph_composer.mechanical.preflight rows about a " \
                    "Ventilator or a Zone carry locate." },
      { "minor" => 91, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.hot_water_systems, hot_water_heaters and hot_water_tanks are new, each " \
                    "with list, all, a snapshot section, create, update, duplicate and delete. " \
                    "ph_composer.mechanical.zone_serves moves to schema 2 with the hot_water_system_id slot, and " \
                    "serves rows gain mechanical.zone_no_hot_water. The export section " \
                    "ph_composer.mechanical.export.hot_water is new, and ph_composer.mechanical.preflight adds its " \
                    "rows: mechanical.tank_unslotted, mechanical.hot_water_pooled and the hot water item findings." },
      { "minor" => 92, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.locate takes hot_water_system_ids, hot_water_heater_ids and " \
                    "hot_water_tank_ids, one item kind per request (params.invalid for two), and the preflight's " \
                    "hot water item rows carry it; Hot Water System rows " \
                    "add mechanical.method_not_exported while a piping calculation method is set; the colour mode " \
                    "ph_composer.mechanical.by_hot_water_system is new." },
      { "minor" => 93, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.heat_pumps.outdoor_equipment, indoor_equipment, outdoor_units and " \
                    "indoor_units are new, each with list, all, a snapshot section, create, update, duplicate and " \
                    "delete; ph_composer.mechanical.heat_pumps.blended and its snapshot section heat_pumps_blended " \
                    "are new. ph_composer.mechanical requires ph_composer.climate. " \
                    "ph_composer.mechanical.zone_serves moves to schema 3 with the hp_indoor_unit_ids list slot, " \
                    "and serves.clear takes item_id to take one item out of a slot. The export section " \
                    "ph_composer.mechanical.export.heat_pumps is new, and ph_composer.mechanical.preflight adds its " \
                    "rows: mechanical.hp_climate_missing, hp_unit_unpaired, hp_equipment_incomplete and " \
                    "hp_cooling_over_200kw. ph_composer.mechanical.locate takes hp_outdoor_equipment_ids, " \
                    "hp_outdoor_unit_ids and hp_indoor_unit_ids." },
      { "minor" => 94, "date" => "2026-11-24",
        "change" => "The Building Segment extension ph_composer.mechanical.segment is new (mechanical_cooling, " \
                    "mech_room_temp_c, summer_bypass_mode, ventilation_system_ach, daytime_window_ach and " \
                    "nighttime_window_ach), saved through ph_composer.zones.save_segment_settings and read by the " \
                    "new ph_composer.mechanical.segment.get. The export section " \
                    "ph_composer.mechanical.export.segments is new, and ph_composer.mechanical.preflight adds its " \
                    "rows: mechanical.segment_cooling_mismatch." },
      { "minor" => 95, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.electric_heaters is new, with list, all, a snapshot section, create, " \
                    "update, duplicate and delete. ph_composer.mechanical.zone_serves moves to schema 4 with the " \
                    "heater_ids list slot. The export section ph_composer.mechanical.export.electric_heaters is new " \
                    "and ph_composer.mechanical.preflight adds its rows; ph_composer.mechanical.locate takes " \
                    "electric_heater_ids." },
      { "minor" => 96, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.pumps is new, with list, all, a snapshot section, create, update, " \
                    "duplicate and delete. ph_composer.mechanical.zone_serves moves to schema 5 with the pump_ids " \
                    "list slot. The export section ph_composer.mechanical.export.pumps is new and " \
                    "ph_composer.mechanical.preflight adds its rows, with the new code " \
                    "mechanical.zone_without_spaces; ph_composer.mechanical.locate takes pump_ids. The Spaces " \
                    "export's projection gives each Zone's space_count, with a row for every Zone holding a Space." },
      { "minor" => 97, "date" => "2026-11-24",
        "change" => "ph_composer.mechanical.fans is new, with list, all, a snapshot section, create, update, " \
                    "duplicate and delete. ph_composer.mechanical.zone_serves moves to schema 6 with the fan_ids " \
                    "list slot. The export section ph_composer.mechanical.export.fans is new and " \
                    "ph_composer.mechanical.preflight adds its rows, mechanical.zone_without_spaces among them; " \
                    "ph_composer.mechanical.locate takes fan_ids." },
      { "minor" => 98, "date" => "2026-11-24",
        "change" => "ph_composer.piping is new: the Pipe Type kind, pipe_types.list, pipe_types.all and its snapshot " \
                    "section, and pipe_types.create, pipe_types.update, pipe_types.duplicate and pipe_types.delete, " \
                    "with the code piping.insulation_conductivity_missing." },
      { "minor" => 99, "date" => "2026-11-24",
        "change" => "ph_composer.piping adds Piping groups and pipes: the reference targets " \
                    "ph_composer.piping.group and ph_composer.piping.pipe, groups.create, groups.link, " \
                    "groups.unlink, groups.list, groups.all, " \
                    "pipes.assign, pipes.clear, pipes.selection, pipes.selection_all and its snapshot section, with " \
                    "the codes piping.outside_group, piping.group_in_zone and piping.group_nested. " \
                    "pipe_types.delete moves or nulls the pipes using a type. A Hot Water System delete with a " \
                    "replacement_id, or null, now also moves or clears every other feature's record naming it, " \
                    "through the registered reference retargeters." },
      { "minor" => 100, "date" => "2026-11-24",
        "change" => "ph_composer.piping adds the schedule: ph_composer.piping.schedule (runs by connection with " \
                    "their parents, lengths and findings, totals, each Hot Water System's distribution and " \
                    "recirculation and each Pipe Type's used length, with compact), " \
                    "ph_composer.piping.schedule.details, ph_composer.piping.runs.members, " \
                    "ph_composer.piping.systems and its snapshot section, and the view command " \
                    "ph_composer.piping.runs.locate, with the codes " \
                    "piping.type_missing, piping.group_unlinked, piping.branch_unconnected, piping.twig_unconnected, " \
                    "piping.trunk_without_branches, piping.parent_ambiguous, piping.shared_definition and " \
                    "piping.hidden. pipe_types.list and pipe_types.all rows add used_length_m. A pipe's water_temp_c " \
                    "is 0 to 100. The thermal-bridge chain rule moves to core unchanged." },
      { "minor" => 101, "date" => "2026-11-24",
        "change" => "ph_composer.piping exports its pipes: the export section ph_composer.piping.export.piping adds " \
                    "each Hot Water System's trunks, branches, twigs and recirculation elements to its hot water " \
                    "systems, the query ph_composer.piping.export_preflight lists its checks, and the code " \
                    "piping.system_unexported notes a System whose pipes no exported Zone takes. The schedule's " \
                    "recirculation temperature and hours add runs and pipes in identifier order, as a reloaded " \
                    "honeybee-ph system does." },
      { "minor" => 102, "date" => "2026-11-24",
        "change" => "ph_composer.piping adds the panel's whole schedule read ph_composer.piping.schedule.all, the " \
                    "pipe tool (ph_composer.piping.pipe_tool.state and its snapshot section, the view commands " \
                    "pipe_tool.choose and pipe_tool.stop, and their menu items) and the Colour-by modes " \
                    "ph_composer.piping.by_role and ph_composer.piping.by_type. ph_composer.mechanical." \
                    "hot_water_systems rows drop recirculation, which the piping Systems read gives. Units add " \
                    "hours_per_day." },
      { "minor" => 103, "date" => "2026-11-25",
        "change" => "ph_composer.ducting is new: the Duct Type kind, duct_types.list, duct_types.all and its " \
                    "snapshot section, and duct_types.create, duct_types.update, duct_types.duplicate and " \
                    "duct_types.delete, with the code ducting.insulation_conductivity_missing." },
      { "minor" => 104, "date" => "2026-11-25",
        "change" => "ph_composer.ducting adds Ducting groups and ducts: the reference targets " \
                    "ph_composer.ducting.group and ph_composer.ducting.duct, groups.create, groups.link, " \
                    "groups.unlink, groups.list, groups.all, ducts.assign, ducts.clear, ducts.selection, " \
                    "ducts.selection_all and its snapshot section, with the codes ducting.outside_group, " \
                    "ducting.group_in_zone and ducting.group_nested. duct_types.delete moves or nulls the ducts " \
                    "using a type. A Ventilator delete with a replacement_id, or null, now also moves or clears " \
                    "every other feature's record naming it, through the registered reference retargeters." },
      { "minor" => 105, "date" => "2026-11-25",
        "change" => "ph_composer.piping.groups.create refuses session.inactive for a Model SketchUp is not " \
                    "showing and declares record.unreadable. piping.groups.all and groups.list rows give the " \
                    "write_refusal a link meets, a nested group or one a Zone holds included; pipes.clear checks " \
                    "every removed pipe id against its referrers; a pipe_types.delete with stale expected_values " \
                    "refuses target.changed first." },
      { "minor" => 106, "date" => "2026-11-25",
        "change" => "ph_composer.ducting adds the schedule: ph_composer.ducting.schedule (runs by Ducting group, " \
                    "direction, Duct Type and quantity, each Ventilator's two lengths and each Duct Type's used " \
                    "length, with compact), ph_composer.ducting.schedule.details, ph_composer.ducting.runs.members, " \
                    "ph_composer.ducting.ventilators and its snapshot section, and the view command " \
                    "ph_composer.ducting.runs.locate, with the codes ducting.type_missing, ducting.group_unlinked, " \
                    "ducting.run_missing, ducting.shared_definition and ducting.hidden. duct_types.list and " \
                    "duct_types.all rows add used_length_m. A duct's quantity is at most 10,000." },
      { "minor" => 107, "date" => "2026-11-25",
        "change" => "ph_composer.ducting exports its ducts: the export section ph_composer.ducting.export.ducting " \
                    "appends each Ventilator's Outdoor air and Exhaust air runs to its ventilation systems, a run " \
                    "of quantity N as N elements, the query ph_composer.ducting.export_preflight lists its checks, " \
                    "and the code ducting.ventilator_unexported notes a Ventilator whose ducts no exported Zone " \
                    "takes." },
      { "minor" => 108, "date" => "2026-11-25",
        "change" => "ph_composer.ducting.schedule.all is the panel's whole schedule read, and the Colour-by modes " \
                    "ph_composer.ducting.by_direction and ph_composer.ducting.by_type colour each duct by its " \
                    "direction or Duct Type with legend lengths, quantity applied." },
      { "minor" => 109, "date" => "2026-11-26",
        "change" => "ph_composer.piping.groups.make and ph_composer.ducting.groups.make replace groups.create: they " \
                    "wrap loose lines drawn in the open context, named by edge_paths, in a new group with its " \
                    "linked record, and leave the edit path where it is, since SketchUp deletes an empty Group at " \
                    "commit. pipes.selection, pipes.selection_all, ducts.selection and ducts.selection_all add " \
                    "make_refusal, what groups.make over the selection meets." },
      { "minor" => 110, "date" => "2026-11-27",
        "change" => "groups.make (piping and ducting) names the new group the first free \"Piping group N\" or " \
                    "\"Ducting group N\" and erases, in the same Undo step, each Face the lines alone close; its " \
                    "result adds name and removed_faces. A Face with an unselected Edge still refuses " \
                    "target.wrong_kind. Pipe Types and Duct Types add assigned_color, the next unused colour of the " \
                    "shared categorical ramp, set on create and duplicate; a null color returns to it. " \
                    "ph_composer.ducting.ventilators rows add group_names and group_count. session.busy from " \
                    "ph_composer.context.open and ph_composer.context.root names a native tool by its menu name, " \
                    "or \"A SketchUp tool\". " \
                    "Messages quote a Zone's name after the word Zone." },
      { "minor" => 111, "date" => "2026-11-27",
        "change" => "ph_composer.ducting.ventilators rows add blocking_group_names and blocking_group_count: the " \
                    "Ducting groups whose record fails its schema but still names the Ventilator, over which " \
                    "every delete of it refuses reference.in_use. group_names and group_count no longer list them. " \
                    "When the retargeter of a Ventilator or System delete with replacement_id or null cannot " \
                    "rewrite a group because its record fails its schema, its refusal says to repair the record." },
      { "minor" => 112, "date" => "2026-11-27",
        "change" => "ph_composer.mechanical.preflight and the export note mechanical.zone_without_spaces for an " \
                    "Electric Heater serving an exported Zone with no Spaces, once per heater and never blocking, " \
                    "as for Pumps and Fans. The export section ph_composer.mechanical.export.electric_heaters " \
                    "requires the Spaces export." },
      { "minor" => 113, "date" => "2026-12-03",
        "change" => "ph_composer.zones.inventory reads the whole Zone overview without the Make Zone target. " \
                    "The panel's ph_composer.zones.overview snapshot section uses it." },
      { "minor" => 114, "date" => "2026-12-03",
        "change" => "ph_composer.spaces.volume_context.get reads the active edit path and the Volume status " \
                    "affected by it. The Spaces pane uses it alongside the whole inventory." },
      { "minor" => 115, "date" => "2026-12-03",
        "change" => "ph_composer.mechanical.serves.ventilator_ids reads the distinct Ventilator ids named by " \
                    "Zone occurrences. Ducting Schedule uses it to find which Ventilators serve Zones." },
      { "minor" => 116, "date" => "2026-12-03",
        "change" => "ph_composer.climate.site.get adds true_north_deg. site.true_north.update sets the guarded " \
                    "angle separately from site.update. HBJSON building geometry is oriented to true north." },
      { "minor" => 117, "date" => "2026-12-04",
        "change" => "An annual Hot Water Heater can be saved without total_system_perf_ratio. Hot Water Heater " \
                    "rows add findings. mechanical.hot_water_heater_incomplete identifies the missing ratio and " \
                    "blocks export when the heater's System serves an exported Zone." },
      { "minor" => 118, "date" => "2026-12-04",
        "change" => "Hot Water System records add optional fixture_route_allowances_m. Preflight and the export " \
                    "report summarize them under mechanical.fixture_route_allowances." },
      { "minor" => 119, "date" => "2026-12-04",
        "change" => "Export preflight findings add optional blocks and exporters, lists of exporter names. " \
                    "space.zone_without_spaces and one climate row block metr; climate.missing, " \
                    "mechanical.fan_quantity_not_in_metr and thermal_bridge.quantity_not_in_metr are new, about " \
                    "the METr file alone." },
      { "minor" => 120, "date" => "2026-12-04",
        "change" => "start_export takes exporter (metr): the run also converts its HBJSON to that exporter's file, " \
                    "written beside the pair with the same stem, in a new converting stage; a finding that blocks " \
                    "it refuses export.blocked, a failed conversion still writes the pair and ends " \
                    "export.exporter_failed with outcome.value.exporter, and artifacts adds the file. " \
                    "export_preflight takes exporter: the destination state then covers that file too, and " \
                    "compact's ready needs no finding that blocks it. An exporter name follows one rule, " \
                    "a lowercase letter then lowercase letters, digits or underscores." },
      { "minor" => 121, "date" => "2026-12-05",
        "change" => "ph_composer.zones.faces.locate takes zones, Zone occurrences, in place of faces, and outlines " \
                    "every Face of each, counting the Zone references found and missing. space.zone_without_spaces " \
                    "carries that locate over every occurrence of its Zone, at most 500. export_status adds part " \
                    "exporter, the failure of a run's exporter whole (stage, message, subject and detail), and a " \
                    "task with an exporter names it in exporter." },
      { "minor" => 122, "date" => "2026-12-06",
        "change" => "The hot water export writes a System's piping calculation method, so " \
                    "mechanical.method_not_exported is gone. Hot Water System rows and " \
                    "ph_composer.mechanical.preflight add mechanical.hot_water_method_mixed for Systems of one " \
                    "Building Segment that set different piping calculation methods." },
      { "minor" => 123, "date" => "2026-12-06",
        "change" => "mechanical.zone_without_spaces is gone: the pinned PHX reads a Room's Pumps, Fans and Electric " \
                    "Heaters whether or not it has Spaces. The Pump, Fan and Electric Heater export sections no " \
                    "longer require the Spaces export, and mechanical.fan_quantity_not_in_metr also names a Fan " \
                    "that serves only Zones with no Spaces." },
      { "minor" => 124, "date" => "2026-12-09",
        "change" => "Zone schema 1 and string option inputs (building_segment and level) on ph_composer.zones.update " \
                    "are gone. Zone records and membership stamps require schema 2 or 3, and zones.update, " \
                    "zones.update_field targets and zones.create_segment targets require building_segment_id and " \
                    "level_id in expected_values; zones.update_field.value continues to resolve existing option " \
                    "names. zones.all display and mechanical.serves rows add building_segment_source for unadopted " \
                    "copies." },
      { "minor" => 125, "date" => "2026-12-12",
        "change" => "Catalog record kinds publish home (model or version) in discover and describe. Building " \
                    "Segments, Levels, Zone option settings, Attached zones, Dwellings and installed mechanical " \
                    "equipment belong to the building version; heat pump equipment models and shared catalog " \
                    "definitions stay on the Model." },
      { "minor" => 126, "date" => "2026-12-12",
        "change" => "ph_composer.piping.pipe_types.usage and ph_composer.ducting.duct_types.usage return " \
                    "file-wide usage counts, lengths and affected versions across all Building Versions, while " \
                    "pipe_types and duct_types list and all keep active-version used_length_m." },
      { "minor" => 127, "date" => "2026-12-12",
        "change" => "New ph_composer.building_versions feature adds list, user-only lifecycle actions (duplicate, " \
                    "switch, delete, rename, reorder, set_existing, set_locked) with user_only metadata on " \
                    "describe (refused to agent callers as access.user_required), transition " \
                    "ph_composer.building_versions.paths_changed, and target.locked enforcement across active " \
                    "Locked versions." },
      { "minor" => 128, "date" => "2026-12-12",
        "change" => "First Zone wraps in \"Building\" and migrates version-home records; root zones.make, " \
                    "piping.groups.make, and ducting.groups.make adopt into the active Building Version; new " \
                    "user-only ph_composer.building_versions.adopt_outside groups or adopts outside geometry " \
                    "leaving site Shading outside." },
      { "minor" => 129, "date" => "2026-12-13",
        "change" => "ph_composer.building_versions.list adds lost status; switch adds optional loose_action " \
                    "and erased_loose_count; new user-only rebuild, discard_lost, and finish_native_copy actions " \
                    "plus Scene visibility, lost-version, and native Building Group copy watchers." },
      { "minor" => 130, "date" => "2026-12-16",
        "change" => "The Building Segment extension ph_composer.mechanical.segment_heat_pump is new " \
                    "(heating_coverage, 0 to 1 or null), saved through ph_composer.zones.save_segment_settings and " \
                    "read by the new ph_composer.mechanical.segment_heat_pump.get. A blended heat pump now exports " \
                    "what its Segment's Electric Heaters leave of the space heating, or the share entered, instead " \
                    "of 1.0. ph_composer.mechanical.heat_pumps.blended segments gain building_segment_id and " \
                    "heating_coverage, export result rows gain percent_coverage (heat_pumps) and segment " \
                    "(electric_heaters), and ph_composer.mechanical.preflight adds " \
                    "mechanical.segment_heating_coverage." },
      { "minor" => 131, "date" => "2026-12-16",
        "change" => "In a file with Building Versions, ph_composer.spaces.create places a Space drawn outside every " \
                    "version in the active one, returns adopted_into_version, version_id and version_name, and " \
                    "refuses, as zones.make does, where that version cannot take it. Spaces reads and the export " \
                    "preflight report a Space left outside as space.outside_version, and the new " \
                    "ph_composer.spaces.adopt_outside moves it in." },
      { "minor" => 132, "date" => "2026-12-16",
        "change" => "The Building Segment extension ph_composer.certification.segment gains number_of_floors, a " \
                    "whole number of 1 or more or null, which a payload may leave out; the export writes it to " \
                    "honeybee-ph's num_floor_levels, 1 while null. Building Segments' usage in " \
                    "ph_composer.zones.options reads gains levels, how many Levels their live Zones are on. The " \
                    "new ph_composer.certification.export_preflight warns certification.floors_not_set, and " \
                    "certification export result rows gain name, number_of_floors and number_of_floors_entered." },
      { "minor" => 133, "date" => "2026-12-16",
        "change" => "ph_composer.programs.zones rows and Building Segment sums gain room_floor_area_m2, the area of " \
                    "a Zone's Floor Faces. people and ventilation_m3h now work over it, as the export does, " \
                    "instead of the Spaces' floor_area_m2, and are null with a missing reason where a Zone has no " \
                    "Floor Face to multiply; ventilation_m3h is also null where it has no Spaces. " \
                    "ph_composer.programs.export_preflight adds programs.floor_area_short, and programs rooms export " \
                    "result rows gain name and floor_area_m2." },
      { "minor" => 134, "date" => "2026-12-16",
        "change" => "mechanical.fan_quantity_not_in_metr no longer names a user_defined Fan: the pinned PHX 1.61.22 " \
                    "writes its flow times its quantity. The METr file names the Model's climate, and a Model with " \
                    "no climate in its HBJSON no longer carries honeybee-ph's default climate name, New York." },
      { "minor" => 135, "date" => "2026-12-16",
        "change" => "The Building Segment extension ph_composer.certification.segment takes phius_2024_core and " \
                    "phius_2024_zero as its program, exported as honeybee-ph's and METr's 9 and 10. The default " \
                    "stays phius_2021_core." },
      { "minor" => 136, "date" => "2026-12-16",
        "change" => "A piping run's display_name starts with its Piping group's name, as Unit A Trunk 1, in " \
                    "ph_composer.piping.schedule, findings and the export. Numbers count per group name and role, " \
                    "not per Hot Water System. Identifiers are unchanged." },
      { "minor" => 137, "date" => "2026-12-16",
        "change" => "Each Building Segment exports the source energy and CO2e factors of its certification program, " \
                    "where PHX's defaults were written before: grid electricity is 2.014 for Phius 2024, 1.832 for " \
                    "Phius 2021 and 2.8 for Phius 2018. The extension ph_composer.certification.segment gains a " \
                    "number per fuel to enter in their place and energy_factor_source, each of which a payload may " \
                    "leave out; ph_composer.certification.segment.get adds energy_factors, what the Segment exports; " \
                    "and certification.energy_factor_mismatch and certification.energy_factor_not_published are new." },
      { "minor" => 138, "date" => "2026-12-16",
        "change" => "Hot Water System records add optional fixture_effectiveness (standard_flow, low_flow or " \
                    "user_defined) and fixture_effectiveness_value, above 0 and up to 1. " \
                    "ph_composer.mechanical.hot_water_systems.list and .all and ph_composer.mechanical.preflight add " \
                    "mechanical.hot_water_fixtures_not_exported for a choice WUFI-Passive and METr do not get; " \
                    "mechanical.hot_water_method_mixed also covers Systems of one method with different fixtures; " \
                    "and the export's hot_water rows add segment, piping_calc_method, the fixtures written and " \
                    "fixture_choice." },
      { "minor" => 139, "date" => "2026-12-16",
        "change" => "Ventilator records add optional has_summer_bypass, whether the unit has a summer bypass; one " \
                    "with no value exports as having one. The export's ventilation rows add has_summer_bypass as " \
                    "written and summer_bypass_entered. The Building Segment's summer_bypass_mode is unchanged, and " \
                    "is described as the summer heat recovery mode it is." },
      { "minor" => 140, "date" => "2026-12-16",
        "change" => "ph_composer.zones.solve_adjacency cuts concave Faces and Faces with holes, and makes one pair " \
                    "per separate region two Faces share, so pair_ids can hold several for two Faces. " \
                    "adjacency.unsupported_shape findings gain area_m2 where the Faces overlap. " \
                    "geometry.split_failed names the Zones and Faces in its message and carries their references " \
                    "as zones and faces in its detail. adjacency_state stays current when a straight edge of a " \
                    "paired Face gains or loses a vertex, except for a pair solved earlier on a Face that already " \
                    "had one." },
      { "minor" => 141, "date" => "2026-12-16",
        "change" => "Hot Water Heater records of variant electric add optional efficiency_rating (ef, uef_tank or " \
                    "uef_tankless) and efficiency_rating_value, above 0 and up to 1, and Heater rows add rated, the " \
                    "EF and performance ratio they export. Such a heater exports as honeybee-ph's user-defined one, " \
                    "with its Building Segment's grid electricity factors; mechanical.hot_water_factors_differ " \
                    "blocks one that serves Segments with different factors. The export's hot_water rows add " \
                    "rated_heaters, and ph_composer.mechanical requires ph_composer.certification." },
      { "minor" => 142, "date" => "2026-12-16",
        "change" => "An Assembly's exterior_condition may be Surface, an interior Assembly with an indoor film on " \
                    "both sides. ph_composer.climate.folders.add needs the dataset name. space.offset_from_zone " \
                    "allows the thickest Assembly on the Zone's Wall Faces, or 0.5 m where none is known. " \
                    "ph_composer.zones.faces.assembly_choices rows add total_thickness_mm, the Zones section's " \
                    "projection adds each Zone's wall_thickness_m, and the Assemblies section registers a projection " \
                    "of each Assembly's thickness." },
      { "minor" => 143, "date" => "2026-12-16",
        "change" => "The Building Segment extension ph_composer.mechanical.segment_heat_pump adds dehumidification " \
                    "(true by default) and dehumidification_cop (above 0, at most 20, or null for Phius's 1.2); " \
                    "a payload without them stays valid and reads the defaults. A blended heat pump that cools now " \
                    "exports dehumidification, at a COP of 1.2 unless one is entered, where it exported none: " \
                    "existing Models whose heat pumps cool change. ph_composer.mechanical.heat_pumps.blended gives " \
                    "it as result.export.dehumidification, and the export's heat_pumps rows add " \
                    "dehumidification_used, dehumidification_cop and dehumidification_cop_entered." },
      { "minor" => 144, "date" => "2026-12-16",
        "change" => "ph_composer.programs.zones Zone rows add room_volume_m3, the volume the Zone's exported Faces " \
                    "enclose when they close as one solid within 1 cm (null otherwise, with its reason in missing), " \
                    "and ventilation_m3h works air changes over it rather than the Spaces' net volume; Segment sums " \
                    "add room_volume_m3. ph_composer.zones.faces.all adds zone_volumes. The preflight warning " \
                    "programs.zone_volume_open names Zones whose Program sets air changes and whose Faces do not " \
                    "close. The export's programs.export.rooms is section version 3: records add volume_m3, and " \
                    "result rows add volume_m3 (the Room as read back) and panel_volume_m3. Exported airflows do " \
                    "not change." },
      { "minor" => 145, "date" => "2026-12-16",
        "change" => "ph_composer.windows.units.place takes placements, a list of 1 to 100 Windows each with host, " \
                    "type_id, anchor, offsets and optional user_data, in place of one Window's params, and answers " \
                    "unit_ids in list order. ph_composer.windows.units.move is new: moves lists 1 to 100 placed " \
                    "Windows, each with offsets (x_m, y_m or both) for its own anchor on the Face it is glued to, " \
                    "and writes only their transforms. Each writes all of its rows in one Undo step or none; a " \
                    "refusal's detail.refused lists every refused row as index, code and message, with overlaps " \
                    "naming the other row of an overlapping pair, and its code is the first refused row's." },
      { "minor" => 146, "date" => "2026-12-16",
        "change" => "ph_composer.project is new: ph_composer.project.details.get answers the building's name and " \
                    "address and the client's, owner's and designer's names and contact details, the only query " \
                    "that does, and details.update sets any of them, answering the names of the entered fields. " \
                    "Every export carries them on honeybee-ph's project team in the section " \
                    "ph_composer.project.export.details, whose result names the fields written." },
      { "minor" => 147, "date" => "2026-12-16",
        "change" => "ph_composer.programs.zones works a Program's lighting density over each Zone's icfa_m2, the " \
                    "area Phius and METr apply it to, not its Spaces' floor_area_m2, so lighting_w and the Segment " \
                    "sums change where a Space is weighted. The export still writes the density as entered." },
      { "minor" => 148, "date" => "2026-12-16",
        "change" => "A Building Segment holds up to three foundation interfaces (heated_basement, slab_on_grade, " \
                    "suspended_floor), the extension ph_composer.foundation_interface.segment, written through " \
                    "ph_composer.zones.save_segment_settings. ph_composer.foundation_interface.segment.get reads " \
                    "them with what each exports; ph_composer.foundation_interface.export_preflight warns " \
                    "foundation_interface.missing, foundation_interface.value_missing and " \
                    "foundation_interface.no_ground. The export adds the section " \
                    "ph_composer.foundation_interface.export.interfaces." },
      { "minor" => 149, "date" => "2026-12-16",
        "change" => "ph_composer.project.details gains project_name, building_year_constructed (a whole number from " \
                    "1000 to 9999), owner_is_client (true or null) and designer_license_number, each null until " \
                    "entered. The export writes them to METr's pN, bYCon, oIsC and rLic through the pinned PHX " \
                    "1.61.25 and honeybee-ph 1.33.88, and the last three to WUFI-Passive, which has no project name." },
      { "minor" => 150, "date" => "2026-12-16",
        "change" => "A blank foundation interface value follows the Model at every export: floor area, floor U-value " \
                    "and exposed perimeter for every type, and a heated_basement's depth and wall U-value, with its " \
                    "area and perimeter measured inside its walls. ph_composer.foundation_interface.segment.suggest " \
                    "answers those values for a Segment and a list of types, with a reason for each one not found. " \
                    "An export record's sources may be model, and value_missing gives the reasons." },
      { "minor" => 151, "date" => "2026-12-17",
        "change" => "ph_composer.programs.segment takes average_occupants and average_occupants_source, optional, " \
                    "for a non-residential Building Segment's average occupants over 24 hours (Phius Occupant " \
                    "Quantity) and where they come from. programs.export.set_points (version 2) writes the average " \
                    "to honeybee-ph 1.33.89's BldgSegment.average_occupants, which PHX 1.61.26 writes, rounded, as " \
                    "METr's nOcc and WUFI-Passive's OccupantQuantityUserDef; the source stays in the Model. A " \
                    "non-residential Segment with Zones and no average warns programs.average_occupants_missing." },
      { "minor" => 152, "date" => "2026-12-17",
        "change" => "ph_composer.foundation_interface.segment.suggest and the foundation export preflight read the " \
                    "Zones alone: unreadable names a refusal inside a Zone, and one elsewhere in the Model leaves " \
                    "the values as they are." },
      { "minor" => 153, "date" => "2026-12-17",
        "change" => "Multifamily lighting and plug loads, records and reads: the Building Segment extension " \
                    "ph_composer.programs.multifamily_loads and the Space extension ph_composer.programs.common_area " \
                    "(both required, claimed by programs.export.rooms, which reads them and exports nothing new); " \
                    "ph_composer.programs.common_areas.assign, through Spaces' new proposal participant " \
                    "ph_composer.spaces.stage_extension; and the reads " \
                    "ph_composer.programs.multifamily_loads.get and ph_composer.programs.common_areas.list." },
      { "minor" => 154, "date" => "2026-12-17",
        "change" => "ph_composer.foundation_interface.segment.suggest answers ground (the Segment's Ground Face, " \
                    "floor and Wall counts and Ground floor area), with no types too; each foundation_interface " \
                    "export_preflight row carries a locate, the new view command " \
                    "ph_composer.foundation_interface.locate, which opens the Segment's settings dialog." },
      { "minor" => 155, "date" => "2026-12-17",
        "change" => "The Program export writes a residential Building Segment's multifamily lighting and plug loads " \
                    "on the Multifamily method: programs.export.rooms (version 4) leaves out the four Phius " \
                    "single-family devices and puts the loads on the Segment's first Zone as user-defined annual " \
                    "devices, with multifamily and plug_load_w on its Rooms; programs.export.set_points (version 3) " \
                    "carries the loads for the report; ph_composer.programs.export_preflight adds six " \
                    "programs.multifamily_ warnings." },
      { "minor" => 156, "date" => "2026-12-17",
        "change" => "The certification payload may hold the Phius performance limits: limits_from (entered or " \
                    "climate_data), four space conditioning limits in SI, a source energy limit per person or per " \
                    "floor area, and a note for each; ph_composer.certification.segment.get answers limits; " \
                    "certification.export.segments (version 4) carries them to METr and WUFI-Passive; the export " \
                    "preflight warns certification.limits_not_entered and certification.limits_calculated." },
      { "minor" => 157, "date" => "2026-12-17",
        "change" => "ph_composer.programs.common_areas.list also answers each Space's zone_path and defaults, each " \
                    "Zone occurrence's status and sums and each Building Segment's sums, and is the snapshot section " \
                    "ph_composer.programs.common_areas; ph_composer.programs.multifamily_loads.get answers " \
                    "automatic_method." },
      { "minor" => 158, "date" => "2026-12-17",
        "change" => "Photovoltaic Arrays: the kind ph_composer.mechanical.photovoltaic (pva_) with capacity_kw, " \
                    "annual_production_kwh and utilization_factor, each blank until typed; the Building Segment " \
                    "extension ph_composer.mechanical.segment_photovoltaics; ph_composer.mechanical.photovoltaics." \
                    "list, all (also the snapshot section), create, update, duplicate, delete and assign; the export " \
                    "section mechanical.export.photovoltaics; and the mechanical preflight warnings " \
                    "mechanical.pv_incomplete, pv_capacity_missing and pv_unassigned and the blocking " \
                    "mechanical.pv_across_segments." },
      { "minor" => 159, "date" => "2026-12-17",
        "change" => "ph_composer.mechanical.locate takes photovoltaic_ids, and a mechanical preflight row about a " \
                    "readable photovoltaic Array carries locate with it, opening the panel's Photovoltaics table." },
      { "minor" => 160, "date" => "2026-12-17",
        "change" => "Split walls at grade, the read: ph_composer.zones.grade.plan answers which Outdoors and Ground " \
                    "walls a height or a selected surface would cut, make wholly Ground or Outdoors, or leave whole " \
                    "and why, with a summary and a page of walls; ph_composer.zones.grade.get answers the saved " \
                    "grade. The Face value grade and the codes grade.*." },
      { "minor" => 161, "date" => "2026-12-17",
        "change" => "Photovoltaic Arrays take location (on_site, off_site), onsite_method (entered, calculator) and " \
                    "offsite_kind (owned, community, virtual_ppa, recs); credited_kwh is null where METr works " \
                    "the credit out. The export section moves to version 2 with the three choices and their METr " \
                    "option numbers, and the preflight adds mechanical.pv_offsite_core and " \
                    "mechanical.pv_utilization_method." },
      { "minor" => 162, "date" => "2026-12-17",
        "change" => "ph_composer.windows.export_preflight warns window_type.install_depth_zero once, without " \
                    "blocking, counting the exported Window Types whose install depth in use is 0." },
      { "minor" => 163, "date" => "2026-12-17",
        "change" => "ph_composer.zones.grade.split cuts every Outdoors and Ground wall a grade crosses, Ground below " \
                    "and Outdoors above, in one Undo step; a Face paired by Solve loses grade." },
      { "minor" => 164, "date" => "2026-12-17",
        "change" => "assemblies and window_types are library kinds, naming their products as dependencies; " \
                    "psi_install_types rows take an optional is_default." },
      { "minor" => 165, "date" => "2026-12-17",
        "change" => "ph_composer.zones.grade.plan and .split join the pieces of an earlier cut and cut them at the " \
                    "new grade; a row's joins lists a joined wall's pieces; reason grade.line_assigned." },
      { "minor" => 166, "date" => "2026-12-17",
        "change" => "A file library reads the registered file format ph_composer.navigator_project.project_file; " \
                    "ph_composer.library.providers.replace_file points one at a newer file of the same library." },
      { "minor" => 167, "date" => "2026-12-17",
        "change" => "ph_composer.zones.grade.selection, .show, .hide and .select_ground are new; grade.get answers " \
                    "surface_label; grade.plan takes results and counts changes." },
      { "minor" => 168, "date" => "2026-12-17",
        "change" => "ph_composer.library.compare gives each library row its state against the Model and " \
                    "ph_composer.library.import imports chosen rows in one Undo step; resolution compares only the " \
                    "fields a row gives, and replacements write only those; library.comparison_changed." },
      { "minor" => 169, "date" => "2026-12-17",
        "change" => "ph_composer.zones.grade.select_ground answers not_selected." },
      { "minor" => 170, "date" => "2026-12-17",
        "change" => "ph_composer.programs.segment removes average_occupants and average_occupants_source, " \
                    "retires programs.average_occupants_missing, and programs.export.set_points (version 4) " \
                    "drops average_occupants; PHX 1.61.27 derives a non-residential Segment's occupant " \
                    "quantity from its Rooms' occupancy Programs instead (honeybee-ph 1.33.90)." },
      { "minor" => 171, "date" => "2026-12-17",
        "change" => "Ventilator records remove has_summer_bypass (retired on read, refused on write) and " \
                    "mechanical.export.ventilation (version 2) drops has_summer_bypass and summer_bypass_entered; " \
                    "PHX 1.61.28 derives WUFI NoSummerBypass and METr noSByP from the Building Segment's " \
                    "summer_bypass_mode instead (honeybee-ph 1.33.91)." },
      { "minor" => 172, "date" => "2026-12-18",
        "change" => "ph_composer.windows.units.list and .all add offsets (x_m and y_m in the host Face's placement " \
                    "frame for each Window's own anchor, or null when unhosted, missing its Type or off the Face's " \
                    "plane), and ph_composer.windows.units.detail accepts path [\"offsets\"]." },
      { "minor" => 173, "date" => "2026-12-18",
        "change" => "ph_composer.piping.pipes.assign and pipe_tool.choose take optional tap_name on twig pipes, " \
                    "ph_composer.piping.pipes.set_tap sets or clears tap_name on explicit twig Edges, named twigs " \
                    "and sole-twig branches take the tap name (with T on the twig), and conflicting edge names in " \
                    "one twig emit piping.tap_name_mixed." },
      { "minor" => 174, "date" => "2026-12-18",
        "change" => "ph_composer.zones.grade.select_ground counts walls whose Face reference did not resolve " \
                    "in unresolved, apart from not_selected." },
      { "minor" => 175, "date" => "2026-12-18",
        "change" => "ph_composer.climate.site.apply_to_sketchup_preview and " \
                    "ph_composer.climate.site.apply_to_sketchup are new: preview and apply the Site's location, " \
                    "hours from UTC (when set) and true north (converted from CCW to SketchUp's clockwise " \
                    "NorthAngle) to SketchUp's ShadowInfo and GeoReference in one self-restoring Undo step." },
      { "minor" => 176, "date" => "2026-12-18",
        "change" => "ph_composer.zones.faces.geometry is new: Face geometry, classification, Zone volumes " \
                    "and Assembly usage without reading Assembly or Material catalogs." },
      { "minor" => 177, "date" => "2026-12-18",
        "change" => "ph_composer.zones.draw and ph_composer.spaces.draw are new: draw up to 100 Zone prisms " \
                    "or Space floors from simple 2D plan outlines in one Undo step, all or none, creating " \
                    "the first Building Version when zones.draw runs on an unversioned Model." },
      { "minor" => 178, "date" => "2026-12-19",
        "change" => "The ph_composer.underlays feature declares the underlay.* codes. A Group carrying its mark is " \
                    "passed by, unread, by every scan, export and copy watch; context.children lists it with its " \
                    "record and solid false; a grade surface on one refuses grade.surface_invalid." },
      { "minor" => 179, "date" => "2026-12-19",
        "change" => "ph_composer.underlays.files.choose, import, mark, fit, place, rename, remove, list, " \
                    "edges.list, selection, set_visible and locate are new: import a chosen DXF or DWG as a " \
                    "locked, tagged underlay in one Undo step, or mark a Group of Edges as one, then place it by " \
                    "two points. ph_composer.locations.approve_file's picker also offers DXF and DWG drawings." },
      { "minor" => 180, "date" => "2026-12-19",
        "change" => "ph_composer.underlays.point_tool.start and point_tool.stop are new view commands, with " \
                    "point_tool.state and the point_tool snapshot section: the two points the Place step picks on " \
                    "a drawing or in the Model; point_tool.stop takes the run it ends. A placed row of " \
                    "ph_composer.underlays.list gives placement.point_2_off_m when point 2 landed over 1.6 mm " \
                    "from its target. The CAD Underlays… menu item opens the panel's dialog." },
      { "minor" => 181, "date" => "2026-12-19",
        "change" => "ph_composer.underlays.grid.get, grid.update, grid.check, grid.locate and grid.clear_locate " \
                    "are new: read and replace the project's grid lines and height lines in one Undo step, check " \
                    "placed underlays against them, worst result per drawing, and draw one line of the result in " \
                    "the viewport. Each ph_composer.underlays.list row and grid.check entry gives drawing_state, " \
                    "which changes when the drawing may have moved or changed. The underlays feature now " \
                    "requires ph_composer.zones." },
      { "minor" => 182, "date" => "2026-12-20",
        "change" => "ph_composer.certification.segment and segment.get add certified (boolean, default true; " \
                    "missing means true) and certification.export.segments moves to version 5 carrying certified. " \
                    "ph_composer.zones.export.zones adds shared_segment_boundaries (segment_a_export_identifier, " \
                    "segment_b_export_identifier, face_count, gross_area_m2)." },
      { "minor" => 183, "date" => "2026-12-20",
        "change" => "ph_composer.zones.export.zones adds segment_shading (export_identifier, name, " \
                    "shade_component_name, face_count, gross_area_m2), empty for single-Segment Models. " \
                    "PHX 1.61.31 adds each other Building Segment's Outdoors non-AirBoundary Faces as an " \
                    "opaque shading component (<OtherSegment> Shading) in WUFI-Passive and METr Variants; " \
                    "the Export report's Shading section lists them." },
      { "minor" => 184, "date" => "2026-12-22",
        "change" => "Exports are written by honeybee-ph 2.0.3 and PHX 2.1.3. The HBJSON holds each Building Segment, " \
                    "foundation and mechanical system once (properties.ph.building_segments, format_version 2), " \
                    "Rooms name them by identifier, and thermal bridges belong to Rooms. METr and WUFI-Passive " \
                    "leave out a Building Segment with certified false, which still shades the others; " \
                    "certification.none_certified is new and blocks METr when no exported Building Segment is " \
                    "certified. thermal_bridge.quantity_not_in_metr is removed, since METr now gets length times " \
                    "quantity. mechanical.fan_quantity_not_in_metr stays: METr gets one range hood and one dryer per " \
                    "Building Segment, at the average flow of one Fan. piping.schedule rounds recirculation hours " \
                    "to the nearest hour, where it truncated them. space.zone_without_spaces, space.empty and " \
                    "space.volume_empty block METr, and mechanical.fan_quantity_not_in_metr warns, for certified " \
                    "Building Segments only. A run refused as a whole reports why as a blocking finding." },
      { "minor" => 185, "date" => "2026-12-23",
        "change" => "export_preflight lists a contributor's declared refusal, such as record.unreadable for a Zone " \
                    "record that cannot be read, as one blocking finding in that contributor's section and goes on " \
                    "to the others, where it ended at the first. A session.* refusal still ends it. " \
                    "ph_composer.certification.export_preflight and " \
                    "ph_composer.foundation_interface.export_preflight declare record.unreadable, " \
                    "target.wrong_kind and validation.failed. A started export still fails on such a refusal before " \
                    "translation, which export_status reports." },
      { "minor" => 186, "date" => "2026-12-23",
        "change" => "A started export stops on any preflight finding with blocks_export: export_status reports it " \
                    "refused with export.blocked and those findings, before translation and with nothing written. " \
                    "A Zone on a component (zone.component) or a Model with no Zone (zone.none) no longer writes a " \
                    "file, and a condition the run reported as a failure under its own code, such as " \
                    "face.unclassified, is now a finding with that code. The task keeps the findings that stopped " \
                    "it, or that block its exporter's file, for part findings and the diagnostics counts." },
      { "minor" => 187, "date" => "2026-12-23",
        "change" => "A record stored on an entity whose text is JSON but not an object, such as [] or null, reads " \
                    "as record.unreadable, as text that is not JSON does. A read that met such a Zone or Face " \
                    "record failed with operation.failed, refused validation.failed for a JSON string, or took " \
                    "false or null for no record. export_preflight failed on the first of these and now lists " \
                    "each as a blocking finding beside the others." },
      { "minor" => 188, "date" => "2026-12-24",
        "change" => "An export and its preflight pass by a Group or component that holds no PH-Composer record at " \
                    "any depth and has none on a container above it, such as an imported drawing. Its Faces and " \
                    "Edges are not in the snapshot an export contributor reads, and geometry.invalid no longer " \
                    "refuses the export for one of them. The file is the same. What is inside a Zone, or under a " \
                    "shading mark, is read as before." },
      { "minor" => 189, "date" => "2026-12-24",
        "change" => "Two exports of an unchanged Model by one build write the same HBJSON bytes. The identifiers " \
                    "honeybee-ph makes up inside a Building Segment and the project team are derived from the " \
                    "Segment's export identifier and the object's place, and the Energy collections are sorted by " \
                    "identifier. No field is added or removed. A METr file still carries the date it was converted." },
      { "minor" => 190, "date" => "2026-12-24",
        "change" => "start_export and export_preflight take exporter wufi: the run also converts its HBJSON to a " \
                    "WUFI-Passive file, name.wufi.xml, beside the pair, as metr does for METr. Every finding that " \
                    "named metr in blocks or exporters names wufi as well: space.zone_without_spaces, space.empty, " \
                    "space.volume_empty, climate.site_not_set, climate.incomplete, climate.missing, " \
                    "certification.none_certified and mechanical.fan_quantity_not_in_metr. " \
                    "certification.program_not_in_wufi is new, a warning about the WUFI-Passive file alone: a " \
                    "Building Segment on Phius 2024 CORE or ZERO is written there as the 2021 program of the same " \
                    "level." },
      { "minor" => 191, "date" => "2026-12-24",
        "change" => "The export sections ph_composer.windows.export.doors and " \
                    "ph_composer.windows.export.opaque_installs are new, for Window Type elements that export as " \
                    "opaque Doors with their installation thermal bridges. No element can be opaque yet, so both " \
                    "are empty and the file is the same." },
      { "minor" => 192, "date" => "2026-12-24",
        "change" => "A Window Type element may hold export_as (window, opaque_door, through_wall_equipment or " \
                    "opaque_panel; absent is window) and opaque (u_source, rated_u_w_m2k, equipment_u_w_m2k), which " \
                    "ph_composer.windows.types.grid.set_element_export sets. An opaque element exports as an opaque " \
                    "honeybee Door, taken out of its host Face's area, with its installation psi-values as thermal " \
                    "bridges. A Type's thermal read totals its windows and its opaque elements apart " \
                    "(opaque_area_m2, h_opaque_w_k, h_opaque_install_w_k, u_opaque_w_m2k, u_opaque_effective_w_m2k), " \
                    "and an element's gives its export_as and u_source. The Face area reads give " \
                    "opaque_element_area_m2. The findings window_type.opaque_u_missing and " \
                    "window_type.opaque_panel_transmits block export, and window_type.equipment_u_low warns. A " \
                    "window_types library row may carry both fields. A Model with no opaque element exports the " \
                    "same file." },
      { "minor" => 193, "date" => "2026-12-24",
        "change" => "ph_composer.library.import takes keep_local with an assignment on a same or link row, so a " \
                    "record already here can be made the Model's default installation in the import's Undo step. " \
                    "ph_composer.library.providers says which libraries providers.replace_file takes, as " \
                    "replaceable." },
      { "minor" => 194, "date" => "2026-12-24",
        "change" => "ph_composer.windows.units.lites.list and .all are new: each glazed element of each placed " \
                    "Window with its world outline, area, Uw without installation losses, Ug and Frame values. " \
                    "ph_composer.zones.faces.floors.list, .all and .detail are new: each Face classified as Floor " \
                    "with its world outline, the detail in fragments. ph_composer.spaces.floor_segments.all is new: " \
                    "every Space's Floor Segments with their outlines, Space and Zone. A Frame, and a frames " \
                    "library row, may hold frsi, its temperature factor from 0 to 1. A Frame without one keeps its " \
                    "library fingerprint and may replace one that has it." },
      { "minor" => 195, "date" => "2026-12-24",
        "change" => "ph_composer.window_comfort.lites.list and .all are new: each lite of each placed Window checked " \
                    "against Phius's window comfort and condensation criteria, with its head height, the U-value " \
                    "allowed there, its temperature factors, a result and a reason for each, and the Model's counts " \
                    "and inputs. ph_composer.windows.units.lites.all also answers units: each placed Window with its " \
                    "Type, its Zone and its extension data. ph_composer.window_comfort.settings.get and .update hold " \
                    "the required temperature factor. The extension ph_composer.window_comfort.unit on a Window " \
                    "holds what is entered for each lite, written with ph_composer.windows.units.update_metadata; " \
                    "export leaves it out with export.metadata_omitted." },
      { "minor" => 196, "date" => "2026-12-25",
        "change" => "A handler or step that raises a ScriptError, such as NotImplementedError or LoadError, or a " \
                    "SystemStackError answers failed with operation.failed, or operation.rollback_unverified when " \
                    "the rollback could not be checked, as any other unexpected error does. The exception reached " \
                    "the caller before, the operation stayed open and a retry answered request.pending." },
      { "minor" => 197, "date" => "2026-12-25",
        "change" => "A library provider or connection that raises a ScriptError, such as LoadError, or a " \
                    "SystemStackError answers the same library code or state as when it raises any other error; it " \
                    "could answer operation.failed before. An action whose handler rescues such an exception from a " \
                    "participant, a reference retargeter, a transition contributor or a library callback answers " \
                    "operation.failed and commits nothing; it committed an incomplete change before. An export " \
                    "whose contributor raises one ends with export.failed; its task never ended before." },
      { "minor" => 198, "date" => "2026-12-27",
        "change" => "A change whose step raises while its affected references are read is rolled back and answers " \
                    "operation.failed; it was committed before and answered effect unknown. A step whose " \
                    "description, or a scope whose unchanged-data reading, raises before the operation opens " \
                    "answers effect none, as a handler that raises does; it answered " \
                    "operation.rollback_unverified and effect unknown before. A refusal whose detail cannot be " \
                    "copied keeps its code, with detail null." },
      { "minor" => 199, "date" => "2026-12-27",
        "change" => "A change whose operation SketchUp refuses to start answers operation.failed with effect " \
                    "none. It answered effect rolled_back before, or operation.rollback_unverified with effect " \
                    "unknown when the Model could not be checked, though nothing had opened." },
      { "minor" => 200, "date" => "2026-12-28",
        "change" => "ph_composer.underlays.mark takes an optional source, the file_name and source_sha256 of the " \
                    "drawing the Group came from, and ph_composer.underlays.list returns source_sha256." },
      { "minor" => 201, "date" => "2026-12-28",
        "change" => "ph_composer.underlays.split is new: it replaces an underlay that holds several views with one " \
                    "underlay a view. ph_composer.underlays.edges.list takes the corners of box_m in either order." },
      { "minor" => 202, "date" => "2026-12-28",
        "change" => "ph_composer.underlays.point_tool.start takes the purpose corners: two opposite corners of a box " \
                    "on one underlay, as split takes box_m." },
      { "minor" => 203, "date" => "2026-12-28",
        "change" => "ph_composer.underlays.list answers a bounded page and takes limit and cursor, with total and " \
                    "next_cursor beside the rows; it returned every underlay in one answer before. " \
                    "ph_composer.underlays.all is new: every row in one unbounded read." },
      { "minor" => 204, "date" => "2026-12-29",
        "change" => "ph_composer.zones.update_field takes a Level or a Building Segment by its id as well as by its " \
                    "name. A value that is not one existing option still refuses reference.invalid, and the message " \
                    "now says that an id or a name is expected; a number refuses the same way instead of failing " \
                    "with operation.failed." },
      { "minor" => 205, "date" => "2027-01-01",
        "change" => "Exports ship honeybee-ph 2.0.27 and PHX 2.1.117. FaceSection accepts section version 3 with " \
                    "optional opaque_shading_factor (0..1) on Outdoors opaque Faces, reporting " \
                    "opaque_shading_factors for reload conformance and writing METr shadeC without silently " \
                    "dropping zero or merging distinct factors. METr attached zones now receive their " \
                    "temperature reduction factor (TRedUD)." },
      { "minor" => 206, "date" => "2027-01-01",
        "change" => "Face records gain optional opaque_shading_factor (0..1) for Outdoors opaque Faces (Wall, " \
                    "RoofCeiling, Floor). ph_composer.zones.faces.classify accepts intent.opaque_shading_factor " \
                    "(keep, set, clear), refusing an entire batch with face.opaque_shading_ineligible before " \
                    "writing if any target is ineligible. Reclassifying an Outdoors Face to an ineligible " \
                    "boundary preserves the stored value with a non-blocking face.opaque_shading_ignored finding " \
                    "and omits it from export; Solve adjacencies strips it on paired Surface Faces and Split " \
                    "walls at grade strips it on below-grade pieces. ph_composer.zones.faces.export.faces " \
                    "emits section version 3." },
      { "minor" => 207, "date" => "2027-01-01",
        "change" => "ph_composer.zones.export_preflight warns zone.not_closed (non-blocking, with locate over the " \
                    "Zone's Faces) when an exported Zone's written Faces do not close as one solid within 1 cm " \
                    "(EnclosedVolume), and declares geometry.invalid among its refusals." },
      { "minor" => 208, "date" => "2027-01-01",
        "change" => "ph_composer.zones.export_preflight warns adjacency.unpaired (non-blocking, naming both Zones " \
                    "and carrying locate over both) when two exported Zones have touching Faces that Solve " \
                    "adjacencies would pair now, excluding Faces classified as Adiabatic or AttachedZone." },
      { "minor" => 209, "date" => "2027-01-01",
        "change" => "ph_composer.zones.export_preflight warns zone.exploded (non-blocking) for exploded Zones " \
                    "whose stamped Faces remain outside any live Zone, and offers an unchecked " \
                    "ph_composer.zones.restore preflight repair when eligible." },
      { "minor" => 210, "date" => "2027-01-01",
        "change" => "Model-scoped SketchUp tag and tag-folder exclusion (ph_composer.excluded_tags): " \
                    "excluded_tags.get (and snapshot section ph_composer.excluded_tags.summary), excluded_tags.tags, " \
                    "excluded_tags.suggest, excluded_tags.set, excluded_tags.dismiss_suggestion, " \
                    "excluded_tags.locate, preflight contributor excluded_tags.export_preflight and code " \
                    "excluded_tags.holder_kept." },
      { "minor" => 211, "date" => "2027-01-02",
        "change" => "ph_composer.zones.faces.split_at_height cuts chosen Wall Faces at one or more heights while " \
                    "keeping each piece's boundary condition, Assembly and data, moves or removes earlier height " \
                    "cuts in one Undo step, adds the optional Face value height_cut ({ cut_id, band }) and " \
                    "declares face.cut_component_crossed, face.cut_line_assigned, face.cut_touches_zone, " \
                    "face.cut_wall_hole and face.cut_wall_level." }
    ].freeze
    # A mutation's `request` envelope.
    REQUEST_SCHEMA = {
      "type" => "object", "additionalProperties" => false, "required" => %w[sequence expected_revision],
      "properties" => {
        "sequence" => { "type" => "integer", "minimum" => 1,
                        "description" => "This caller's mutation count from 1; a retry repeats it." },
        "expected_revision" => { "type" => "integer", "description" => "The revision the caller last read." },
        "proposal_digest" => { "type" => %w[string null], "description" => "From a preview of the same change." }
      }
    }.freeze

    module_function

    # Versions, open Model sessions and everything registered, by name. Full schemas come from
    # `describe`, so discovery stays small however many operations are installed. `common_refusals`
    # holds the codes every operation of a kind can answer, once (shell/refusals.rb). Like `describe`,
    # it answers with a copy: a caller that edits what it was given changes nothing registered.
    def discover
      registry = Registry.current
      DeepCopy.call(
        "api" => { "major" => MAJOR, "minor" => MINOR },
        "schemas" => { "outcome" => Outcome::SCHEMA, "request" => REQUEST_SCHEMA },
        "extension" => { "id" => EXTENSION_ID, "version" => VERSION },
        "contract_versions" => [Declarations::CONTRACT_VERSION],
        "capabilities" => CallerRegistry::CAPABILITIES,
        "common_refusals" => Refusals::COMMON,
        "refusal_documentation" =>
          "https://github.com/ph-composer/ph-composer-skp/blob/main/context/CONTRACTS.md#outcomes-and-codes",
        "tasks" => { "export" => { "preflight" => "export_preflight", "start" => "start_export",
                                   "status" => "export_status", "cancel" => "cancel_export",
                                   "latest" => "latest_export", "retention_limit" => Export::Tasks::LIMIT,
                                   "retention_seconds" => Export::Tasks::RETENTION_SECONDS } },
        "sessions" => Sessions.all.map { |session| session_summary(session) },
        "features" => registry.features.values.map do |feature|
          { "id" => feature.id, "contract_version" => feature.contract_version, "requires" => feature.requires }
        end,
        "queries" => registry.queries.values.map { |query| summary(query) },
        "view_commands" => registry.view_commands.values.map { |command| summary(command) },
        "setup_commands" => registry.setup_commands.values.map { |command| summary(command) },
        "file_exports" => registry.file_exports.values.map { |command| summary(command) },
        "actions" => registry.actions.values.map do |action|
          summary(action).merge("side_effects" => action.side_effects)
        end,
        # Steps an action of a dependent feature composes into its own proposal; no client calls one.
        "participants" => registry.proposal_participants.values.map { |participant| summary(participant) },
        "record_kinds" => registry.record_kinds.values.map do |kind|
          { "id" => kind.id, "owner" => registry.owner_of(kind.id), "label" => kind.label,
            "schema_version" => kind.schema_version, "home" => kind.home.to_s }
        end,
        "reference_targets" => registry.reference_targets.values.map do |target|
          { "id" => target.id, "owner" => registry.owner_of(target.id), "label" => target.label }
        end,
        "extensions" => registry.extensions.values.map do |extension|
          { "namespace" => extension.namespace, "owner" => registry.owner_of(extension.namespace),
            "schema_version" => extension.schema_version, "export_relevance" => extension.export_relevance }
        end,
        "library_kinds" => registry.library_kinds.values.map { |kind| Library::KindDescriptor.summary(kind) },
        "snapshot_sections" => registry.snapshot_sections.values.map { |section| section.name }
      )
    end

    # The full declaration of one registered query, action, view command, setup command, file export,
    # record kind, entity kind, library kind or extension namespace, or of one export task method, or nil
    # when none has the name. The schemas are copies; validation keeps its own.
    def describe(name:)
      registry = Registry.current
      if (operation = registry.queries[name] || registry.actions[name] || registry.view_commands[name] ||
                      registry.setup_commands[name] || registry.file_exports[name] ||
                      registry.proposal_participants[name])
        return DeepCopy.call(operation_description(registry, operation))
      end

      if (task = Export::TaskContract.describe(name))
        return task
      end

      # A catalog kind and an entity-owned target describe themselves the same way (Records::Descriptor).
      if (target = registry.reference_targets[name])
        return DeepCopy.call({ "kind" => "reference_target", "owner" => registry.owner_of(name) }
                               .merge(target.descriptor.to_h))
      end

      if (kind = registry.record_kinds[name])
        return DeepCopy.call({ "kind" => "record_kind", "owner" => registry.owner_of(name) }
                               .merge(kind.descriptor.to_h))
      end

      described_contribution(registry, name)
    end

    # A library kind by its registered name, or an installed extension by its namespace.
    def described_contribution(registry, name)
      if (library_kind = registry.library_kinds[name])
        return DeepCopy.call(Library::KindDescriptor.call(library_kind))
      end

      extension = registry.extensions[name]
      extension && DeepCopy.call({ "kind" => "extension", "owner" => registry.owner_of(name) }
                                   .merge(extension.descriptor))
    end

    # Issues a caller handle for an open Model session and returns the context to call with. This is
    # the trusted in-process entry; a future external adapter must authenticate before calling it.
    # `view` grants the viewport-state commands: selection, camera and the active Colour-by mode. It is
    # separate from `read` because a read never moves either (context/AGENT_INTERFACE.md), and separate
    # from `model_write` because nothing it does reaches the SKP. `setup` grants the session- and
    # machine-state commands, such as adding a library on this machine; like `export`, it is never in
    # the default set and is granted explicitly.
    def connect(session_id:, capabilities: %w[read view model_write])
      session = Sessions.find(session_id)
      raise CodedError.new("session.unknown", "That Model session is closed or was never opened.") unless session

      OperationContext.new(:api_major => MAJOR, :session_id => session.id,
                           :caller => session.callers.issue(capabilities)).freeze
    end

    def query(context:, name:, params: {})
      Dispatch.new.query(context, name, params)
    end

    # Changes what the host shows and never the Model, so it takes no request: see Declarations::ViewCommand.
    def view(context:, name:, params: {})
      Dispatch.new.view(context, name, params)
    end

    # Changes session or machine state and never the Model: see Declarations::SetupCommand.
    def setup(context:, name:, params: {})
      Dispatch.new.setup(context, name, params)
    end

    def export_file(context:, name:, params: {})
      Dispatch.new.file_export(context, name, params)
    end

    # `within`, a byte budget, answers a larger completed preview compact: its proposal_digest, revision and
    # each part's size and digest, the parts themselves read with preview_part.
    def preview(context:, name:, params: {}, within: nil)
      outcome = Dispatch.new.preview(context, name, params)
      within ? PreviewParts.compact(outcome, within, -> { Dispatch.new.preview(context, name, params) }) : outcome
    end

    # One part of a preview (`value`, `affected` or `findings`) as canonical JSON text in fragments, the
    # preview run again for each (PreviewParts.read); `cursor` is the previous fragment's next_cursor.
    def preview_part(context:, name:, part:, params: {}, cursor: nil)
      outcome = Dispatch.new.preview(context, name, params)
      return outcome unless outcome["status"] == "completed"

      PreviewParts.read(Sessions.find(context.session_id), outcome, name, params, part, cursor)
    end

    # `request` is `{"sequence" => n, "expected_revision" => r}`: `n` counts this caller's mutations
    # from 1 and a retry repeats it; `r` is the revision the caller last read.
    def invoke(context:, name:, params:, request:)
      Dispatch.new.invoke(context, name, params, request)
    end

    def outcome(context:, request:)
      Dispatch.new.outcome(context, request)
    end

    # This caller's retained change outcomes, newest first, a bounded page at a time: what each change was and
    # how it ended, never its value or params. `keys`, the caller's own names for its sequences
    # (sequence => key), come back on their rows as idempotency_key.
    def outcomes(context:, limit: nil, cursor: nil, keys: {})
      Dispatch.new.outcomes(context, { "limit" => limit, "cursor" => cursor }.compact, keys)
    end

    # `location` is `{"id" => ..., "replace" => true, "expected_destination" => ...}`: a destination the
    # user approved, never a path (ph_composer.locations.list). `expected_revision`, the revision the caller
    # last read, refuses revision.stale when the Model is at another one (Export::Tasks#start). `exporter`,
    # a declared exporter's name, "metr" or "wufi", also writes its file beside the pair (Export::Exporters).
    def start_export(context:, location:, expected_revision: nil, exporter: nil)
      Dispatch.new.export_task(context, :start, :location => location, :expected_revision => expected_revision,
                                                :exporter => exporter)
    end

    # `location`, an approved destination's id, adds what that destination holds to the result. `compact`
    # counts the findings and repairs in place of the lists; `part` pages one of them, filtered by `owner`,
    # `codes`, `blocks_export` or `object_id`, and `row` reads one row whole (Export::TaskContract).
    def export_preflight(context:, location: nil, compact: nil, part: nil, owner: nil, codes: nil,
                         blocks_export: nil, object_id: nil, row: nil, limit: nil, cursor: nil, exporter: nil)
      options = { "compact" => compact, "part" => part, "owner" => owner, "codes" => codes,
                  "blocks_export" => blocks_export, "object_id" => object_id, "row" => row, "limit" => limit,
                  "cursor" => cursor, "exporter" => exporter }
      Dispatch.new.export_preflight(context, location, options)
    end

    # `compact` leaves the findings, result and report out of the outcome; once the task ended, `part` reads
    # what it kept: a page of `findings` (filtered by `codes`, `blocks_export` or `object_id`, or one by
    # `row`), or the `report` or `result` in fragments.
    def export_status(context:, task_id:, compact: nil, part: nil, codes: nil, blocks_export: nil, object_id: nil,
                      row: nil, limit: nil, cursor: nil)
      options = { "compact" => compact, "part" => part, "codes" => codes, "blocks_export" => blocks_export,
                  "object_id" => object_id, "row" => row, "limit" => limit, "cursor" => cursor }
      Dispatch.new.export_task(context, :status, :task_id => task_id, :options => options)
    end

    def cancel_export(context:, task_id:)
      Dispatch.new.export_task(context, :cancel, :task_id => task_id)
    end

    def latest_export(context:, compact: nil)
      Dispatch.new.export_task(context, :latest, :options => { "compact" => compact })
    end

    def session_summary(session)
      {
        "id" => session.id, "revision" => session.revision, "file_name" => File.basename(session.model.path.to_s),
        "active" => session.model.equal?(Sketchup.active_model),
        "busy" => !(session.busy_reason || session.gesture_reason).nil?
      }
    end

    def summary(operation)
      { "name" => operation.name, "owner" => operation.owner, "description" => operation.description }
    end

    # `refuses` is the operation's effective refusal codes, its own and those of the participants it
    # calls; `common_refusal_sets` names the sets of `discover`'s `common_refusals` it answers as well.
    def operation_description(registry, operation)
      kind = operation_kind(operation)
      {
        "kind" => kind, "capability" => kind && Declarations.capability_of(operation, kind),
        "name" => operation.name, "owner" => operation.owner, "description" => operation.description,
        "params" => operation.params, "result" => operation.result, "examples" => operation.examples,
        "refuses" => Refusals.declared(operation, registry).sort.map { |code| refusal(registry, code) },
        "common_refusal_sets" => Refusals.common_sets(operation)
      }.merge(
        operation.is_a?(Declarations::Action) ? { "preview_capability" => Declarations::PREVIEW_CAPABILITY,
                                                  "side_effects" => operation.side_effects,
                                                  "confirmation" => operation.confirmation,
                                                  "transitions" => Array(operation.transitions) } : {}
      ).merge(operation.respond_to?(:approval) && operation.approval ? { "approval" => operation.approval.to_h } : {})
        .merge(operation.respond_to?(:participants) ? { "participants" => operation.participants } : {})
        .merge(described_terms(operation))
    end

    # The optional terms a declaration publishes only when it has them.
    def described_terms(operation)
      terms = {}
      view = operation.is_a?(Declarations::ViewCommand)
      terms["side_effects"] = operation.side_effects if view && operation.side_effects
      preconditions = operation.respond_to?(:preconditions) ? Array(operation.preconditions) : []
      terms["preconditions"] = preconditions unless preconditions.empty?
      terms["response"] = operation.response if operation.is_a?(Declarations::Query) && operation.response
      terms["while_busy"] = true if operation.is_a?(Declarations::Query) && operation.while_busy
      terms["user_only"] = true if operation.is_a?(Declarations::Action) && operation.user_only
      terms
    end

    # A feature's code carries its owner and description; a foundation code is described in
    # context/CONTRACTS.md, "Outcomes and codes".
    def refusal(registry, code)
      declared = registry.codes[code]
      return { "code" => code, "owner" => "foundation", "description" => nil } unless declared

      { "code" => code, "owner" => declared.owner, "description" => declared.description }
    end

    def operation_kind(operation)
      return "participant" if operation.is_a?(Declarations::ProposalParticipant)

      Declarations::OPERATION_KINDS.fetch(operation.class)
    end
    private_class_method :session_summary, :summary, :operation_description, :refusal, :operation_kind,
                         :described_terms, :described_contribution
  end
end
