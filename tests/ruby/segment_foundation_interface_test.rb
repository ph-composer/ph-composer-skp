# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/construction_export_fixtures"
require_relative "../support/zone_options"

# Foundation interfaces on Building Segments, over a synthetic model of three box Zones: Living and Kitchen in House,
# whose floors are Ground, and Annex in ADU, whose floor is Ground only where a test says so; then Spare, a Segment no
# Zone names. The interfaces are the feature's extension on each Segment record, saved through Zones' settings Save.
# At export the feature claims them on the Segment kind and writes one record per complete interface, on the
# Segment's exported Zone with the lowest id. The golden feeds the PHX round trip
# (tests/python/test_foundation_phx_round_trip.py).
class SegmentFoundationInterfaceTest < PhComposerTestCase
  include ConstructionExportFixtures
  include FixtureFiles
  include ZoneOptionsSupport

  API = PhComposer::API
  Z = PhComposer::Zones
  O = Z::Options
  F = PhComposer::FoundationInterface
  S = F::Segment
  NAMESPACE = S::NAMESPACE
  SECTION = F::InterfaceExport::SECTION
  FIXTURE = File.join(TESTS_ROOT, "fixtures", "segments", "foundation_extraction.json")
  CHOICES = File.join(TESTS_ROOT, "fixtures", "segments", "foundation_choices.json")

  BASEMENT = { "type" => "heated_basement",
               "values" => { "floor_area_m2" => 69.56, "floor_u_w_m2k" => 0.21, "exposed_perimeter_m" => 33.6,
                             "depth_below_grade_m" => 2.4, "wall_u_w_m2k" => 0.18 } }.freeze
  SLAB = { "type" => "slab_on_grade",
           "values" => { "floor_area_m2" => 16.0, "floor_u_w_m2k" => 0.25, "exposed_perimeter_m" => 16.0 } }.freeze
  CRAWLSPACE = { "type" => "suspended_floor",
                 "values" => { "floor_area_m2" => 20.0, "floor_u_w_m2k" => 0.15, "exposed_perimeter_m" => 18.0,
                               "crawlspace_wall_height_m" => 0.6, "crawlspace_wall_u_w_m2k" => 0.3,
                               "crawlspace_floor_u_w_m2k" => nil, "vent_opening_m2" => nil } }.freeze
  # A slab on grade with every value blank: each follows the Model.
  BLANK_SLAB = { "type" => "slab_on_grade",
                 "values" => { "floor_area_m2" => nil, "floor_u_w_m2k" => nil, "exposed_perimeter_m" => nil } }.freeze
  # A slab on grade with no floor U-value or perimeter: it has no default for either.
  OPEN_SLAB = { "type" => "slab_on_grade",
                "values" => { "floor_area_m2" => 12.0, "floor_u_w_m2k" => nil, "exposed_perimeter_m" => nil } }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @assembly_id = seed_export_construction
  end

  # ---------------------------------------------------------------- the extension

  # The golden also holds the result fields the export contributor declares, which the Python result must match.
  def test_the_types_their_values_and_the_defaults_are_these
    types = S::TYPES.transform_values { |type| { "label" => type.label, "keys" => type.keys } }
    values = S::VALUES.transform_values do |value|
      { "label" => value.label, "quantity" => value.quantity, "above_zero" => value.above_zero,
        "default" => value.default }
    end
    write_or_compare(CHOICES, { "types" => types, "values" => values, "limit" => S::LIMIT,
                                "result_fields" => F::InterfaceExport::RESULT })
    assert_equal S::VALUES.keys, S::TYPES.values.flat_map(&:keys).uniq.sort_by { |key| S::VALUES.keys.index(key) }
  end

  def test_a_segment_reads_no_interface_until_saved_then_its_interfaces_in_one_undo_step
    reference
    house = segment_id("House")
    assert_equal({ "id" => house, "values" => S::EMPTY, "stored" => false, "extension_status" => nil,
                   "interfaces" => [] }, query(F::READ, "id" => house))
    operations = @model.operations.length

    assert_equal [NAMESPACE], completed(save(house, { "interfaces" => [BASEMENT, CRAWLSPACE] })).fetch("namespaces")

    assert_equal operations + 1, @model.operations.length
    read = query(F::READ, "id" => house)
    assert_equal({ "interfaces" => [BASEMENT, CRAWLSPACE] }, read.fetch("values"))
    assert_equal [true, "understood"], read.values_at("stored", "extension_status")
    crawlspace = read.fetch("interfaces").last
    assert_equal [2, "suspended_floor", "Suspended floor", []],
                 crawlspace.values_at("number", "type", "name", "missing")
    assert_equal [5.678, 0.0], crawlspace.fetch("values").values_at("crawlspace_floor_u_w_m2k", "vent_opening_m2")
    assert_equal %w[default default], crawlspace.fetch("sources").values_at("crawlspace_floor_u_w_m2k",
                                                                            "vent_opening_m2")
    assert_equal "entered", crawlspace.dig("sources", "floor_area_m2")
    @model.undo
    assert_equal false, query(F::READ, "id" => house).fetch("stored")
  end

  def test_a_payload_that_is_not_one_refuses_and_writes_nothing
    reference
    house = segment_id("House")
    revision = @session.revision
    basement = BASEMENT.fetch("values")
    payloads = [
      { "interfaces" => [BASEMENT, SLAB, CRAWLSPACE, SLAB] },
      { "interfaces" => [BASEMENT.merge("type" => "unheated_basement")] },
      { "interfaces" => [BASEMENT.merge("values" => basement.reject { |key, _| key == "wall_u_w_m2k" })] },
      { "interfaces" => [SLAB.merge("values" => SLAB.fetch("values").merge("depth_below_grade_m" => 1.0))] },
      { "interfaces" => [BASEMENT.merge("note" => "x")] },
      { "interfaces" => [BASEMENT.merge("values" => basement.merge("floor_area_m2" => 0))] },
      { "interfaces" => [BASEMENT.merge("values" => basement.merge("floor_u_w_m2k" => -0.1))] },
      { "interfaces" => [BASEMENT.merge("values" => basement.merge("depth_below_grade_m" => -1))] },
      { "interfaces" => [BASEMENT.merge("values" => basement.merge("exposed_perimeter_m" => "33"))] },
      { "interfaces" => BASEMENT },
      { "interfaces" => [BASEMENT], "extra" => 1 },
      {}
    ]
    payloads.each do |payload|
      outcome = save(house, payload)
      assert_equal %w[refused validation.failed], outcome.values_at("status", "code"), payload.inspect
    end
    assert_equal revision, @session.revision
    assert_equal false, query(F::READ, "id" => house).fetch("stored")
  end

  def test_zero_is_a_depth_a_height_and_an_opening_and_three_interfaces_are_the_most
    assert_empty S.problems({ "interfaces" => [BASEMENT, SLAB, CRAWLSPACE] })
    zeros = CRAWLSPACE.merge("values" => CRAWLSPACE.fetch("values").merge("crawlspace_wall_height_m" => 0,
                                                                          "vent_opening_m2" => 0.0))
    basement = BASEMENT.merge("values" => BASEMENT.fetch("values").merge("depth_below_grade_m" => 0))
    assert_empty S.problems({ "interfaces" => [zeros, basement] })
    assert_equal ["interfaces must be a list of up to 3 foundation interfaces"],
                 S.problems({ "interfaces" => [SLAB, SLAB, SLAB, SLAB] })
  end

  def test_a_repeated_type_is_numbered_and_each_keeps_its_place
    assert_equal ["Slab on grade 1", "Heated basement", "Slab on grade 2"],
                 S.names(%w[slab_on_grade heated_basement slab_on_grade])
    interfaces = S.interfaces({ "interfaces" => [OPEN_SLAB, SLAB] })
    assert_equal [[1, %w[floor_u_w_m2k exposed_perimeter_m]], [2, []]],
                 interfaces.map { |row| row.values_at("number", "missing") }
    assert_equal [nil, nil], interfaces.first.fetch("sources").values_at("floor_u_w_m2k", "exposed_perimeter_m")
  end

  # ---------------------------------------------------------------- the checks

  def test_ground_faces_with_no_interface_warn_until_one_is_added
    reference
    house = segment_id("House")
    assert_equal [[F::Codes::MISSING, house, SECTION, false]],
                 rows.map { |row| row.values_at("code", "object_id", "section", "blocks_export") }
    assert_match(/Building Segment House has Ground Faces and no foundation interface/, rows.first.fetch("message"))
    assert_match(/Add one under Foundation in the Segment's settings\.\z/, rows.first.fetch("message"))

    completed(save(house, { "interfaces" => [SLAB] }))
    assert_empty rows
    # The panel's Foundation section opens its editor only on this version's envelope, as the options read gives it.
    stored = query("#{O::PREFIX}.all").fetch("building_segments").find { |row| row.fetch("id") == house }
    assert_equal [1, { "interfaces" => [SLAB] }],
                 stored.dig("extension_data", NAMESPACE).values_at("schema_version", "payload")
  end

  # Each row's Locate opens the Segment's settings dialog, where the Foundation section is.
  def test_a_rows_locate_opens_its_segments_settings
    reference
    house = segment_id("House")
    locate = rows.first.fetch("locate")
    assert_equal({ "name" => F::Preflight::LOCATE, "params" => { "building_segment_id" => house } }, locate)
    opened = []
    @session.define_singleton_method(:open_in_panel) { |owner, intent| opened << [owner, intent] }
    assert_equal({ "opened" => true },
                 completed(API.view(:context => @context, :name => locate.fetch("name"),
                                    :params => locate.fetch("params"))))
    assert_equal [["ph_composer.zones", { "segmentSettings" => house }]], opened
  end

  def test_an_interface_with_a_value_missing_warns_and_is_left_out
    reference
    house = segment_id("House")
    completed(save(house, { "interfaces" => [SLAB, OPEN_SLAB] }))

    assert_equal [[F::Codes::VALUE_MISSING, house]], rows.map { |row| row.values_at("code", "object_id") }
    assert_equal "The Slab on grade 2 foundation interface of Building Segment House has no floor U-value and " \
                 "exposed perimeter entered or found in the Model, so it is left out of the export. Two interfaces " \
                 "could cover these floors, so none is worked out. Enter them under Foundation in the Segment's " \
                 "settings.",
                 rows.first.fetch("message")
    records = extract.document.dig("sections", SECTION, "records")
    assert_equal ["Slab on grade 1"], records.map { |row| row.fetch("name") }
  end

  # A snapshot the export refuses (here an Edge under a singular transform, in a Zone) is named by the check that owns
  # it; this one still names the missing value, which needs no geometry, and guesses nothing about Ground Faces.
  def test_a_refused_snapshot_still_names_a_missing_value_and_nothing_about_ground
    reference
    house = segment_id("House")
    completed(save(house, { "interfaces" => [OPEN_SLAB] }))
    box_group("Living").entities << singular_group

    assert_equal [[F::Codes::VALUE_MISSING, house]], rows.map { |row| row.values_at("code", "object_id") }
  end

  # A Segment record that is missing or cannot be read gives no foundation rows (the record check blocks the export
  # on it), and the other Segments keep theirs.
  def test_a_missing_or_unreadable_segment_gives_no_rows_and_the_others_keep_theirs
    reference(:annex_ground => true)
    house, adu = %w[House ADU].map { |name| segment_id(name) }
    completed(save(house, { "interfaces" => [OPEN_SLAB] }))
    stored = O::SEGMENTS.store.read(@model, adu)
    [-> { O::SEGMENTS.store.write(@model, stored.reject { |field, _| field == "name" }) },
     -> { O::SEGMENTS.store.delete(@model, adu) }].each do |change|
      change.call
      assert_equal [[F::Codes::VALUE_MISSING, house]], rows.map { |row| row.values_at("code", "object_id") }
      O::SEGMENTS.store.write(@model, stored)
    end
  end

  def test_an_interface_on_a_segment_with_no_ground_face_warns
    reference
    adu = segment_id("ADU")
    completed(save(adu, { "interfaces" => [SLAB] }))

    found = rows.select { |row| row.fetch("object_id") == adu }
    assert_equal [F::Codes::NO_GROUND], found.map { |row| row.fetch("code") }
    assert_match(/ADU has a foundation interface and no Ground Face/, found.first.fetch("message"))
  end

  def test_a_zone_left_out_of_every_segment_is_not_read
    reference
    completed(save(segment_id("ADU"), { "interfaces" => [SLAB] }))
    move(%w[Living Kitchen], nil)
    assert_empty rows.select { |row| row.fetch("code") == F::Codes::MISSING }, "House exports no Zone"
    move(%w[Annex], nil)
    move(%w[Living Kitchen], "House")

    assert_equal [F::Codes::MISSING], rows.map { |row| row.fetch("code") }, "ADU exports no Zone"
    assert_empty extract.document.dig("sections", SECTION, "records")
  end

  # ---------------------------------------------------------------- export

  def test_export_writes_each_complete_interface_on_its_segments_lowest_zone
    reference(:annex_ground => true)
    house, adu = %w[House ADU].map { |name| segment_id(name) }
    completed(save(house, { "interfaces" => [BASEMENT, OPEN_SLAB, CRAWLSPACE] }))
    completed(save(adu, { "interfaces" => [BLANK_SLAB] }))
    completed(save(segment_id("Spare"), { "interfaces" => [SLAB] }))

    assert_empty preflight.select { |row| row.fetch("blocks_export") }
    extraction = extract
    records = extraction.document.dig("sections", SECTION, "records")
    zones = extraction.document.dig("sections", Z::ExportProjection::SECTION, "records")
    identifiers = zones.to_h { |row| [row.fetch("building_segment"), row.fetch("building_segment_export_identifier")] }
    assert_equal [["#{identifiers.fetch('House')}_foundation_1", "zon_KKKKKKKKKKKK", "House", "Heated basement"],
                  ["#{identifiers.fetch('House')}_foundation_3", "zon_KKKKKKKKKKKK", "House", "Suspended floor"],
                  ["#{identifiers.fetch('ADU')}_foundation_1", "zon_AAAAAAAAAAAA", "ADU", "Slab on grade"]].sort,
                 records.map { |row| row.values_at("id", "zone_id", "building_segment", "name") }.sort
    basement = records.find { |row| row.fetch("type") == "heated_basement" }
    assert_equal BASEMENT.fetch("values"), basement.fetch("values")
    assert_equal(BASEMENT.fetch("values").transform_values { "entered" }, basement.fetch("sources"))
    crawlspace = records.find { |row| row.fetch("type") == "suspended_floor" }
    assert_equal [5.678, 0.0], crawlspace.fetch("values").values_at("crawlspace_floor_u_w_m2k", "vent_opening_m2")
    slab = records.find { |row| row.fetch("type") == "slab_on_grade" }
    assert_equal [{ "floor_area_m2" => 16.0, "floor_u_w_m2k" => 0.2551, "exposed_perimeter_m" => 16.0 }, ["model"]],
                 [slab.fetch("values"), slab.fetch("sources").values.uniq]
    refute_includes JSON.generate(extraction.document), segment_id("Spare"), "Spare's interfaces stay in the Model"
    write_or_compare(FIXTURE, stable(extraction.document))
  end

  # ---------------------------------------------------------------- values from the Model

  # Living and Kitchen are 5 m by 4 m with Outdoors Walls, so a blank Slab on grade follows the Model: 40 m², 36 m,
  # and the one Assembly's 3.75 m²K/W with the floor's inside film. The query and the export read the same values.
  def test_suggest_and_the_export_give_the_same_numbers
    reference
    house = segment_id("House")
    completed(save(house, { "interfaces" => [BLANK_SLAB] }))

    answer = query(F::SUGGEST, "id" => house, "types" => ["slab_on_grade"])
    found = answer.fetch("interfaces").first
    assert_equal({ "floor_area_m2" => 40.0, "floor_u_w_m2k" => 0.2551, "exposed_perimeter_m" => 36.0 },
                 found.fetch("values"))
    assert_equal [{}, %w[zon_KKKKKKKKKKKK zon_LLLLLLLLLLLL], 2, nil],
                 [found.fetch("reasons"), found.fetch("zone_ids"), found.fetch("floor_count"), answer["unreadable"]]
    assert_equal({ "face_count" => 2, "floor_count" => 2, "floor_area_m2" => 40.0, "wall_count" => 0 },
                 answer.fetch("ground"))
    record = extract.document.dig("sections", SECTION, "records").first
    assert_equal found.fetch("values"), record.fetch("values")
    assert_equal(found.fetch("values").transform_values { "model" }, record.fetch("sources"))
    assert_empty rows
  end

  # Shed, in ADU, has a Ground floor against Living's east edge, so that 4 m is a party line between Segments and not
  # exposed: suggest reads every exported Zone, not only House's, and agrees with the export.
  def test_another_segments_ground_floor_against_this_one_is_not_exposed
    @model.entities << box(4000, "S", "Shed", "ADU", [5, 8, 0, 4])
    reference
    house = segment_id("House")
    completed(save(house, { "interfaces" => [BLANK_SLAB] }))

    found = query(F::SUGGEST, "id" => house, "types" => ["slab_on_grade"]).dig("interfaces", 0, "values")
    assert_equal 32.0, found.fetch("exposed_perimeter_m")
    assert_equal found, extract.document.dig("sections", SECTION, "records").first.fetch("values")
  end

  # The Assembly is a Wall's, with Outdoors as its exterior and a ventilated cladding, so its own U-value carries
  # films both sides (1 / (3.75 + 0.13 + 0.13) = 0.2494). A Ground floor takes only the floor's inside film.
  def test_a_ground_floor_takes_its_assemblys_resistance_with_the_floor_film_alone
    reference
    found = query(F::SUGGEST, "id" => segment_id("House"), "types" => ["slab_on_grade"]).fetch("interfaces").first
    assert_equal (1 / (3.75 + 0.17)).round(4), found.dig("values", "floor_u_w_m2k")
  end

  # Suggest reads the Zones alone, so a refusal outside every Zone leaves its values as they were; the export
  # preflight names that refusal (context/CONTRACTS.md, "Values from the Model").
  def test_suggest_reads_only_the_zones
    reference
    house = segment_id("House")
    completed(save(house, { "interfaces" => [OPEN_SLAB] }))
    before = [query(F::SUGGEST, "id" => house, "types" => ["slab_on_grade"]), rows]
    @model.entities << singular_group
    assert_equal before, [query(F::SUGGEST, "id" => house, "types" => ["slab_on_grade"]), rows]
    assert_nil before.first.fetch("unreadable")
  end

  def test_suggest_names_why_the_model_cannot_be_read_and_refuses_an_unknown_segment
    reference
    box_group("Living").entities << singular_group
    answer = query(F::SUGGEST, "id" => segment_id("House"), "types" => ["slab_on_grade"])
    refute_nil answer.fetch("unreadable")
    assert_nil answer.fetch("ground")
    assert_equal "The Model cannot be read: #{answer.fetch('unreadable')}",
                 answer.dig("interfaces", 0, "reasons", "floor_area_m2")

    outcome = API.query(:context => @context, :name => F::SUGGEST,
                        :params => { "id" => "bsg_Ab12Cd34Ef56", "types" => ["slab_on_grade"] })
    assert_equal %w[refused target.not_found], outcome.values_at("status", "code")
  end

  REPORT_ROW = { "id" => "bseg_1_foundation_1", "zone_id" => "zon_KKKKKKKKKKKK", "building_segment" => "House <1>",
                 "type" => "suspended_floor", "name" => "Suspended floor",
                 "values" => S.resolve(CRAWLSPACE).fetch("values"),
                 "sources" => S.resolve(CRAWLSPACE).fetch("sources") }.freeze

  def test_the_report_gives_each_value_in_the_users_units_and_where_it_comes_from
    html = F::InterfaceExport.report({ "foundation_interfaces" => [REPORT_ROW] }, "si").join
    assert_includes html, "<td>House &lt;1&gt;</td><td>Suspended floor</td><td>Floor area</td><td>20 m²</td>" \
                          "<td>Entered</td>"
    assert_includes html, "<td>Crawlspace floor U-value</td><td>5.678 W/(m² K)</td><td>Default</td>"
    imperial = F::InterfaceExport.report({ "foundation_interfaces" => [REPORT_ROW] }, "ip").join
    assert_includes imperial, "<td>Exposed perimeter</td><td>59.06 ft</td>"
    assert_empty F::InterfaceExport.report({}, "si")
  end

  def test_an_invalid_stored_payload_blocks_the_preflight_and_the_export
    reference
    house = segment_id("House")
    stored = O::SEGMENTS.store.read(@model, house)
    envelope = S::EXTENSION.envelope({ "interfaces" => [BASEMENT.merge("type" => "unheated_basement")] })
    O::SEGMENTS.store.write(@model, stored.merge("extension_data" => { NAMESPACE => envelope }))
    assert_equal [false, "invalid"], query(F::READ, "id" => house).values_at("stored", "extension_status")

    blocking = preflight.select { |row| row.fetch("blocks_export") }
    assert_equal [[house, "extension.invalid"]], blocking.map { |row| row.values_at("object_id", "code") }
    assert_equal "extension.invalid", assert_raises(PhComposer::Export::Blocked) { extract }.code
  end

  private

  # Living (x 0 to 5 m, y 0 to 4 m) and Kitchen (y 10 to 14 m) in House and Annex (x 10 to 14 m) in ADU, each 3 m
  # high with every Face classified and sharing none, then Spare, a third Segment no Zone names. House's floors are
  # Ground; Annex's is Outdoors unless `annex_ground`.
  def reference(annex_ground: false)
    @model.entities << box(1000, "L", "Living", "House", [0, 5, 0, 4]) <<
      box(3000, "K", "Kitchen", "House", [0, 5, 10, 14]) <<
      box(2000, "A", "Annex", "ADU", [10, 14, 0, 4], :ground => annex_ground)
    adopt_zone_options
    create_zone_option("building_segment", "Spare")
  end

  def box(base, letter, name, segment, (x0, x1, y0, y1), ground: true)
    faces = box_faces(base, letter, [x0, x1, y0, y1], ground)
    group = Sketchup::Group.new(base, Sketchup::Entities.new(faces), :name => name)
    write_managed_zone(group, :faces => faces, :id => "zon_#{letter * 12}", :name => name,
                              :building_segment => segment, :level => "L1")
    group
  end

  def box_faces(base, letter, (x0, x1, y0, y1), ground)
    loops = [["Floor", [0, 0, -1], [[x0, y0, 0], [x0, y1, 0], [x1, y1, 0], [x1, y0, 0]]],
             ["RoofCeiling", [0, 0, 1], [[x0, y0, 3], [x1, y0, 3], [x1, y1, 3], [x0, y1, 3]]],
             ["Wall", [-1, 0, 0], [[x0, y0, 0], [x0, y0, 3], [x0, y1, 3], [x0, y1, 0]]],
             ["Wall", [1, 0, 0], [[x1, y0, 0], [x1, y1, 0], [x1, y1, 3], [x1, y0, 3]]],
             ["Wall", [0, -1, 0], [[x0, y0, 0], [x1, y0, 0], [x1, y0, 3], [x0, y0, 3]]],
             ["Wall", [0, 1, 0], [[x0, y1, 0], [x0, y1, 3], [x1, y1, 3], [x1, y1, 0]]]]
    loops.each_with_index.map do |(type, normal, loop), index|
      face = Sketchup::Face.new(base + index + 1, {}, :points => loop.map { |xyz| metres(xyz) },
                                                      :normal => Geom::Vector3d.new(*normal))
      boundary = type == "Floor" && ground ? "Ground" : "Outdoors"
      Z::Faces::FACE_STORE.write(face, "id" => format("fac_%<letter>s%<number>011d", :letter => letter,
                                                                                     :number => index + 1),
                                       "schema_version" => 1, "face_type" => type, "boundary_condition" => boundary,
                                       "assembly_id" => @assembly_id, "user_data" => {}, "extension_data" => {})
      face
    end
  end

  def metres(xyz)
    Geom::Point3d.new(*xyz.map { |value| value / 0.0254 })
  end

  # A Group holding one Edge under a singular transform, which the export refuses to read.
  def singular_group
    edge = Sketchup::Edge.new(90, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    Sketchup::Group.new(91, Sketchup::Entities.new([edge]), :transformation => Geom::Transformation.scaling(0, 1, 1))
  end

  def box_group(name)
    @model.entities.to_a.find { |entity| entity.is_a?(Sketchup::Group) && entity.name == name }
  end

  # The document with the Building Segment ids adoption and create mint, which differ each run, renumbered by
  # Segment name, so the golden compares.
  def stable(document)
    names = query("#{O::PREFIX}.all").fetch("building_segments").map do |row|
      [row.dig("values", "name"), row.fetch("id")]
    end
    fixed = names.sort.each_with_index.to_h do |(_name, id), index|
      [id, format("bsg_FIXED%<number>07d", :number => index + 1)]
    end
    JSON.parse(JSON.generate(document).gsub(/\bbsg_[A-Za-z0-9]{12}\b/) { |id| fixed.fetch(id) })
  end

  def save(id, payload)
    all = query("#{O::PREFIX}.all")
    row = all.fetch("building_segments").find { |candidate| candidate.fetch("id") == id }
    default_id = all.fetch("default_segment_id")
    values = row.fetch("values").slice("name", "colour")
    invoke(O::SegmentSettings::SAVE, "id" => id, "values" => values, "expected_values" => values,
                                     "default" => default_id == id, "expected_default_segment_id" => default_id,
                                     "extension_payloads" => { NAMESPACE => payload },
                                     "expected_extension_data" => row.fetch("extension_data", {}))
  end

  def move(names, segment)
    zones = query("ph_composer.zones.all").fetch("zones")
    targets = zones.select { |row| names.include?(row.dig("values", "name")) }.map do |row|
      { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
    end
    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => segment,
                                                       "targets" => targets))
  end

  def segment_id(name)
    query("#{O::PREFIX}.all").fetch("building_segments").find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  def preflight
    completed(API.export_preflight(:context => @context)).fetch("findings")
  end

  def rows
    preflight.select { |row| row.fetch("code").start_with?("foundation_interface.") }
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "segment-foundation-interface")
  end

  def query(name, params = {})
    completed(API.query(:context => @context, :name => name, :params => params))
  end

  def completed(outcome)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def invoke(name, params)
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
