# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/space_fixtures"
require_relative "support/zone_options"

# Multifamily lighting and plug loads over a synthetic apartment block: Apartments holds Apt 1 (5 × 8 m, one bedroom),
# Apt 2 (6 × 8 m, two bedrooms), each its own Dwelling of one unit, a Corridor (2 × 20 m) and a Laundry (3 × 4 m) in
# no Dwelling. Every Zone has one Space on its floor. The Segment's settings and each Space's common-area type are
# the programs feature's extensions; Zones' Save and Spaces' participant stage them.
class MultifamilyRecordsTest < PhComposerTestCase
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  P = PhComposer::Programs
  M = P::Multifamily
  O = PhComposer::Zones::Options
  SEGMENT_NAMESPACE = P::Occupancy::SEGMENT_NAMESPACE
  LOADS = M::Settings::NAMESPACE
  COMMON = M::CommonAreas::NAMESPACE
  CERTIFICATION = PhComposer::Certification::Segment::NAMESPACE
  FT2 = 1 / (0.3048**2)
  # Worked by hand from N-7 with the residential default's interior share of 1.0 and every exterior fixture
  # high-efficacy: the two Dwellings' 88 m² (947.224 ft²), 2 units, 3 bedrooms; the Corridor's 40 m² with a sensor
  # and the Laundry's 12 m².
  DWELLING_INTERIOR = 555.3254295649733
  DWELLING_EXTERIOR = 49.472241166704556
  DWELLING_PLUG_LOADS = 1515.9791569360918
  CORRIDOR = 1697.253394506789
  LAUNDRY = 792.0515841031682

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @model.entities << zone(1000, "A", "Apt 1", [0, 0, 5, 8]) << zone(2000, "B", "Apt 2", [5, 0, 6, 8]) <<
      zone(3000, "C", "Corridor", [0, 8, 2, 20]) << zone(4000, "L", "Laundry", [2, 8, 3, 4])
    adopt_zone_options
    completed(save(SEGMENT_NAMESPACE => P::Occupancy::SEGMENT_DEFAULTS.merge("single_dwelling" => false)))
    completed(invoke("#{P::FEATURE_ID}.assign_dwelling", "zones" => [reference("Corridor"), reference("Laundry")],
                                                         "choice" => "none"))
    completed(invoke("#{P::FEATURE_ID}.assign_dwelling", "zones" => [reference("Apt 1"), reference("Apt 2")],
                                                         "choice" => "each"))
    { "Apt 1" => 1, "Apt 2" => 2 }.each do |name, bedrooms|
      completed(invoke("#{P::FEATURE_ID}.set_counts", "zone" => reference(name), "bedrooms" => bedrooms,
                                                      "occupants" => nil))
    end
  end

  # ---------------------------------------------------------------- the read

  def test_two_dwellings_a_corridor_and_a_laundry_match_the_hand_calculation
    assign(%w[Corridor], "type" => "indoor_corridor", "occupancy_sensor" => true)
    assign(%w[Laundry], "type" => "common_laundry")
    loads = get
    assert loads.fetch("applies")
    assert_equal "multifamily", loads.fetch("method")
    assert_match(/2 units/, loads.fetch("method_reason"))
    results = loads.fetch("results")
    assert_in_delta DWELLING_INTERIOR + CORRIDOR + LAUNDRY, results.dig("interior_lighting", "calculated_kwh"), 1e-6
    assert_equal (DWELLING_INTERIOR + CORRIDOR + LAUNDRY).round, results.dig("interior_lighting", "kwh")
    assert_in_delta DWELLING_EXTERIOR, results.dig("exterior_lighting", "calculated_kwh"), 1e-6
    assert_in_delta DWELLING_PLUG_LOADS, results.dig("plug_loads", "calculated_kwh"), 1e-6
    assert_equal 0, results.dig("garage_lighting", "kwh")
    assert_equal 0, results.dig("plug_loads_outside", "kwh")
    parts = results.dig("interior_lighting", "parts").to_h { |row| [row.fetch("part"), row.fetch("kwh")] }
    assert_in_delta CORRIDOR + LAUNDRY, parts.fetch("common_areas"), 1e-6
    assert_equal 1.0, loads.fetch("interior_high_efficacy")
    assert_equal "Dwelling Units", loads.dig("workbook", "tabs", 0, "tab")
  end

  def test_settings_save_elevators_and_typed_results_and_refuse_a_bad_payload
    completed(save(LOADS => settings("elevators" => { "stories_served" => 3, "annual_kwh" => nil },
                                     "typed_kwh" => typed("exterior_lighting" => 120),
                                     "typed_source" => "Workbook v24.0.2")))
    loads = get
    assert loads.fetch("stored")
    assert_equal 1910.0, loads.fetch("elevator_kwh")
    assert_in_delta DWELLING_PLUG_LOADS + 1910.0, loads.dig("results", "plug_loads", "calculated_kwh"), 1e-6
    assert_equal 120, loads.dig("results", "exterior_lighting", "kwh")
    assert_equal "typed", loads.dig("results", "exterior_lighting", "source")

    refused(save(LOADS => settings("exterior_high_efficacy" => 1.5)), "validation.failed")
    refused(save(LOADS => settings.except("workbook_version")), "validation.failed")
    assert_equal 120, get.dig("results", "exterior_lighting", "kwh"), "a refused save writes nothing"
  end

  def test_a_single_family_choice_or_a_non_residential_segment_reports_no_results
    completed(save(LOADS => settings("method" => "single_family")))
    loads = get
    assert_equal "single_family", loads.fetch("method")
    assert_nil loads.fetch("results")
    certification = PhComposer::Certification::Segment::DEFAULTS.merge("category" => "non_residential")
    completed(save(CERTIFICATION => certification))
    loads = get
    refute loads.fetch("applies")
    assert_nil loads.fetch("method")
    refused(API.query(:context => @context, :name => "#{P::FEATURE_ID}.multifamily_loads.get",
                      :params => { "id" => "bsg_Ab12Cd34Ef56" }), "target.not_found")
  end

  # ---------------------------------------------------------------- common areas

  def test_assign_sets_many_spaces_in_one_undo_step_and_a_null_type_clears_them
    operations = @model.operations.length
    result = assign(%w[Corridor Laundry], "type" => "indoor_corridor", "occupancy_sensor" => true)
    assert_equal operations + 1, @model.operations.length
    assert_equal 2, result.fetch("changed_space_ids").length
    rows = spaces
    assert_equal %w[indoor_corridor indoor_corridor], %w[Corridor Laundry].map { |name|
      rows.fetch(name).dig("values", "type")
    }
    assert rows.fetch("Corridor").fetch("counted")
    refute rows.fetch("Apt 1").fetch("counted")
    assert rows.fetch("Apt 1").fetch("in_dwelling")

    assign(%w[Corridor], "hours_per_day" => 12)
    assert_equal 12, spaces.fetch("Corridor").dig("values", "hours_per_day")
    assert spaces.fetch("Corridor").dig("values", "occupancy_sensor"), "a partial write keeps the rest"

    assign(%w[Corridor], "type" => nil, "hours_per_day" => 8)
    assert_equal M::CommonAreas::DEFAULTS, spaces.fetch("Corridor").fetch("values")

    @model.undo
    @model.undo
    @model.undo
    assert_nil spaces.fetch("Corridor").dig("values", "type")
    assert_equal false, spaces.fetch("Corridor").fetch("stored")
  end

  def test_other_needs_its_hours_and_lighting_power
    assign(%w[Laundry], "type" => "other")
    loads = get.dig("results", "interior_lighting")
    assert_nil loads.fetch("kwh")
    assert_equal ["Space 1 Laundry is Other and has no hours a day.",
                  "Space 1 Laundry is Other and has no lighting power."], loads.fetch("missing")
    assign(%w[Laundry], "hours_per_day" => 10, "lighting_w_m2" => 5.0)
    assert_in_delta DWELLING_INTERIOR + (10 * 365 * 5.0 * 12 / 1000.0),
                    get.dig("results", "interior_lighting", "calculated_kwh"), 1e-6
    assert_equal "Custom Common Areas", get.dig("workbook", "tabs", 1, "tab")
  end

  def test_assign_refuses_a_space_in_a_locked_zone_and_writes_nothing
    zone_group_named("Corridor").locked = true
    revision = @session.revision
    refused(invoke("#{P::FEATURE_ID}.common_areas.assign",
                   "spaces" => [space_reference("Laundry"), space_reference("Corridor")],
                   "values" => { "type" => "indoor_corridor" }), "target.locked")
    assert_equal revision, @session.revision
    assert_nil spaces.fetch("Laundry").dig("values", "type")
    refused(invoke("#{P::FEATURE_ID}.common_areas.assign", "spaces" => [space_reference("Laundry")],
                                                           "values" => { "type" => "kitchen" }), "params.invalid")
  end

  def test_a_copied_zone_keeps_its_spaces_type
    assign(%w[Corridor], "type" => "indoor_corridor")
    original = zone_group_named("Corridor")
    copy = Sketchup::Group.new(9000, original.entities, :name => "Corridor")
    copy_attributes(original, copy)
    @model.entities << copy
    treat_duplicates_as_existing(@model)
    completed(invoke("ph_composer.zones.make_independent", "zone_path" => [9000]))
    rows = query("#{P::FEATURE_ID}.common_areas.list").fetch("spaces").select { |row| row.fetch("name") == "Corridor" }
    assert_equal 2, rows.map { |row| row.fetch("space_id") }.uniq.length
    assert_equal %w[indoor_corridor indoor_corridor], rows.map { |row| row.dig("values", "type") }
  end

  def test_a_copied_space_keeps_its_type
    assign(%w[Corridor], "type" => "indoor_corridor", "occupancy_sensor" => true)
    zone = zone_group_named("Corridor")
    space = zone.entities.to_a.find { |entity| entity.is_a?(Sketchup::Group) }
    copy = Sketchup::Group.new(3500, space.entities, {}, :transformation => space.transformation,
                                                         :locked => space.locked?, :name => "")
    copy_attributes(space, copy)
    zone.entities << copy
    treat_duplicates_as_existing(@model)
    shared = query("#{P::FEATURE_ID}.common_areas.list").fetch("spaces").select do |row|
      row.fetch("zone_name") == "Corridor"
    end
    assert_equal [true, true], shared.map { |row| row.fetch("counted") }, "each occurrence reads its own loads"
    completed(invoke("ph_composer.spaces.make_independent",
                     "reference" => { "space_id" => "spc_CCCCCCCCCCCC", "entity_path" => [3000, 3500] }))
    rows = query("#{P::FEATURE_ID}.common_areas.list").fetch("spaces").select { |row|
      row.fetch("zone_name") == "Corridor"
    }
    assert_equal 2, rows.length
    assert_equal [%w[indoor_corridor true]] * 2,
                 rows.map { |row| [row.dig("values", "type"), row.dig("values", "occupancy_sensor").to_s] }
  end

  def test_stored_settings_and_types_do_not_block_export
    assign(%w[Corridor], "type" => "indoor_corridor")
    completed(save(LOADS => settings("garage_lighting" => true)))
    codes = completed(API.export_preflight(:context => @context)).fetch("findings").map { |row| row["code"] }
    refute(codes.any? { |code| code.start_with?("extension.") || code == "export.blocked" }, codes.inspect)
  end

  # ---------------------------------------------------------------- fixture and helpers

  def zone(base, letter, name, (x0, y0, width, depth))
    space = space_group(base + 10, space_record(letter, :number => "1", :name => name),
                        [volume_group(base + 20, volume_record(letter),
                                      [floor_face(base + 30, rectangle(x0, y0, width, depth),
                                                  segment_record(letter))])])
    faces = zone_box_faces(base + 40, letter, [x0, y0, width, depth])
    group = Sketchup::Group.new(base, Sketchup::Entities.new([space, *faces]), :name => name)
    write_managed_zone(group, :faces => faces, :id => "zon_#{letter * 12}", :name => name,
                              :building_segment => "Apartments", :level => "L1")
    host_children([space], "zon_#{letter * 12}")
    group
  end

  def copy_attributes(from, to)
    Array(from.attribute_dictionaries).each do |dictionary|
      dictionary.each { |key, value| to.set_attribute(dictionary.name, key, value) }
    end
  end

  def zone_group_named(name)
    @model.entities.to_a.find { |entity| entity.is_a?(Sketchup::Group) && entity.name == name }
  end

  def settings(values = {})
    PhComposer::DeepCopy.call(M::Settings::DEFAULTS).merge(values)
  end

  def typed(values)
    M::Settings::RESULTS.to_h { |key| [key, nil] }.merge(values)
  end

  def assign(names, values)
    completed(invoke("#{P::FEATURE_ID}.common_areas.assign",
                     "spaces" => names.map { |name| space_reference(name) }, "values" => values))
  end

  def save(payloads)
    all = query("#{O::PREFIX}.all")
    row = all.fetch("building_segments").find { |candidate| candidate.dig("values", "name") == "Apartments" }
    default_id = all.fetch("default_segment_id")
    values = row.fetch("values").slice("name", "colour")
    invoke(O::SegmentSettings::SAVE, "id" => row.fetch("id"), "values" => values, "expected_values" => values,
                                     "default" => default_id == row.fetch("id"),
                                     "expected_default_segment_id" => default_id, "extension_payloads" => payloads,
                                     "expected_extension_data" => row.fetch("extension_data", {}))
  end

  def get
    id = query("#{P::FEATURE_ID}.zones").fetch("building_segments").first.fetch("id")
    query("#{P::FEATURE_ID}.multifamily_loads.get", "id" => id)
  end

  def spaces
    query("#{P::FEATURE_ID}.common_areas.list").fetch("spaces").to_h { |row| [row.fetch("name"), row] }
  end

  def space_reference(name)
    spaces.fetch(name).fetch("reference")
  end

  def reference(name)
    query("#{P::FEATURE_ID}.zones").fetch("zones").find { |row| row.fetch("name") == name }.fetch("reference")
  end

  def query(name, params = {})
    completed(API.query(:context => @context, :name => name, :params => params))
  end

  def completed(outcome)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def refused(outcome, code)
    refute_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal code, outcome.dig("error", "code") || outcome["code"], outcome.inspect
  end

  def invoke(name, params)
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
