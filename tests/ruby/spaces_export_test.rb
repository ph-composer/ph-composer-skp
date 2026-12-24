# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/segment_certification"
require_relative "../support/space_fixtures"
require_relative "../support/assembly_record_fixtures"

# The Spaces export section on the reference model: one record per Space with its Zone, stored airflows only,
# Volumes with their prism and Floor Segments with their projected loops; the preflight's rows with whether
# each blocks and where it is; and the metadata boundary (context/CONTRACTS.md, "Translation sections and
# artifacts").
class SpacesExportTest < PhComposerTestCase
  include SegmentCertificationSupport
  include SpaceFixtures
  include AssemblyRecordFixtures

  X = PhComposer::Spaces::ExportProjection
  API = PhComposer::API

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
  end

  def reader
    snapshot = PhComposer::Export::GeometrySnapshot.capture(@model, :revision => 0)
    catalog = PhComposer::Registry.current.catalog
    PhComposer::Export::SnapshotReader.new(
      PhComposer::Export::RecordReader.new(PhComposer::Records::Engine.new(@model, catalog), catalog), snapshot
    )
  end

  def records
    read = reader
    read.within(X::SECTION) { X.records(read) }
  end

  def test_each_space_leaves_with_its_zone_its_stored_airflows_and_its_volumes
    reference_model
    rows = records
    assert_equal %w[spc_BBBBBBBBBBBB spc_FFFFFFFFFFFF spc_HHHHHHHHHHHH spc_LLLLLLLLLLLL], rows.map { |row| row["id"] }
    living = rows.find { |row| row["name"] == "Living" }
    assert_equal "zon_AAAAAAAAAAAA", living["zone_id"]
    assert_equal 60.0, living["v_sup_m3h"]
    refute living.key?("v_eta_m3h"), "an absent rate stays absent"
    loft = rows.find { |row| row["name"] == "Loft" }
    assert_equal "zon_BBBBBBBBBBBB", loft["zone_id"]
    refute(%w[v_sup_m3h v_eta_m3h v_tran_m3h].any? { |key| loft.key?(key) })
    hall = rows.find { |row| row["name"] == "Hall" }
    assert_equal 2, hall["volumes"].length
    volume = loft["volumes"].first
    assert_equal 3.0, volume["avg_ceiling_height_m"]
    assert_equal 6, volume["geometry"].length, "the prism: base, top and four sides"
    segment = volume["floor_segments"].first
    assert(segment["loops_m"].first.all? { |point| (point[2] - 1.0).abs < 1e-9 }, "projected to its mean height")
    assert_in_delta 12.0, PhComposer::Spaces::Metrics.projected_area_m2(segment["loops_m"]), 1e-9
  end

  def test_user_data_passes_and_the_reserved_key_blocks
    reference_model
    living_group = @model.entities.to_a.first.entities.to_a.first
    record = PhComposer::Spaces::SPACE_STORE.read(living_group)
    PhComposer::Spaces::SPACE_STORE.write(living_group, record.merge("user_data" => { "client" => "A" }))
    assert_equal({ "client" => "A" }, records.find { |row| row["name"] == "Living" }["user_data"])
    PhComposer::Spaces::SPACE_STORE.write(living_group, record.merge("user_data" => { "ph_composer" => 1 }))
    assert_raises(PhComposer::Export::Blocked) { records }
  end

  # The Space Floor's map leaves beside its Volume's, never as it, and the reserved key in it blocks; the
  # preflight names the Floor.
  def test_the_floor_map_leaves_with_its_volume_and_the_reserved_key_blocks
    reference_model
    volume_group = @model.entities.to_a.first.entities.to_a.first.entities.to_a.first
    record = PhComposer::Spaces::VOLUME_STORE.read(volume_group)
    PhComposer::Spaces::VOLUME_STORE.write(volume_group, record.merge("floor_user_data" => { "firm" => "floor" }))
    volume = records.find { |row| row["name"] == "Living" }.fetch("volumes").first
    assert_equal({ "firm" => "floor" }, volume.fetch("floor_user_data"))
    refute volume.key?("user_data")

    PhComposer::Spaces::VOLUME_STORE.write(volume_group, record.merge("floor_user_data" => { "ph_composer" => 1 }))
    assert_raises(PhComposer::Export::Blocked) { records }
    result = API.query(:context => @context, :name => X::PREFLIGHT)
    blocking = result.dig("value", "findings").select { |row| row["blocks_export"] }
    assert_equal [["export.blocked", record.fetch("floor_id")]],
                 blocking.map { |row| row.values_at("code", "object_id") }
  end

  def host(group, zone_id)
    PhComposer::Spaces::SPACE_STORE.write(group, space_record("R", :number => "1").merge("zone_id" => zone_id))
  end

  def test_a_space_at_the_root_exports_in_the_zone_its_record_names
    @model.entities << zone_group(1000, "A", [])
    @model.entities << zone_group(2000, "B", [])
    root = space_group(3000, space_record("R", :number => "1"),
                       [volume_group(3010, volume_record("R"), [floor_face(3011, rectangle(0, 0, 2, 2),
                                                                           segment_record("R"))])])
    host(root, "zon_AAAAAAAAAAAA")
    @model.entities << root
    assert_equal "zon_AAAAAAAAAAAA", records.find { |row| row["id"] == "spc_RRRRRRRRRRRR" }["zone_id"]

    host(root, "zon_BBBBBBBBBBBB")
    assert_equal "zon_BBBBBBBBBBBB", records.find { |row| row["id"] == "spc_RRRRRRRRRRRR" }["zone_id"]
  end

  def test_a_space_whose_zone_is_gone_blocks_the_section_with_its_own_code
    @model.entities << zone_group(1000, "A", [])
    root = space_group(3000, space_record("R", :number => "1").merge("zone_id" => "zon_GONEGONEGONE"), [])
    @model.entities << root
    assert_equal "space.zone_missing", assert_raises(PhComposer::Export::Blocked) { records }.code
  end

  def test_a_space_outside_every_zone_a_missing_height_and_a_copy_each_refuse_the_section
    @model.entities << space_group(1100, space_record("L", :number => "101"),
                                   [volume_group(1110, volume_record("L"), [floor_face(1111, rectangle(0, 0, 1, 1),
                                                                                       segment_record("L"))])])
    assert_equal "space.outside_zone", assert_raises(PhComposer::Export::Blocked) { records }.code
    @model.entities.clear!
    reference_model
    bath_volume = @model.entities.to_a.first.entities.to_a[1].entities.to_a.first
    PhComposer::Spaces::VOLUME_STORE.write(bath_volume, volume_record("B", :height => nil))
    assert_equal "space.height_missing", assert_raises(PhComposer::Export::Blocked) { records }.code
    PhComposer::Spaces::VOLUME_STORE.write(bath_volume, volume_record("B", :height => 2.4))
    zone = @model.entities.to_a.first
    living = zone.entities.to_a.first
    copy = Sketchup::Group.new(1900, living.entities)
    copy.set_attribute(PhComposer::Spaces::SPACE_STORE.dictionary, "record",
                       living.get_attribute(PhComposer::Spaces::SPACE_STORE.dictionary, "record"))
    zone.entities << copy
    treat_duplicates_as_existing(@model)
    assert_equal "space.duplicate_identity", assert_raises(PhComposer::Export::Blocked) { records }.code
  end

  def test_the_preflight_reports_each_finding_with_its_block_and_locate
    reference_model
    hall_volume = @model.entities.to_a.first.entities.to_a[2].entities.to_a.first
    PhComposer::Spaces::VOLUME_STORE.write(hall_volume, volume_record("H", :height => nil))
    value = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value")
    height = value.fetch("findings").find { |row| row["code"] == "space.height_missing" }
    assert_equal true, height["blocks_export"]
    assert_equal "ph_composer.spaces.locate", height.dig("locate", "name")
    assert_equal({ "volume_id" => "vol_HHHHHHHHHHHH", "entity_path" => [1000, 1300, 1310] },
                 height.dig("locate", "params", "reference"))
    blocking = PhComposer::Spaces::Findings::BLOCKS_EXPORT
    assert(value.fetch("findings").all? { |row| row["blocks_export"] == blocking.fetch(row["code"]) })
  end

  def test_overlapping_floor_segments_are_reported_and_the_space_still_exports
    faces = [floor_face(1111, rectangle(0, 0, 3, 3), segment_record("L")),
             floor_face(1112, rectangle(1, 1, 3, 3, 2), segment_record("M"))]
    @model.entities << zone_group(1000, "A", [space_group(1100, space_record("L", :number => "101"),
                                                          [volume_group(1110, volume_record("L"), faces)])])
    row = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value").fetch("findings")
             .find { |finding| finding["code"] == "space.floor_overlap" }
    assert_equal ["vol_LLLLLLLLLLLL", false], row.values_at("object_id", "blocks_export")
    assert_equal({ "volume_id" => "vol_LLLLLLLLLLLL", "entity_path" => [1000, 1100, 1110] },
                 row.dig("locate", "params", "reference"))
    assert_equal 2, records.first.fetch("volumes").first.fetch("floor_segments").length
  end

  # A Space with no floor area, no Volume or no Floor Segment in any Volume, blocks the METr and WUFI-Passive files (the
  # pinned PHX fails on it), not the HBJSON; an empty Volume beside a floored one in the same Space blocks nothing.
  def test_a_space_with_no_floor_area_blocks_both_exporters_and_an_empty_volume_beside_a_floored_one_does_not
    floored = floor_face(1311, rectangle(0, 0, 2, 2), segment_record("L"))
    @model.entities << zone_group(1000, "A", [
      space_group(1100, space_record("E", :number => "101"), []),
      space_group(1200, space_record("F", :number => "102"), [volume_group(1210, volume_record("F"), [])]),
      space_group(1300, space_record("M", :number => "103"),
                  [volume_group(1310, volume_record("M"), [floored]), volume_group(1320, volume_record("N"), [])])
    ])
    rows = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value").fetch("findings")
              .select { |finding| %w[space.empty space.volume_empty].include?(finding["code"]) }
    assert_equal [["space.empty", "spc_EEEEEEEEEEEE", false, %w[metr wufi]],
                  ["space.volume_empty", "vol_FFFFFFFFFFFF", false, %w[metr wufi]],
                  ["space.volume_empty", "vol_NNNNNNNNNNNN", false, nil]],
                 rows.map { |row| row.values_at("code", "object_id", "blocks_export", "blocks") }
  end

  # The same two floorless Spaces in a Building Segment that is not certified keep their findings and block nothing,
  # since neither file gets a case for it.
  def test_a_space_with_no_floor_area_in_an_uncertified_segment_blocks_no_exporter
    @model.entities << zone_group(1000, "A", [
      space_group(1100, space_record("E", :number => "101"), []),
      space_group(1200, space_record("F", :number => "102"), [volume_group(1210, volume_record("F"), [])])
    ])
    rows = lambda do
      API.query(:context => @context, :name => X::PREFLIGHT).fetch("value").fetch("findings")
         .select { |finding| %w[space.empty space.volume_empty].include?(finding["code"]) }
         .map { |row| row.values_at("code", "blocks") }
    end
    assert_equal [["space.empty", %w[metr wufi]], ["space.volume_empty", %w[metr wufi]]], rows.call
    uncertify("Main Building")
    assert_equal [["space.empty", nil], ["space.volume_empty", nil]], rows.call
  end

  def test_disconnected_floor_segments_are_reported_and_the_space_still_exports
    faces = [floor_face(1111, rectangle(0, 0, 2, 2), segment_record("L")),
             floor_face(1112, rectangle(5, 0, 2, 2), segment_record("M"))]
    @model.entities << zone_group(1000, "A", [space_group(1100, space_record("L", :number => "101"),
                                                          [volume_group(1110, volume_record("L"), faces)])])
    row = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value").fetch("findings")
             .find { |finding| finding["code"] == "space.floor_disconnected" }
    assert_equal ["vol_LLLLLLLLLLLL", false], row.values_at("object_id", "blocks_export")
    assert_equal 2, records.first.fetch("volumes").first.fetch("floor_segments").length
  end

  def test_a_zone_warning_names_its_zone_and_a_stray_copy_offers_its_repair
    reference_model
    living = @model.entities.to_a.first.entities.to_a.first
    record = PhComposer::Spaces::SPACE_STORE.read(living)
    PhComposer::Spaces::SPACE_STORE.write(living, record.merge("v_sup_m3h" => 200.0, "v_eta_m3h" => 10.0))
    orphan = volume_group(5000, volume_record("O"), [])
    @model.entities << orphan
    copy = Sketchup::Group.new(5001, orphan.entities)
    copy.set_attribute(PhComposer::Spaces::VOLUME_STORE.dictionary, "record",
                       orphan.get_attribute(PhComposer::Spaces::VOLUME_STORE.dictionary, "record"))
    @model.entities << copy
    treat_duplicates_as_existing(@model)
    value = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value")
    assert_nil value.fetch("findings").find { |row| row["code"] == "space.airflow_imbalance" },
               "a Zone's supply and extract are not checked against each other"
    duplicate = value.fetch("findings").find { |row| row["code"] == "space.duplicate_identity" }
    assert_equal "vol_OOOOOOOOOOOO", duplicate["object_id"]
    assert(value.fetch("repairs").any? { |row| row["action"] == "ph_composer.spaces.make_independent" })
  end

  def test_the_report_schedules_each_zone_with_its_totals_names_off_to_the_side_spaces_and_reads_ip
    living = { "space_id" => "spc_L", "zone_id" => "zon_A", "zone_name" => "Zone A",
               "building_segment" => "Main Building", "number" => "101",
               "name" => "Living", "floor_area_m2" => 12.0, "weighted_area_m2" => 12.0, "net_volume_m3" => 30.0,
               "height_m" => 2.5, "offset_from_zone" => false, "v_sup_m3h" => 60.0, "v_eta_m3h" => 0.0,
               "v_tran_m3h" => 0.0 }
    loft = living.merge("space_id" => "spc_F", "zone_id" => "zon_B", "zone_name" => "Zone B", "number" => "201",
                        "name" => "Loft", "offset_from_zone" => true, "v_sup_m3h" => nil, "v_eta_m3h" => nil,
                        "v_tran_m3h" => nil)
    fields = { "space_schedule" => [living, loft],
               "space_zone_totals" => [{ "zone_id" => "zon_A", "floor_area_m2" => 12.0, "weighted_area_m2" => 12.0,
                                         "net_volume_m3" => 30.0 }],
               "space_segment_totals" => [{ "building_segment" => "Main Building", "floor_area_m2" => 24.0,
                                            "weighted_area_m2" => 24.0, "net_volume_m3" => 60.0 }] }
    contributor = PhComposer::Registry.current.export_contributors.fetch(X::SECTION)
    html = X.report(PhComposer::Export::ResultView.new({ X::SECTION => fields }, contributor), "SI").join
    assert_includes html, "<h3>Zone A</h3>"
    assert_includes html, "Zone total"
    assert_includes html, "Main Building"
    assert_match(/Drawn outside its Zone.*201 Loft \(Zone B\)/, html)
    assert_includes html, "<td>By Program</td>", "a Space in a By Program Zone reads By Program"
    zone_a = html[/<h3>Zone A<\/h3>.*?<\/table>/m]
    assert_includes zone_a, "<td>Zone total</td><td></td><td>12.00</td><td>12.00</td><td></td><td>30.00</td>" \
                            "<td>60.00</td><td>0.00</td><td>0.00</td>", "Zone A's airflows are summed"
    zone_b = html[/<h3>Zone B<\/h3>.*?<\/table>/m]
    assert_includes zone_b, "<td>\u2014</td>", "a By Program Zone shows a dash"
    ip = X.report(PhComposer::Export::ResultView.new({ X::SECTION => fields }, contributor), "IP").join
    assert_includes ip, "ft²"
    assert_includes ip, "<td>35.31</td>", "60 m3/h in cfm"
    assert_includes ip, "129.17", "12 m2 in square feet"
  end

  def test_a_space_drawn_beside_its_zone_is_named_by_the_preflight_and_flagged_in_its_record
    # The Zone's own floor, 5 by 5 m, sets its extents.
    wall = floor_face(1900, rectangle(0, 0, 5, 5))
    inside = space_group(1100, space_record("L", :number => "101"),
                         [volume_group(1110, volume_record("L"), [floor_face(1111, rectangle(1, 0, 1, 1),
                                                                             segment_record("L"))])])
    beside = space_group(1200, space_record("F", :number => "201"),
                         [volume_group(1210, volume_record("F"), [floor_face(1211, rectangle(20, 0, 1, 1),
                                                                             segment_record("F"))])])
    @model.entities << zone_group(1000, "A", [wall, inside, beside])
    value = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value")
    offset = value.fetch("findings").select { |row| row["code"] == "space.offset_from_zone" }
    assert_equal [["spc_FFFFFFFFFFFF", false]], offset.map { |row| row.values_at("object_id", "blocks_export") }
    assert_equal({ "spc_FFFFFFFFFFFF" => true, "spc_LLLLLLLLLLLL" => false },
                 records.to_h { |row| [row["id"], row["offset_from_zone"]] })
  end

  # A Zone drawn to one side of its walls and a Space drawn to the other cross by a wall's thickness: 0.5 m where
  # no Wall Assembly says, else the thickest one's, its membranes left out.
  def test_a_space_may_cross_its_zone_by_the_thickness_of_a_wall
    fixture_materials.each_value { |row| Assemblies::Materials::Schema::KIND.store.write(@model, row) }
    layers = reference_layers + [[600.0, [[1000.0, "membrane"]]]]
    Assemblies::Assembly::Schema::KIND.store.write(@model, fixture_assembly(layers))
    wall = floor_face(1900, [[0, 0, 0], [5, 0, 0], [5, 0, 3], [0, 0, 3]])
    crossing = { "F" => 0.45, "L" => 0.19 }.map.with_index do |(letter, by), index|
      segment = floor_face(1111 + (index * 100), rectangle(5 - 1 + by, 0, 1, 1), segment_record(letter))
      space_group(1100 + (index * 100), space_record(letter, :number => "10#{index}"),
                  [volume_group(1110 + (index * 100), volume_record(letter), [segment])])
    end
    @model.entities << zone_group(1000, "A", [wall, floor_face(1901, rectangle(0, 0, 5, 5)), *crossing])

    { nil => [], "asm_AAAAAAAAAAAA" => ["spc_FFFFFFFFFFFF"] }.each do |assembly_id, outside|
      PhComposer::Zones::Faces::FACE_STORE.write(wall, { "id" => "fac_WWWWWWWWWWWW", "schema_version" => 1,
                                                         "face_type" => "Wall", "boundary_condition" => "Outdoors",
                                                         "assembly_id" => assembly_id }.compact)
      rows = API.query(:context => @context, :name => X::PREFLIGHT).dig("value", "findings")
      assert_equal outside, rows.select { |row| row["code"] == "space.offset_from_zone" }.map { |row| row["object_id"] }
      assert_equal outside, records.select { |row| row["offset_from_zone"] }.map { |row| row["id"] }
    end
  end

  def test_the_wall_allowance_is_the_thickest_wall_assembly_and_skips_other_faces
    faces = [%w[Wall thin], %w[Wall thick], %w[Floor slab], %w[Wall unknown]].map do |type, id|
      { "face_type" => type, "assembly_id" => id }
    end
    thickest = PhComposer::Zones::Faces::WallThickness.thickest(
      faces + [nil, {}], { "thin" => 0.1, "thick" => 0.4, "slab" => 0.9 }
    )
    assert_equal 0.4, thickest
  end

  # The Zone totals measure only Spaces in exported Zones: a Space beside its Zone naming one in no Building Segment
  # leaves with it before its Volumes are measured, so a Floor Segment there that cannot be measured stops nothing.
  def test_zone_totals_leave_out_a_space_naming_a_zone_in_no_building_segment_before_measuring_it
    @model.entities << zone_group(1000, "A", [space_group(1100, space_record("L", :number => "101"),
                                                          [volume_group(1110, volume_record("L"),
                                                                        [floor_face(1111, rectangle(0, 0, 2, 3),
                                                                                    segment_record("L"))])])])
    left_out = zone_group(2000, "O", [])
    record = PhComposer::Zones::ZONE_STORE.read(left_out)
    PhComposer::Zones::ZONE_STORE.write(left_out, record.merge("schema_version" => 3, "building_segment_id" => nil))
    @model.entities << left_out
    unmeasurable = segment_record("B").reject { |key, _| key == "weighting_factor" }
    beside = space_group(3000, space_record("B", :number => "201").merge("zone_id" => "zon_OOOOOOOOOOOO"),
                         [volume_group(3010, volume_record("B"),
                                       [floor_face(3011, rectangle(10, 0, 1, 1), unmeasurable)])])
    @model.entities << beside
    read = reader
    totals = read.within(X::SECTION) { X.zone_totals(read) }
    assert_equal [["zon_AAAAAAAAAAAA", 1, 6.0]],
                 totals.map { |row| row.values_at("zone_id", "space_count", "floor_area_m2") }
  end

  # A Face that has left the Zone's envelope sets none of its extents, live or in the snapshot.
  def test_the_offset_leaves_out_a_face_outside_the_zone_envelope
    excluding = PhComposer::Records::EntityStore.new("ph_composer.test_spaces_envelope",
                                                     :excludes_from_envelope => true)
    far = floor_face(1901, rectangle(20, 0, 5, 5))
    beside = space_group(1200, space_record("F", :number => "201"),
                         [volume_group(1210, volume_record("F"), [floor_face(1211, rectangle(20, 0, 1, 1),
                                                                             segment_record("F"))])])
    @model.entities << zone_group(1000, "A", [floor_face(1900, rectangle(0, 0, 5, 5)), far, beside])
    [true, false].each do |excluded|
      excluded ? excluding.write(far, "schema_version" => 1) : excluding.delete(far)
      value = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value")
      offset = value.fetch("findings").select { |row| row["code"] == "space.offset_from_zone" }
      assert_equal(excluded ? ["spc_FFFFFFFFFFFF"] : [], offset.map { |row| row["object_id"] })
      assert_equal({ "spc_FFFFFFFFFFFF" => excluded }, records.to_h { |row| [row["id"], row["offset_from_zone"]] })
    end
  end

  # The extents are the Zone occurrence first in path order when a copy repeats its id, and a Face in a plain
  # Group inside a Space is the Space's, not the Zone's.
  def test_the_offset_reads_the_first_zone_copy_by_path_and_skips_faces_inside_spaces
    @model.entities << zone_group(3000, "A", [floor_face(3900, rectangle(20, 0, 5, 5))])
    clutter = Sketchup::Group.new(1120, Sketchup::Entities.new([floor_face(1121, rectangle(20, 0, 5, 5))]))
    inside = space_group(1100, space_record("L", :number => "101"),
                         [volume_group(1110, volume_record("L"), [floor_face(1111, rectangle(1, 0, 1, 1),
                                                                             segment_record("L"))]), clutter])
    beside = space_group(1200, space_record("F", :number => "201"),
                         [volume_group(1210, volume_record("F"), [floor_face(1211, rectangle(20, 0, 1, 1),
                                                                             segment_record("F"))])])
    @model.entities << zone_group(1000, "A", [floor_face(1900, rectangle(0, 0, 5, 5)), inside, beside])
    assert_equal({ "spc_FFFFFFFFFFFF" => true, "spc_LLLLLLLLLLLL" => false },
                 records.to_h { |row| [row["id"], row["offset_from_zone"]] })
  end

  def test_offset_findings_reads_each_zone_extents_once_across_its_spaces
    wall = floor_face(1900, rectangle(0, 0, 5, 5))
    inside = space_group(1100, space_record("L", :number => "101"),
                         [volume_group(1110, volume_record("L"), [floor_face(1111, rectangle(1, 0, 1, 1),
                                                                             segment_record("L"))])])
    beside = space_group(1200, space_record("F", :number => "201"),
                         [volume_group(1210, volume_record("F"), [floor_face(1211, rectangle(20, 0, 1, 1),
                                                                             segment_record("F"))])])
    @model.entities << zone_group(1000, "A", [wall, inside, beside])
    face_calls = 0
    original_faces = PhComposer::Zones::Occurrences.method(:faces)
    findings = PhComposer::Zones::Occurrences.stub(:faces, lambda { |zone, **kwargs|
      face_calls += 1
      original_faces.call(zone, **kwargs)
    }) do
      X.offset_findings(@model)
    end
    assert_equal ["spc_FFFFFFFFFFFF"], findings.map { |row| row.fetch("object_id") }
    assert_equal 1, face_calls
    preflight = API.query(:context => @context, :name => X::PREFLIGHT).fetch("value")
    offset = preflight.fetch("findings").select { |row| row["code"] == "space.offset_from_zone" }
    assert_equal ["spc_FFFFFFFFFFFF"], offset.map { |row| row["object_id"] }
  end

  # Spaces writes no PH-Composer entry of its own on a Space, so a user's keys pass and a ph_composer leaf on a
  # Space refuses.
  def test_the_metadata_guard_passes_user_keys_and_refuses_an_undeclared_reserved_leaf
    assert_empty PhComposer::Registry.current.export_contributors.fetch(X::SECTION).user_data_keys
    space = { "type" => "Space", "user_data" => { "client" => "A" } }
    assert PhComposer::Export::Privacy.validate!(translation_result(JSON.generate(space)))
    space["user_data"]["ph_composer"] = { "secret" => "local" }
    assert_raises(PhComposer::CodedError) do
      PhComposer::Export::Privacy.validate!(translation_result(JSON.generate(space)))
    end
  end

  private

  def translation_result(hbjson)
    { "schema_version" => 1, "run_id" => "run", "state" => "complete",
      "summary" => { "objects" => 1, "unavailable" => 0, "findings" => 0, "publishable" => true },
      "sections" => [], "findings" => [], "failure" => nil,
      "canonical_model" => { "hbjson" => hbjson, "rooms" => 0, "faces" => 0, "surface_pairs" => 0 } }
  end
end
