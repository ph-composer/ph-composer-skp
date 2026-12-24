# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/segment_certification"
require_relative "../support/space_fixtures"

# The airflow mode per Zone (context/CONTRACTS.md, "Translation sections and artifacts"): the extraction carries
# each Space's Zone's mode, From Program clears a Zone in one Undo step, and a Zone with no Spaces is an export
# warning that does not block. On the Spaces reference model, Zone A is detailed (Living, Bath and Hall each carry
# one rate) and Zone B is By Program (Loft carries none).
class SpacesZoneAirflowsTest < PhComposerTestCase
  include SegmentCertificationSupport
  include SpaceFixtures

  X = PhComposer::Spaces::ExportProjection
  API = PhComposer::API
  CLEAR = "ph_composer.spaces.clear_zone_airflows"

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    reference_model
  end

  def extraction
    snapshot = PhComposer::Export::GeometrySnapshot.capture(@model, :revision => 0)
    catalog = PhComposer::Registry.current.catalog
    reader = PhComposer::Export::SnapshotReader.new(
      PhComposer::Export::RecordReader.new(PhComposer::Records::Engine.new(@model, catalog), catalog), snapshot
    )
    rows = reader.within(X::SECTION) { X.records(reader) }
    rows.to_h { |row| [row.fetch("name"), row] }
  end

  def query(name, params = {})
    result = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", result["status"], result.inspect
    result.fetch("value")
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def zone(name)
    query("ph_composer.spaces.all").fetch("zones").find { |row| row["name"] == name }
  end

  def zone_param(name)
    zone(name).slice("zone_id", "zone_path")
  end

  def rates(space_name)
    group = @model.entities.to_a.flat_map { |zone| zone.entities.to_a }
                  .find { |entity| PhComposer::Spaces::SPACE_STORE.read(entity)&.fetch("name") == space_name }
    PhComposer::Spaces::SPACE_STORE.read(group).slice(*PhComposer::Spaces::AIRFLOWS)
  end

  def test_each_space_leaves_with_its_zones_mode_and_its_stored_rates
    rows = extraction
    modes = rows.values_at("Living", "Bath", "Hall").map { |row| row["airflow_mode"] }
    assert_equal %w[detailed detailed detailed], modes
    assert_equal "by_program", rows.fetch("Loft")["airflow_mode"]
    refute rows.fetch("Living").key?("v_eta_m3h"), "a blank leaves absent; the translation writes it as 0"
    assert_equal 2, PhComposer::Registry.current.export_contributors.fetch(X::SECTION).section_version
  end

  def test_from_program_clears_every_space_in_the_zone_in_one_undo_step
    before = @model.operations.length
    cleared = invoke(CLEAR, "zones" => [zone_param("Zone A")])
    assert_equal "completed", cleared["status"], cleared.inspect
    assert_equal %w[spc_LLLLLLLLLLLL spc_BBBBBBBBBBBB spc_HHHHHHHHHHHH].sort, cleared.dig("value", "space_ids").sort
    assert_equal before + 1, @model.operations.length
    assert_equal "by_program", zone("Zone A")["airflow_mode"]
    assert(%w[Living Bath Hall].all? { |name| rates(name).empty? })
    Sketchup.undo
    assert_equal "detailed", zone("Zone A")["airflow_mode"]
    assert_equal({ "v_sup_m3h" => 60.0 }, rates("Living"))
  end

  def test_from_program_on_a_by_program_zone_writes_nothing
    before = @model.operations.length
    cleared = invoke(CLEAR, "zones" => [zone_param("Zone B")])
    assert_equal ["completed", []], [cleared["status"], cleared.dig("value", "space_ids")]
    assert_equal before, @model.operations.length
  end

  # All or nothing: a locked Space would stay rated and keep its Zone detailed, so nothing is written.
  def test_from_program_refuses_the_whole_zone_when_one_space_cannot_be_written
    hall = @model.entities.to_a.first.entities.to_a.last
    hall.locked = true
    refused = invoke(CLEAR, "zones" => [zone_param("Zone A")])
    assert_equal %w[refused target.locked], refused.values_at("status", "code")
    assert_equal({ "v_sup_m3h" => 60.0 }, rates("Living"))
    assert_equal "detailed", zone("Zone A")["airflow_mode"]
  end

  # It blocks the METr and WUFI-Passive exporters, whose files would give the Zone no floor area, and leaves Export
  # HBJSON enabled.
  def test_a_zone_with_no_spaces_is_an_export_warning_that_blocks_only_the_exporters
    @model.entities << zone_group(3000, "C", [])
    findings = query(X::PREFLIGHT).fetch("findings").select { |row| row["code"] == "space.zone_without_spaces" }
    assert_equal [["zon_CCCCCCCCCCCC", false, %w[metr wufi], nil]],
                 findings.map { |row| row.values_at("object_id", "blocks_export", "blocks", "exporters") }
    assert_match(/Zone “Zone C” has no Spaces/, findings.first["message"])
  end

  # A Building Segment that is not certified gets no METr case, so nothing of its floor area is missing from one.
  def test_a_zone_with_no_spaces_in_an_uncertified_segment_has_no_warning
    @model.entities << zone_group(3000, "C", [])
    rows = -> { query(X::PREFLIGHT).fetch("findings").select { |row| row["code"] == "space.zone_without_spaces" } }
    refute_empty rows.call
    uncertify("Main Building")
    assert_empty rows.call
  end

  # Its Locate names the Zone to the Zones Faces Locate, which frames its Faces when the user asks.
  def test_the_no_spaces_warning_locates_the_zone_by_its_faces
    @model.entities << zone_group(3000, "C", [floor_face(3001, rectangle(20, 0, 3, 4))])
    findings = query(X::PREFLIGHT).fetch("findings").select { |row| row["code"] == "space.zone_without_spaces" }
    assert_equal [{ "name" => "ph_composer.zones.faces.locate",
                    "params" => { "zones" => [{ "zone_id" => "zon_CCCCCCCCCCCC", "zone_path" => [3000] }] } }],
                 findings.map { |row| row["locate"] }
  end

  # A copied Zone is one finding whose Locate names every occurrence.
  def test_the_no_spaces_locate_names_every_occurrence_of_a_copied_zone
    zones = [{ "zone_id" => "zon_E", "zone_path" => [1], "name" => "E", "space_count" => 0 },
             { "zone_id" => "zon_E", "zone_path" => [2], "name" => "E", "space_count" => 0 }]
    found = X.without_spaces_findings(zones, {})
    assert_equal [[{ "zone_id" => "zon_E", "zone_path" => [1] }, { "zone_id" => "zon_E", "zone_path" => [2] }]],
                 found.map { |row| row.dig("locate", "params", "zones") }
  end

  # A Zone in no Building Segment leaves export with everything in it, so its emptiness is not reported; a copied
  # Zone's occurrences are read together by id, as its Spaces' membership is.
  def test_the_no_spaces_warning_skips_a_left_out_zone_and_reads_a_copy_by_id
    zones = [{ "zone_id" => "zon_A", "name" => "A", "space_count" => 2 },
             { "zone_id" => "zon_A", "name" => "A", "space_count" => 0 },
             { "zone_id" => "zon_O", "name" => "Out", "space_count" => 0 },
             { "zone_id" => "zon_E", "name" => "Empty", "space_count" => 0 }]
    found = X.without_spaces_findings(zones, { "zon_O" => "Out" })
    assert_equal ["zon_E"], found.map { |row| row.fetch("object_id") }
  end

  # A Space named to Zone C but drawn inside Zone O, which is in no Building Segment, leaves export with Zone O: Zone C
  # is counted without it, and the Space is not described as exporting beside Zone C.
  def test_a_space_drawn_inside_a_left_out_zone_leaves_with_it_from_every_preflight_row
    @model.entities << zone_group(3000, "C", [floor_face(3001, rectangle(0, 20, 5, 5))])
    stray = space_group(4100, space_record("S", :number => "401").merge("zone_id" => "zon_CCCCCCCCCCCC"),
                        [volume_group(4110, volume_record("S"), [floor_face(4111, rectangle(40, 0, 1, 1),
                                                                            segment_record("S"))])])
    left_out = zone_group(4000, "O", [stray])
    evidence = { "source_model_id" => "model", "building_segment" => nil, "level" => nil }
    PhComposer::Zones::ZONE_STORE.write(left_out, { "id" => "zon_OOOOOOOOOOOO", "schema_version" => 3,
                                                    "name" => "Zone O", "ground_depth_mm" => 0.0,
                                                    "building_segment_id" => nil, "level_id" => nil,
                                                    "choice_evidence" => evidence })
    @model.entities << left_out
    codes = %w[space.zone_left_out space.zone_without_spaces space.offset_from_zone]
    rows = query(X::PREFLIGHT).fetch("findings").select { |row| codes.include?(row["code"]) }
    assert_equal [["space.zone_left_out", "zon_OOOOOOOOOOOO", nil],
                  ["space.zone_without_spaces", "zon_CCCCCCCCCCCC", %w[metr wufi]]],
                 rows.map { |row| row.values_at("code", "object_id", "blocks") }.sort_by(&:first)
  end
end
