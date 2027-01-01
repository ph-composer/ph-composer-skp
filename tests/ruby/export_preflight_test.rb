# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/assembly_record_fixtures"
require_relative "../support/outside_contributor"

class ExportPreflightTest < PhComposerTestCase
  include AssemblyRecordFixtures
  include OutsideContributor

  API = PhComposer::API

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id, :capabilities => ["read"])
  end

  # The findings other than the non-blocking defaults on a bare seeded Zone (no Spaces, Ventilator, Hot Water System,
  # Climate or dwelling counts), which never block the HBJSON.
  def beside_spaces(outcome)
    findings = outcome.dig("value", "findings")
    lacking = %w[space.zone_without_spaces mechanical.zone_unventilated mechanical.zone_no_hot_water
                 climate.missing programs.counts_missing programs.no_floor_area certification.limits_not_entered
                 zone.not_closed]
    spaces, others = findings.partition { |finding| lacking.include?(finding["code"]) }
    assert(spaces.none? { |finding| finding.fetch("blocks_export") })
    others
  end

  # blocks_export is the HBJSON's, so a row about an exporter's file alone that sets it is a contributor's
  # defect: the aggregate preflight fails rather than report the HBJSON blocked.
  def test_a_finding_about_an_exporters_file_alone_cannot_block_the_hbjson
    scoped = { "code" => "climate.missing", "section" => PhComposer::Climate::SiteExport::SECTION,
               "object_id" => "Site", "message" => "No climate.", "blocks_export" => true, "exporters" => ["metr"] }
    assert_raises(PhComposer::InternalError) { PhComposer::Export.check_finding!(scoped) }
    allowed = scoped.merge("blocks_export" => false, "blocks" => ["metr"])
    assert_same allowed, PhComposer::Export.check_finding!(allowed)
    outcome = PhComposer::Climate::SiteExport.stub(:preflight, { "findings" => [scoped], "repairs" => [] }) do
      API.export_preflight(:context => @context)
    end
    refute_equal "completed", outcome.fetch("status")
  end

  def test_read_only_preflight_reports_empty_model_without_a_task_or_destination
    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    assert_equal %w[climate.missing zone.none], outcome.dig("value", "findings").map { |finding| finding.fetch("code") }
    assert_empty outcome.dig("value", "repairs")
    assert_empty @model.operations
    assert_nil UI.last_savepanel
  end

  def test_unclassified_faces_have_public_locate_and_all_zone_solve_is_explicit_and_checked
    group = seed_zone
    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    finding = beside_spaces(outcome).first
    assert_equal "face.unclassified", finding.fetch("code")
    assert_equal "ph_composer.zones.faces.locate", finding.dig("locate", "name")
    reference = finding.dig("locate", "params", "faces", 0)
    assert_equal [100], reference.fetch("zone_path")
    assert_equal [101], reference.fetch("entity_path")
    repair = outcome.dig("value", "repairs").first
    assert_equal "Re-solve adjacencies before export", repair.fetch("label")
    assert_equal true, repair.fetch("checked")
    assert_equal "ph_composer.zones.solve_adjacency", repair.fetch("action")
    assert_equal [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] }], repair.dig("params", "zones")
    assert_nil PhComposer::Zones::Faces::FACE_STORE.read(group.entities.to_a.first)
    assert_empty @model.operations
  end

  def test_normal_preflight_never_activates_a_synthetic_or_unavailable_construction
    group = seed_zone
    face = group.entities.to_a.first
    record = { "id" => "fac_#{'A' * 12}", "schema_version" => 1, "face_type" => "Wall",
               "boundary_condition" => "Outdoors", "user_data" => {}, "extension_data" => {} }
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    first = API.export_preflight(:context => @context)
    assert_equal "construction.missing", beside_spaces(first).first.fetch("code")
    PhComposer::Zones::Faces::FACE_STORE.write(face, record.merge("assembly_id" => "asm_#{'A' * 12}"))
    second = API.export_preflight(:context => @context)
    assert_equal "construction.dangling", beside_spaces(second).first.fetch("code")
    assert beside_spaces(second).all? { |finding| finding.fetch("blocks_export") }
    assert_empty @model.operations
  end

  def test_preflight_values_are_detached_and_copied_zone_identities_are_blocking
    group = seed_zone
    duplicate = Sketchup::Group.new(200, Sketchup::Entities.new([]))
    @model.entities << duplicate
    PhComposer::Zones::ZONE_STORE.write(duplicate, PhComposer::Zones::ZONE_STORE.read(group))
    first = API.export_preflight(:context => @context)
    ambiguous = first.dig("value", "findings").select { |finding| finding["code"] == "target.ambiguous" }
    assert_equal 2, ambiguous.length
    first.dig("value", "repairs", 0, "params", "zones", 0)["zone_path"] << 999
    second = API.export_preflight(:context => @context)
    assert_equal [100], second.dig("value", "repairs", 0, "params", "zones", 0, "zone_path")
  end

  def test_missing_type_and_attached_zone_states_remain_distinct
    face = seed_zone.entities.to_a.first
    record = { "id" => "fac_#{'A' * 12}", "schema_version" => 1,
               "boundary_condition" => "AttachedZone", "user_data" => {}, "extension_data" => {} }
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    codes = preflight_codes
    assert_includes codes, "face.type_missing"
    assert_includes codes, "attached_zone.absent"
    record["attached_zone_id"] = "atz_#{'A' * 12}"
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    assert_includes preflight_codes, "attached_zone.dangling"
    kind = PhComposer::Zones::Faces::AttachedZone::RECORD_KIND
    attached = { "id" => record.fetch("attached_zone_id"), "schema_version" => 1, "name" => "Garage",
                 "kind" => "garage", "temperature_reduction_factor" => 2.0 }
    kind.store.write(@model, attached)
    assert_includes preflight_codes, "attached_zone.invalid"
    kind.store.write(@model, attached.merge("schema_version" => 2))
    assert_includes preflight_codes, "attached_zone.unavailable"
    kind.store.write(@model, attached.merge("temperature_reduction_factor" => 0.95))
    refute preflight_codes.any? { |code| code.start_with?("attached_zone.") }
    assert_empty @model.operations
  end

  def test_unassigned_boundary_is_an_omission_without_a_construction_requirement
    face = seed_zone.entities.to_a.first
    PhComposer::Zones::Faces::FACE_STORE.write(face, {
      "id" => "fac_#{'A' * 12}", "schema_version" => 1, "face_type" => "Wall",
      "user_data" => {}, "extension_data" => {}
    })
    findings = beside_spaces(API.export_preflight(:context => @context))
    assert_equal ["face.boundary_unassigned"], findings.map { |finding| finding.fetch("code") }
    refute findings.first.fetch("blocks_export")
    assert_empty @model.operations
  end

  def test_aggregate_export_preflight_shares_snapshot_reads_across_contributors
    seed_zone
    spaces_calls = 0
    zones_calls = 0
    original_spaces = PhComposer::Spaces::Reads.method(:all)
    original_zones = PhComposer::Zones.method(:all)
    api_outcome = nil
    task_findings = nil
    PhComposer::Spaces::Reads.stub(:all, lambda { |request|
      spaces_calls += 1
      original_spaces.call(request)
    }) do
      PhComposer::Zones.stub(:all, lambda { |request|
        zones_calls += 1
        original_zones.call(request)
      }) do
        api_outcome = API.export_preflight(:context => @context)
        assert_equal 1, spaces_calls
        assert_equal 1, zones_calls
        task_findings = PhComposer::Export.preflight_findings(@session)
        assert_equal 2, spaces_calls
        assert_equal 2, zones_calls
      end
    end
    assert_equal "completed", api_outcome.fetch("status")
    assert_equal api_outcome.dig("value", "findings").map { |row| row.except("owner") }, task_findings
  end

  # Zone records that are not valid JSON or not a JSON object, and one that is an object and fails its schema.
  BAD_ZONES = { "{" => "record.unreadable", "[]" => "record.unreadable", "null" => "record.unreadable",
                '{"id":1}' => "validation.failed" }.freeze
  # The sections whose preflight reads the Zones, each of which the export would stop in or leave wrong.
  ZONE_READERS = %w[ph_composer.certification.export.segments ph_composer.foundation_interface.export.interfaces
                    ph_composer.mechanical.export.ventilation ph_composer.programs.export.rooms
                    ph_composer.shading.export.shades ph_composer.spaces.export.spaces
                    ph_composer.thermal_bridges.export.thermal_bridges ph_composer.windows.export.apertures
                    ph_composer.zones.export.zones ph_composer.zones.faces.export.faces].freeze

  def test_a_zone_that_cannot_be_read_blocks_in_every_section_that_reads_it_and_hides_no_other_finding
    zone = seed_zone
    BAD_ZONES.each do |text, code|
      zone.set_attribute("ph_composer.zone", "record", text)
      outcome = API.export_preflight(:context => @context)
      assert_equal "completed", outcome.fetch("status"), text
      blocking, others = outcome.dig("value", "findings").partition { |row| row.fetch("blocks_export") }
      assert_equal ZONE_READERS, blocking.map { |row| row.fetch("section") }.sort
      assert_equal [code], blocking.map { |row| row.fetch("code") }.uniq
      assert_equal 1, blocking.map { |row| row.fetch("message") }.uniq.length
      assert_equal ["climate.missing"], others.map { |row| row.fetch("code") }
      assert_empty PhComposer::JsonSchema.validate(outcome.fetch("value"), PhComposer::Export::PREFLIGHT_RESULT)
      compact = API.export_preflight(:context => @context, :compact => true)
      assert_equal ["completed", false], [compact.fetch("status"), compact.dig("value", "ready")]
      assert_equal ZONE_READERS.length, compact.dig("value", "totals", "blocking")
    end
    assert_empty @model.operations
  end

  # Asked alone, a contributor may refuse, but only with a code its declaration names: the audit in the test
  # helper fails this test on any other.
  def test_each_contributor_alone_answers_a_bad_zone_as_a_finding_or_a_declared_refusal
    zone = seed_zone
    BAD_ZONES.each do |text, code|
      zone.set_attribute("ph_composer.zone", "record", text)
      contributors.each do |name|
        outcome = API.query(:context => @context, :name => name)
        assert_includes ["ok", code], outcome.fetch("code"), name
      end
    end
  end

  def test_a_refusal_a_contributor_does_not_declare_still_ends_the_preflight
    refusal = ->(_request) { raise PhComposer::CodedError.new("geometry.invalid", "A Face is invalid.") }
    outcome = PhComposer::Certification::Preflight.stub(:call, refusal) do
      API.export_preflight(:context => @context)
    end
    assert_equal %w[refused geometry.invalid], outcome.values_at("status", "code")
    assert_equal ["ph_composer.certification.export_preflight refused with geometry.invalid"], @undeclared_refusals
    @undeclared_refusals.clear
  end

  # An outside contributor's session refusal is about the Model session, not its section, so declaring it does not
  # make it a finding; its other declared refusals are rows as the built-in ones are.
  def test_an_outside_contributors_declared_refusal_is_a_finding_unless_it_is_about_the_session
    codes = %w[geometry.invalid session.closed session.changed session.inactive]
    code = nil
    outside_contributor(:refuses => codes) { raise PhComposer::CodedError.new(code, "The probe refuses.") }
    outcomes = codes.map do |name|
      code = name
      API.export_preflight(:context => @context)
    end
    listed, *ended = outcomes
    assert_equal "completed", listed.fetch("status")
    assert_includes listed.dig("value", "findings"),
                    { "code" => "geometry.invalid", "section" => "outside.probe.export", "object_id" => nil,
                      "message" => "The probe refuses.", "blocks_export" => true }
    assert_equal(codes.drop(1).map { |name| ["refused", name] }, ended.map { |row| row.values_at("status", "code") })
  end

  def test_a_contributor_answering_outside_the_preflight_shape_fails_the_preflight
    answer = nil
    outside_contributor(:result => { "type" => %w[boolean null] }) { answer }
    [false, nil].each do |value|
      answer = value
      assert_equal %w[failed operation.failed],
                   API.export_preflight(:context => @context).values_at("status", "code"), value.inspect
    end
  end

  def test_closed_zone_gets_no_not_closed_warning
    seed_closed_zone(:name => "Living")
    refute_includes preflight_codes, "zone.not_closed"
    assert_empty @model.operations
  end

  def test_zone_missing_one_face_gets_non_blocking_not_closed_warning_with_locate
    seed_closed_zone(:name => "Living", :drop_face => 1)
    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    finding = outcome.dig("value", "findings").find { |row| row["code"] == "zone.not_closed" }
    refute_nil finding
    assert_equal PhComposer::Zones::ExportProjection::SECTION, finding.fetch("section")
    assert_equal "zon_#{'A' * 12}", finding.fetch("object_id")
    refute finding.fetch("blocks_export")
    assert_includes finding.fetch("message"), "Living"
    assert_includes finding.fetch("message"), "volume is unknown"
    assert_equal "ph_composer.zones.faces.locate", finding.dig("locate", "name")
    assert_equal [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] }], finding.dig("locate", "params", "zones")
    located = API.view(:context => API.connect(:session_id => @session.id, :capabilities => %w[read view]),
                       :name => finding.dig("locate", "name"), :params => finding.dig("locate", "params"))
    assert_equal %w[completed ok], located.values_at("status", "code")
    assert_equal({ "found" => 1, "missing" => 0 }, located.fetch("value"))
    assert_empty @model.operations
  end

  def test_not_closed_warning_skips_left_out_zones_and_omits_path_like_zone_names
    seed_closed_zone(:name => "/Users/example/secret", :drop_face => 1)
    left_out = Sketchup::Group.new(200, Sketchup::Entities.new([Sketchup::Face.new(201)]))
    @model.entities << left_out
    write_managed_zone(left_out, :id => "zon_#{'B' * 12}", :name => "Unassigned", :building_segment => nil)

    findings = API.export_preflight(:context => @context).dig("value", "findings")
                  .select { |row| row["code"] == "zone.not_closed" }
    assert_equal ["zon_#{'A' * 12}"], findings.map { |row| row.fetch("object_id") }
    refute_includes findings.first.fetch("message"), "/Users/example"
    assert_includes findings.first.fetch("message"), "volume is unknown"
  end

  def test_not_closed_omits_locate_for_a_zone_with_no_faces_and_isolates_invalid_geometry
    empty = Sketchup::Group.new(100, Sketchup::Entities.new([]))
    @model.entities << empty
    write_managed_zone(empty, :id => "zon_#{'A' * 12}", :name => "Empty", :building_segment => "Main")
    bad = seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Collapsed")
    bad.transformation = Geom::Transformation.new([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])

    outcome = API.query(:context => @context, :name => "ph_composer.zones.export_preflight")
    assert_equal "completed", outcome.fetch("status")
    findings = outcome.dig("value", "findings")
    empty_row = findings.find { |row| row["object_id"] == "zon_#{'A' * 12}" && row["code"] == "zone.not_closed" }
    refute_nil empty_row
    refute empty_row.key?("locate")
    bad_row = findings.find { |row| row["object_id"] == "zon_#{'B' * 12}" && row["code"] == "geometry.invalid" }
    refute_nil bad_row
    assert bad_row.fetch("blocks_export")
    refute_empty outcome.dig("value", "repairs")
  end

  def test_touching_unpaired_zones_get_warning_with_solve_and_clear_after_solve
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Living", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Kitchen", :origin => [4.0, 0.0, 0.0])

    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    unpaired = outcome.dig("value", "findings").select { |row| row["code"] == "adjacency.unpaired" }
    assert_equal 1, unpaired.length
    finding = unpaired.first
    assert_equal PhComposer::Zones::ExportProjection::SECTION, finding.fetch("section")
    assert_equal "zon_#{'B' * 12}-zon_#{'A' * 12}", finding.fetch("object_id")
    refute finding.fetch("blocks_export")
    assert_includes finding.fetch("message"), "Kitchen"
    assert_includes finding.fetch("message"), "Living"
    assert_includes finding.fetch("message"), "Solve adjacencies"
    assert_equal "ph_composer.zones.faces.locate", finding.dig("locate", "name")
    located = API.view(:context => API.connect(:session_id => @session.id, :capabilities => %w[read view]),
                       :name => finding.dig("locate", "name"), :params => finding.dig("locate", "params"))
    assert_equal({ "found" => 2, "missing" => 0 }, located.fetch("value"))
    repair = outcome.dig("value", "repairs").find { |row| row["action"] == "ph_composer.zones.solve_adjacency" }
    refute_nil repair
    assert_empty @model.operations

    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    solved = API.invoke(:context => writer, :name => repair.fetch("action"), :params => repair.fetch("params"),
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect
    refute_includes preflight_codes, "adjacency.unpaired"
  end

  def test_unpaired_warning_covers_partial_overlap_and_clears_after_solve
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Living", :origin => [0.0, 0.0, 0.0],
                     :size => [4.0, 4.0, 3.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Hall", :origin => [4.0, 1.0, 0.0],
                     :size => [4.0, 2.0, 3.0])

    outcome = API.export_preflight(:context => @context)
    assert_includes outcome.dig("value", "findings").map { |row| row["code"] }, "adjacency.unpaired"
    repair = outcome.dig("value", "repairs").find { |row| row["action"] == "ph_composer.zones.solve_adjacency" }
    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    solved = API.invoke(:context => writer, :name => repair.fetch("action"), :params => repair.fetch("params"),
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect
    refute_includes preflight_codes, "adjacency.unpaired"
  end

  def test_unpaired_warning_excludes_adiabatic_attached_zone_left_out_and_separated_zones
    left = seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Living", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Kitchen", :origin => [4.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'C' * 12}", :group_id => 300, :name => "Detached", :origin => [20.0, 0.0, 0.0])
    east = left.entities.to_a[5]
    record = PhComposer::Zones::Faces::FACE_STORE.read(east)
    PhComposer::Zones::Faces::FACE_STORE.write(east, record.merge("boundary_condition" => "Adiabatic"))
    refute_includes preflight_codes, "adjacency.unpaired"

    PhComposer::Zones::Faces::FACE_STORE.write(east, record.merge("boundary_condition" => "AttachedZone"))
    refute_includes preflight_codes, "adjacency.unpaired"

    PhComposer::Zones::Faces::FACE_STORE.write(east, record.merge("boundary_condition" => "Outdoors"))
    left_out = seed_closed_zone(:id => "zon_#{'D' * 12}", :group_id => 400, :name => "Garage",
                                :origin => [0.0, 4.0, 0.0], :building_segment => nil)
    refute_nil left_out
    pairs = API.export_preflight(:context => @context).dig("value", "findings")
               .select { |row| row["code"] == "adjacency.unpaired" }
    assert_equal ["zon_#{'B' * 12}-zon_#{'A' * 12}"], pairs.map { |row| row.fetch("object_id") }
  end

  def test_unpaired_warning_checks_locked_zones_and_ignores_same_normal_overlap
    first = seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "West", :origin => [0.0, 0.0, 0.0])
    second = seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "East", :origin => [4.0, 0.0, 0.0])
    first.locked = true
    second.locked = true
    assert_includes preflight_codes, "adjacency.unpaired"

    Sketchup.reset
    PhComposer.reset_for_test
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id, :capabilities => ["read"])
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "One", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Two", :origin => [0.0, 0.0, 0.0])
    refute_includes preflight_codes, "adjacency.unpaired"
  end

  def test_unpaired_warning_gives_each_touching_zone_pair_its_own_object_id
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Alpha", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Beta", :origin => [4.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'C' * 12}", :group_id => 300, :name => "Gamma", :origin => [8.0, 0.0, 0.0])

    rows = API.export_preflight(:context => @context).dig("value", "findings")
              .select { |row| row["code"] == "adjacency.unpaired" }
    assert_equal ["zon_#{'A' * 12}-zon_#{'B' * 12}", "zon_#{'B' * 12}-zon_#{'C' * 12}"],
                 rows.map { |row| row.fetch("object_id") }
    assert_includes rows.first.fetch("message"), "To neighbour"
    assert_includes rows.first.fetch("message"), "Re-solve adjacencies before export"
  end

  def test_unpaired_warning_deduplicates_multiple_matching_faces_between_two_zones
    left_faces = [
      Sketchup::Face.new(101, :points => points_m([[4, 0, 0], [4, 2, 0], [4, 2, 3], [4, 0, 3]]),
                              :normal => Geom::Vector3d.new(1, 0, 0)),
      Sketchup::Face.new(102, :points => points_m([[4, 2, 0], [4, 4, 0], [4, 4, 3], [4, 2, 3]]),
                              :normal => Geom::Vector3d.new(1, 0, 0))
    ]
    right_faces = [
      Sketchup::Face.new(201, :points => points_m([[4, 0, 0], [4, 0, 3], [4, 2, 3], [4, 2, 0]]),
                              :normal => Geom::Vector3d.new(-1, 0, 0)),
      Sketchup::Face.new(202, :points => points_m([[4, 2, 0], [4, 2, 3], [4, 4, 3], [4, 4, 0]]),
                              :normal => Geom::Vector3d.new(-1, 0, 0))
    ]
    seed_face_zone("zon_#{'A' * 12}", 100, "Alpha", left_faces)
    seed_face_zone("zon_#{'B' * 12}", 200, "Beta", right_faces)

    rows = API.export_preflight(:context => @context).dig("value", "findings")
              .select { |row| row["code"] == "adjacency.unpaired" }
    assert_equal 1, rows.length
    assert_equal "zon_#{'A' * 12}-zon_#{'B' * 12}", rows.first.fetch("object_id")
  end

  def test_unpaired_warning_keeps_adiabatic_and_left_out_competitors_during_partitioning
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Host", :origin => [0.0, 0.0, 0.0],
                     :size => [4.0, 4.0, 3.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Neighbour", :origin => [4.0, 0.0, 0.0],
                     :size => [4.0, 2.0, 3.0])
    competitor = seed_closed_zone(:id => "zon_#{'C' * 12}", :group_id => 300, :name => "Overlap",
                                  :origin => [4.0, 0.0, 0.0], :size => [4.0, 2.0, 3.0])
    west = competitor.entities.to_a[4]
    record = PhComposer::Zones::Faces::FACE_STORE.read(west)
    PhComposer::Zones::Faces::FACE_STORE.write(west, record.merge("boundary_condition" => "Adiabatic"))

    refute_includes preflight_codes, "adjacency.unpaired"

    PhComposer::Zones::Faces::FACE_STORE.write(west, record.merge("boundary_condition" => "Outdoors"))
    write_managed_zone(competitor, :id => "zon_#{'C' * 12}", :name => "Overlap", :building_segment => nil,
                                   :faces => competitor.entities.to_a)
    refute_includes preflight_codes, "adjacency.unpaired"
  end

  def test_unpaired_warning_keeps_existing_surface_pair_competitor_during_partitioning
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Host", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Paired", :origin => [4.0, 0.0, 0.0])
    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    refs = [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] },
            { "zone_id" => "zon_#{'B' * 12}", "zone_path" => [200] }]
    solved = API.invoke(:context => writer, :name => "ph_composer.zones.solve_adjacency",
                        :params => { "zones" => refs },
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect

    seed_closed_zone(:id => "zon_#{'C' * 12}", :group_id => 300, :name => "Third", :origin => [4.0, 0.0, 0.0])
    all_refs = refs + [{ "zone_id" => "zon_#{'C' * 12}", "zone_path" => [300] }]
    assert_empty PhComposer::Zones::Adjacency.plan(@model, all_refs).matches
    refute_includes preflight_codes, "adjacency.unpaired"
  end

  def test_unpaired_warning_preserves_traversal_order_for_slightly_skewed_faces
    # Narrow vertical Face on x = 0 added first (traversal order 0), wider Face on x = 0.001*y added second
    # with min_x < 0 (sweep order 0): Solve checks narrow against tilted plane and accepts one match.
    narrow = Sketchup::Face.new(
      101, :points => points_m([[0.0, 0.0, 0.0], [0.0, 0.02, 0.0], [0.0, 0.02, 1.0], [0.0, 0.0, 1.0]]),
           :normal => Geom::Vector3d.new(1, 0, 0)
    )
    tilted = Sketchup::Face.new(
      201, :points => points_m([[-0.001, -1.0, 0.0], [-0.001, -1.0, 1.0], [0.001, 1.0, 1.0], [0.001, 1.0, 0.0]]),
           :normal => Geom::Vector3d.new(-1.0, 0.001, 0.0)
    )
    seed_face_zone("zon_#{'A' * 12}", 100, "Narrow", [narrow])
    seed_face_zone("zon_#{'B' * 12}", 200, "Tilted", [tilted])

    refs = [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] },
            { "zone_id" => "zon_#{'B' * 12}", "zone_path" => [200] }]
    plan = PhComposer::Zones::Adjacency.plan(@model, refs)
    assert_equal 1, plan.matches.length
    assert_includes preflight_codes, "adjacency.unpaired"
  end

  def test_exploded_restorable_zone_gets_warning_and_unchecked_restore_repair_that_clears_it
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    exploded_id = "zon_#{'B' * 12}"
    stamp = PhComposer::Zones::Schema.stamp(
      managed_zone_record(:model => @model, :id => exploded_id, :name => "Exploded", :building_segment => "Main")
    )
    orphan_faces = box_faces(201, [10.0, 0.0, 0.0], [4.0, 4.0, 3.0])
    orphan_faces.each do |face|
      @model.entities << face
      PhComposer::Zones::STAMP_STORE.write(face, stamp)
    end

    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    finding = outcome.dig("value", "findings").find { |row| row["code"] == "zone.exploded" }
    refute_nil finding
    assert_equal PhComposer::Zones::ExportProjection::SECTION, finding.fetch("section")
    assert_equal exploded_id, finding.fetch("object_id")
    refute finding.fetch("blocks_export")
    assert_includes finding.fetch("message"), "6 Faces"
    assert_includes finding.fetch("message"), "Main"
    assert_includes finding.fetch("message"), "Restore Zone"
    repair = outcome.dig("value", "repairs").find { |row| row["action"] == "ph_composer.zones.restore" }
    refute_nil repair
    assert_equal false, repair.fetch("checked")
    assert_equal({ "parent_path" => [], "zone_id" => exploded_id }, repair.fetch("params"))
    assert_empty @model.operations

    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    restored = API.invoke(:context => writer, :name => repair.fetch("action"), :params => repair.fetch("params"),
                          :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", restored.fetch("status"), restored.inspect
    refute_includes preflight_codes, "zone.exploded"
    refute(API.export_preflight(:context => @context).dig("value", "repairs")
              .any? { |row| row["action"] == "ph_composer.zones.restore" })
  end

  def test_non_restorable_exploded_zone_warns_without_offering_restore_repair
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    exploded_id = "zon_#{'B' * 12}"
    stamp = PhComposer::Zones::Schema.stamp(
      managed_zone_record(:model => @model, :id => exploded_id, :name => "Exploded", :building_segment => "Main")
    )
    shared = Sketchup::Edge.new(300, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(10, 0, 0))
    stamped_face = Sketchup::Face.new(301, :edges => [shared])
    unstamped_face = Sketchup::Face.new(302, :edges => [shared])
    @model.entities << stamped_face << unstamped_face
    PhComposer::Zones::STAMP_STORE.write(stamped_face, stamp)

    outcome = API.export_preflight(:context => @context)
    finding = outcome.dig("value", "findings").find { |row| row["code"] == "zone.exploded" }
    refute_nil finding
    assert_equal exploded_id, finding.fetch("object_id")
    refute finding.fetch("blocks_export")
    assert_includes finding.fetch("message"), "share an Edge with unstamped geometry"
    refute(outcome.dig("value", "repairs").any? { |row| row["action"] == "ph_composer.zones.restore" })
  end

  def test_exploded_zone_offers_restore_only_when_its_parent_context_is_open
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    exploded_id = "zon_#{'B' * 12}"
    stamp = PhComposer::Zones::Schema.stamp(
      managed_zone_record(:model => @model, :id => exploded_id, :name => "Exploded", :building_segment => "Main")
    )
    orphan_faces = box_faces(201, [10.0, 0.0, 0.0], [4.0, 4.0, 3.0])
    orphan_faces.each { |face| PhComposer::Zones::STAMP_STORE.write(face, stamp) }
    wrapper = Sketchup::Group.new(900, Sketchup::Entities.new(orphan_faces))
    wrapper.name = "Wing"
    @model.entities << wrapper

    closed_outcome = API.export_preflight(:context => @context)
    finding = closed_outcome.dig("value", "findings").find { |row| row["code"] == "zone.exploded" }
    refute_nil finding
    assert_includes finding.fetch("message"), 'parent Group "Wing" is not open for editing'
    refute(closed_outcome.dig("value", "repairs").any? { |row| row["action"] == "ph_composer.zones.restore" })

    @model.active_path = [wrapper]
    open_outcome = API.export_preflight(:context => @context)
    repair = open_outcome.dig("value", "repairs").find { |row| row["action"] == "ph_composer.zones.restore" }
    refute_nil repair
    assert_equal({ "parent_path" => [900], "zone_id" => exploded_id }, repair.fetch("params"))

    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    restored = API.invoke(:context => writer, :name => repair.fetch("action"), :params => repair.fetch("params"),
                          :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", restored.fetch("status"), restored.inspect
    refute_includes preflight_codes, "zone.exploded"
  end

  def test_exploded_zone_at_root_refuses_restore_while_another_group_is_open
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    exploded_id = "zon_#{'B' * 12}"
    seed_orphan_zone(exploded_id, 201, [10.0, 0.0, 0.0])
    other = Sketchup::Group.new(950, Sketchup::Entities.new([]))
    @model.entities << other
    @model.active_path = [other]

    outcome = API.export_preflight(:context => @context)
    finding = outcome.dig("value", "findings").find { |row| row["code"] == "zone.exploded" }
    refute_nil finding
    assert_includes finding.fetch("message"), "close the open Group first"
    refute(outcome.dig("value", "repairs").any? { |row| row["action"] == "ph_composer.zones.restore" })
  end

  def test_only_zone_exploded_warns_without_offering_unusable_restore_repair
    seed_orphan_zone("zon_#{'B' * 12}", 201, [10.0, 0.0, 0.0])

    outcome = API.export_preflight(:context => @context)
    codes = outcome.dig("value", "findings").map { |row| row.fetch("code") }
    assert_includes codes, "zone.none"
    assert_includes codes, "zone.exploded"
    finding = outcome.dig("value", "findings").find { |row| row["code"] == "zone.exploded" }
    assert_includes finding.fetch("message"), "regroup the Faces with Make Zone"
    assert_includes finding.fetch("message"), "ph_composer.zones.restore"
    assert_empty outcome.dig("value", "repairs")
  end

  def test_exploded_paired_zone_unchecks_solve_and_runs_restore_before_refreshed_solve
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Living", :origin => [0.0, 0.0, 0.0])
    paired = seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Kitchen",
                              :origin => [4.0, 0.0, 0.0])
    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    refs = [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] },
            { "zone_id" => "zon_#{'B' * 12}", "zone_path" => [200] }]
    solved = API.invoke(:context => writer, :name => "ph_composer.zones.solve_adjacency",
                        :params => { "zones" => refs },
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect

    paired.entities.to_a.each { |face| @model.entities << face }
    @model.entities.erase_entities(paired)

    outcome = API.export_preflight(:context => @context)
    repairs = outcome.dig("value", "repairs")
    assert_equal %w[ph_composer.zones.restore ph_composer.zones.solve_adjacency],
                 repairs.map { |row| row.fetch("action") }
    assert_equal [false, false], repairs.map { |row| row.fetch("checked") }
    assert_includes repairs.last.fetch("label"), "exploded Zone"

    assign_export_assembly_to_all_faces
    dispatched = run_workflow_with_repairs(writer, repairs.map { |row| row.fetch("id") })
    refute_nil dispatched
    final_codes = API.query(:context => @context, :name => "ph_composer.zones.export_preflight")
                     .dig("value", "findings").map { |row| row.fetch("code") }
    assert_empty final_codes
  end

  def test_workflow_refreshes_only_owning_contributor_and_ignores_mismatched_action
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    seed_orphan_zone("zon_#{'B' * 12}", 201, [10.0, 0.0, 0.0], :classify => true)
    seed_orphan_zone("zon_#{'C' * 12}", 301, [20.0, 0.0, 0.0], :classify => true)
    assign_export_assembly_to_all_faces
    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    repairs = API.export_preflight(:context => @context).dig("value", "repairs")
    assert_equal 3, repairs.length

    full_calls = 0
    spaces_calls = 0
    original_full = API.method(:export_preflight)
    original_spaces = PhComposer::Spaces::ExportProjection.method(:preflight)
    API.stub(:export_preflight, lambda { |**args|
      full_calls += 1
      original_full.call(**args)
    }) do
      PhComposer::Spaces::ExportProjection.stub(:preflight, lambda { |req|
        spaces_calls += 1
        original_spaces.call(req)
      }) do
        refute_nil run_workflow_with_repairs(writer, repairs.map { |row| row.fetch("id") })
      end
    end
    assert_equal 2, full_calls, "3 selected Zones repairs should run full preflight only on initial and final check"
    assert_equal 2, spaces_calls, "3 selected Zones repairs should run Spaces preflight only on initial and final check"

    # A refreshed repair whose action changed must not be invoked.
    original_query = API.method(:query)
    mutated = { "id" => repairs.last.fetch("id"), "action" => "ph_composer.zones.restore", "params" => {} }
    API.stub(:query, lambda { |**args|
      if args[:name] == "ph_composer.zones.export_preflight"
        PhComposer::Outcome.completed(:revision => @session.revision,
                                      :value => { "findings" => [], "repairs" => [mutated] })
      else
        original_query.call(**args)
      end
    }) do
      matched, failed = PhComposer::Export::Workflow.send(:refreshed_repair, repairs.last, writer)
      assert_nil matched
      assert_nil failed
    end
  end

  def test_duplicate_exploded_zones_get_distinct_restore_labels_and_bounded_option_names
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    long_level = "L" * 400
    seed_orphan_zone("zon_#{'B' * 12}", 201, [10.0, 0.0, 0.0], :level => long_level)
    seed_orphan_zone("zon_#{'C' * 12}", 301, [20.0, 0.0, 0.0], :level => long_level)

    outcome = API.export_preflight(:context => @context)
    restores = outcome.dig("value", "repairs").select { |row| row["action"] == "ph_composer.zones.restore" }
    assert_equal 2, restores.length
    labels = restores.map { |row| row.fetch("label") }
    assert_equal 2, labels.uniq.length
    assert_includes labels[0], "zon_#{'B' * 12}"
    assert_includes labels[1], "zon_#{'C' * 12}"
    labels.each { |label| refute_includes label, "L" * (PhComposer::OccurrencePath::NAME_CHARACTERS + 1) }
    outcome.dig("value", "findings").select { |row| row["code"] == "zone.exploded" }.each do |finding|
      refute_includes finding.fetch("message"), "L" * (PhComposer::OccurrencePath::NAME_CHARACTERS + 1)
    end
  end

  def test_exploded_zone_refusal_guards_cover_adoption_locked_shared_and_claimed_paths
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])

    # 1. Copied choices requiring adoption (foreign segment id not present in this Model's catalog)
    foreign_id = "zon_#{'B' * 12}"
    foreign_seg = { "id" => "bsg_#{'F' * 12}", "schema_version" => 1, "name" => "Foreign",
                    "colour" => "#112233", "export_identifier" => "bseg_foreign" }
    foreign_stamp = { "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION, "zone_id" => foreign_id,
                      "building_segment_id" => foreign_seg.fetch("id"), "level_id" => nil,
                      "choice_evidence" => { "source_model_id" => "foreign-model",
                                             "building_segment" => foreign_seg, "level" => nil } }
    adopt_face = box_faces(201, [10.0, 0.0, 0.0], [4.0, 4.0, 3.0]).first
    @model.entities << adopt_face
    PhComposer::Zones::STAMP_STORE.write(adopt_face, foreign_stamp)

    # 2. Locked parent Group
    locked_id = "zon_#{'C' * 12}"
    locked_face = box_faces(301, [20.0, 0.0, 0.0], [4.0, 4.0, 3.0]).first
    PhComposer::Zones::STAMP_STORE.write(locked_face, orphan_stamp(locked_id))
    locked_parent = Sketchup::Group.new(910, Sketchup::Entities.new([locked_face]), :locked => true)
    @model.entities << locked_parent

    # 3. Shared parent Group (another Group placement outside this scope shares the same definition)
    shared_id = "zon_#{'D' * 12}"
    shared_face = box_faces(401, [30.0, 0.0, 0.0], [4.0, 4.0, 3.0]).first
    PhComposer::Zones::STAMP_STORE.write(shared_face, orphan_stamp(shared_id))
    shared_entities = Sketchup::Entities.new([shared_face])
    shared_a = Sketchup::Group.new(920, shared_entities)
    Sketchup::Group.new(921, shared_entities)
    @model.entities << shared_a

    # 4. Feature-owned entity claim (Face carries Spaces::VOLUME_STORE dictionary)
    claimed_id = "zon_#{'E' * 12}"
    claimed_face = box_faces(501, [40.0, 0.0, 0.0], [4.0, 4.0, 3.0]).first
    @model.entities << claimed_face
    PhComposer::Zones::STAMP_STORE.write(claimed_face, orphan_stamp(claimed_id))
    claimed_face.set_attribute(PhComposer::Spaces::VOLUME_STORE.dictionary, "record", "{}")

    outcome = API.export_preflight(:context => @context)
    by_id = outcome.dig("value", "findings").select { |row| row["code"] == "zone.exploded" }
                   .to_h { |row| [row.fetch("object_id"), row.fetch("message")] }
    assert_includes by_id.fetch(foreign_id), "must be adopted first"
    assert_includes by_id.fetch(locked_id), "parent Group is locked"
    assert_includes by_id.fetch(shared_id), "shares its contents with a copy"
    assert_includes by_id.fetch(claimed_id), "belong to another PH-Composer feature"
    refute(outcome.dig("value", "repairs").any? { |row| row["action"] == "ph_composer.zones.restore" })
  end

  def test_clean_closed_paired_model_gets_no_new_zone_checks
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Living", :origin => [0.0, 0.0, 0.0])
    seed_closed_zone(:id => "zon_#{'B' * 12}", :group_id => 200, :name => "Kitchen", :origin => [4.0, 0.0, 0.0])
    writer = API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    refs = [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] },
            { "zone_id" => "zon_#{'B' * 12}", "zone_path" => [200] }]
    solved = API.invoke(:context => writer, :name => "ph_composer.zones.solve_adjacency",
                        :params => { "zones" => refs },
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect

    codes = API.query(:context => @context, :name => "ph_composer.zones.export_preflight")
               .dig("value", "findings").map { |row| row.fetch("code") }
    assert_empty codes
  end

  def test_exploded_zone_eligibility_scans_parent_collection_once
    seed_closed_zone(:id => "zon_#{'A' * 12}", :group_id => 100, :name => "Intact", :origin => [0.0, 0.0, 0.0])
    stamp = orphan_stamp("zon_#{'B' * 12}")
    faces = (0...20).map do |index|
      box_faces(300 + (index * 10), [10.0 + (index * 5.0), 0.0, 0.0], [1.0, 1.0, 1.0]).first.tap do |face|
        PhComposer::Zones::STAMP_STORE.write(face, stamp)
      end
    end
    wrapper = Sketchup::Group.new(990, Sketchup::Entities.new(faces))
    @model.entities << wrapper
    @model.active_path = [wrapper]
    scans = 0
    original_to_a = wrapper.entities.method(:to_a)
    wrapper.entities.define_singleton_method(:to_a) do
      scans += 1
      original_to_a.call
    end

    outcome = API.query(:context => @context, :name => "ph_composer.zones.export_preflight")
    assert_equal "completed", outcome.fetch("status")
    assert_operator scans, :<=, 3, "expected ChildLookup to scan parent once, saw #{scans} scans"
  end

  private

  def assign_export_assembly_to_all_faces
    fixture_materials.each_value { |row| PhComposer::Assemblies::Materials::Schema::KIND.store.write(@model, row) }
    assembly = fixture_assembly(reference_layers)
    PhComposer::Assemblies::Assembly::Schema::KIND.store.write(@model, assembly)
    @model.entities.grep(Sketchup::Group).flat_map { |group| group.entities.grep(Sketchup::Face) }
          .concat(@model.entities.grep(Sketchup::Face)).each do |face|
      rec = PhComposer::Zones::Faces::FACE_STORE.read(face)
      next unless rec

      PhComposer::Zones::Faces::FACE_STORE.write(face, rec.merge("assembly_id" => assembly.fetch("id")))
    end
  end

  def run_workflow_with_repairs(writer, repair_ids)
    seq = 10
    dispatched = nil
    Dir.mktmpdir("phc-restore-solve") do |dir|
      UI.selected_save_path = File.join(dir, "model.hbjson")
      session = @session
      real_dispatch = PhComposer::Dispatch.new
      real_dispatch.define_singleton_method(:export_task) do |_ctx, action, **opts|
        dispatched = [action, opts]
        PhComposer::Outcome.completed(:revision => session.revision, :value => { "started" => true })
      end
      PhComposer::Dispatch.stub(:new, real_dispatch) do
        started = PhComposer::Export::Workflow.start(
          @session,
          :context => writer,
          :repairs => repair_ids,
          :request => -> { { "sequence" => (seq += 1), "expected_revision" => @session.revision } }
        )
        assert_equal "completed", started.fetch("status"), started.inspect
      end
    end
    dispatched
  end

  def orphan_stamp(zone_id, building_segment: "Main", level: nil)
    PhComposer::Zones::Schema.stamp(
      managed_zone_record(:model => @model, :id => zone_id, :name => "Exploded",
                          :building_segment => building_segment, :level => level)
    )
  end

  def seed_orphan_zone(zone_id, id_start, origin, building_segment: "Main", level: nil, classify: false)
    stamp = orphan_stamp(zone_id, :building_segment => building_segment, :level => level)
    types = %w[Floor RoofCeiling Wall Wall Wall Wall]
    box_faces(id_start, origin, [4.0, 4.0, 3.0]).each_with_index do |face, index|
      @model.entities << face
      PhComposer::Zones::STAMP_STORE.write(face, stamp)
      next unless classify

      PhComposer::Zones::Faces::FACE_STORE.write(face, {
        "id" => format("fac_%08d%04d", id_start, index), "schema_version" => 1,
        "face_type" => types.fetch(index), "boundary_condition" => "Outdoors",
        "user_data" => {}, "extension_data" => {}
      })
    end
  end

  def points_m(coords)
    scale = 1.0 / 0.0254
    coords.map { |point| Geom::Point3d.new(*(point.map { |value| value * scale })) }
  end

  def seed_face_zone(id, group_id, name, faces)
    group = Sketchup::Group.new(group_id, Sketchup::Entities.new(faces))
    @model.entities << group
    write_managed_zone(group, :id => id, :name => name, :building_segment => "Main", :faces => faces)
    faces.each_with_index do |face, index|
      PhComposer::Zones::Faces::FACE_STORE.write(face, {
        "id" => format("fac_%08d%04d", group_id, index), "schema_version" => 1,
        "face_type" => "Wall", "boundary_condition" => "Outdoors",
        "user_data" => {}, "extension_data" => {}
      })
    end
    group
  end

  def contributors
    PhComposer::Registry.current.export_contributors.values.filter_map(&:preflight)
  end

  def preflight_codes
    API.export_preflight(:context => @context).dig("value", "findings").map { |finding| finding.fetch("code") }
  end

  def seed_zone
    group = Sketchup::Group.new(100, Sketchup::Entities.new([Sketchup::Face.new(101)]))
    @model.entities << group
    write_managed_zone(group, :id => "zon_#{'A' * 12}", :name => "Fixture", :building_segment => "Main")
    group
  end

  def seed_closed_zone(id: "zon_#{'A' * 12}", group_id: 100, name: "Fixture", origin: [0.0, 0.0, 0.0],
                       size: [4.0, 4.0, 3.0], drop_face: nil, building_segment: "Main")
    faces = box_faces(group_id + 1, origin, size)
    faces.delete_at(drop_face) if drop_face
    group = Sketchup::Group.new(group_id, Sketchup::Entities.new(faces))
    @model.entities << group
    write_managed_zone(group, :id => id, :name => name, :building_segment => building_segment, :faces => faces)
    types = %w[Floor RoofCeiling Wall Wall Wall Wall]
    types.delete_at(drop_face) if drop_face
    faces.each_with_index do |face, index|
      PhComposer::Zones::Faces::FACE_STORE.write(face, {
        "id" => format("fac_%08d%04d", group_id, index), "schema_version" => 1,
        "face_type" => types.fetch(index), "boundary_condition" => "Outdoors",
        "user_data" => {}, "extension_data" => {}
      })
    end
    group
  end

  def box_faces(id_start, origin, size)
    x0, y0, z0 = origin
    dx, dy, dz = size
    s = 1.0 / 0.0254
    p000 = Geom::Point3d.new(x0 * s, y0 * s, z0 * s)
    p100 = Geom::Point3d.new((x0 + dx) * s, y0 * s, z0 * s)
    p110 = Geom::Point3d.new((x0 + dx) * s, (y0 + dy) * s, z0 * s)
    p010 = Geom::Point3d.new(x0 * s, (y0 + dy) * s, z0 * s)
    p001 = Geom::Point3d.new(x0 * s, y0 * s, (z0 + dz) * s)
    p101 = Geom::Point3d.new((x0 + dx) * s, y0 * s, (z0 + dz) * s)
    p111 = Geom::Point3d.new((x0 + dx) * s, (y0 + dy) * s, (z0 + dz) * s)
    p011 = Geom::Point3d.new(x0 * s, (y0 + dy) * s, (z0 + dz) * s)
    [
      Sketchup::Face.new(id_start + 0, :points => [p000, p010, p110, p100], :normal => Geom::Vector3d.new(0, 0, -1)),
      Sketchup::Face.new(id_start + 1, :points => [p001, p101, p111, p011], :normal => Geom::Vector3d.new(0, 0, 1)),
      Sketchup::Face.new(id_start + 2, :points => [p000, p100, p101, p001], :normal => Geom::Vector3d.new(0, -1, 0)),
      Sketchup::Face.new(id_start + 3, :points => [p010, p011, p111, p110], :normal => Geom::Vector3d.new(0, 1, 0)),
      Sketchup::Face.new(id_start + 4, :points => [p000, p001, p011, p010], :normal => Geom::Vector3d.new(-1, 0, 0)),
      Sketchup::Face.new(id_start + 5, :points => [p100, p110, p111, p101], :normal => Geom::Vector3d.new(1, 0, 0))
    ]
  end
end
