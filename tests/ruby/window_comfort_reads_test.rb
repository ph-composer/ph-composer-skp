# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/assembly_assignment_fixtures"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# The window comfort check over a Model: a 10 m by 8 m by 3 m Zone with its floor at 0 and a Space whose floor is 0.2 m
# above it, and in its south wall a Window 1 m wide whose Type stacks two lites, each 1 m high, sill at 0.6 m.
class WindowComfortReadsTest < PhComposerTestCase
  include AssemblyAssignmentFixtures
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  WC = PhComposer::WindowComfort
  U = PhComposer::Windows::Units
  LITES = "#{WC::FEATURE_ID}.lites".freeze
  SETTINGS = "#{WC::FEATURE_ID}.settings".freeze
  DESIGN = "ph_composer.climate.design_temperatures".freeze
  NAMESPACE = WC::UnitValues::NAMESPACE
  SIDES = W::Types::SIDES
  SOUTH = 4

  def setup
    super
    PhComposer.compose unless PhComposer::Registry.installed?(WC::FEATURE_ID)
    assignment_setup
    @assembly_id = seed_export_construction
    @house = add_zone(1000, "H", "House")
    @frame = create("frames", "name" => "Frame", "width_m" => 0.1, "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.0)
    @glazing = create("glazings", "name" => "Glazing", "ug_w_m2k" => 0.5, "g_value" => 0.5)
    cells = [0, 1].map do |row|
      W::Types.blank(row, 0, :identity => window_allocator)
              .merge("glazing_id" => @glazing, "frames" => SIDES.to_h { |side| [side, @frame] },
                     "operation" => { "type" => "fixed", "directions" => [] })
    end
    @type_id = create("types", "name" => "Stack", "rows_m" => [1.0, 1.0], "columns_m" => [1.0], "elements" => cells)
    @room = add_space
    @top, @bottom = type_values.fetch("elements").map { |cell| cell.fetch("id") }
  end

  def add_zone(base, letter, name, x_min: 0)
    group = box(base, letter, name, "Main", [x_min, x_min + 10, 0, 8], :space => false)
    @model.entities << group
    group
  end

  # A Space 0.2 m above the Zone's floor. Create Space leaves it beside the Zone's Group, naming the Zone by id.
  def add_space
    record = space_record("H", :number => "1", :name => "House room").merge("zone_id" => "zon_HHHHHHHHHHHH")
    floor = floor_face(1061, rectangle(0.3, 0.3, 9.4, 7.4, 0.2), segment_record("H"))
    group = space_group(1050, record, [volume_group(1060, volume_record("H"), [floor])])
    @model.entities << group
    group
  end

  def done(name, params)
    result = assignment_invoke(name, params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def create(collection, values)
    done("ph_composer.windows.#{collection}.create", "values" => values).fetch("id")
  end

  def type_values
    assignment_query("ph_composer.windows.types.list", "ids" => [@type_id]).fetch("records").first.fetch("values")
  end

  # Places Windows in the south wall of `group`, whose own path is under `within`.
  def place(*positions, group: @house, within: [])
    zone = PhComposer::Zones::ZONE_STORE.read(group)
    face = group.entities.grep(Sketchup::Face).fetch(SOUTH)
    record = PhComposer::Zones::Faces::FACE_STORE.read(face)
    host = { "zone_id" => zone.fetch("id"), "zone_path" => within + [group.persistent_id],
             "entity_path" => [face.persistent_id], "entity_id" => record.fetch("id") }
    done("ph_composer.windows.units.place", "placements" => positions.map do |x|
      { "host" => host, "type_id" => @type_id, "anchor" => "sill_left", "offsets" => { "x_m" => x, "y_m" => 0.6 } }
    end)
  end

  def units
    assignment_query("ph_composer.windows.units.all").fetch("units")
  end

  # Writes the first Window's values, by element id.
  def enter(lites)
    unit = units.first
    done("ph_composer.windows.units.update_metadata",
         "updates" => [{ "reference" => unit.fetch("reference"),
                         "extension_payloads" => { NAMESPACE => { "window_type_id" => @type_id, "lites" => lites } },
                         "expected_metadata" => unit.slice("user_data", "extension_data") }])
  end

  def inputs(heating_99_c: -12.0, required_frsi: 0.7)
    done("#{DESIGN}.update", "values" => { "heating_99_c" => heating_99_c },
                             "expected_values" => assignment_query("#{DESIGN}.get").slice("heating_99_c"))
    done("#{SETTINGS}.update", "values" => { "required_frsi" => required_frsi, "required_frsi_note" => "Looked up" },
                               "expected_values" => assignment_query("#{SETTINGS}.get"))
  end

  def check
    assignment_query("#{LITES}.all")
  end

  def rows(*fields)
    check.fetch("lites").map { |row| fields.empty? ? row : row.values_at(*fields) }
  end

  def results
    rows("comfort", "condensation")
  end

  def code(row, criterion)
    row.fetch("#{criterion}_reason")&.fetch("code")&.delete_prefix("window_comfort.")
  end

  def test_each_lite_of_a_stack_has_its_own_height_limit_and_result
    inputs
    place(2.0)
    top, bottom = rows
    assert_equal [@top, @bottom], [top, bottom].map { |row| row.fetch("element_id") }
    assert_equal [[2.4, "space_floor"], [1.4, "space_floor"]],
                 [top, bottom].map { |row| row.values_at("head_height_m", "head_source") }
    assert_equal ["Stack", "House", "House room", false],
                 top.values_at("type_name", "zone_name", "space_name", "crosses_floor")
    # 0.64 m2 of glass at 0.5 in 1 m2 whose Frames are at 1.0.
    assert_in_delta 0.68, top.fetch("u_w_m2k"), 1e-9
    assert_equal WC::Criteria.comfort_limits(2.4, -12.0).pass_w_m2k, top.fetch("u_allowed_w_m2k")
    assert_operator top.fetch("u_allowed_w_m2k"), :<, bottom.fetch("u_allowed_w_m2k")
    assert_equal ["calculated", "estimated", 0.8697, 0.9348],
                 top.values_at("u_source", "frame_source") + top.values_at("frame_frsi", "glass_frsi")
                                                                .map { |value| value.round(4) }
    assert_equal [%w[pass pass]] * 2, results
    assert_equal [nil, nil], top.values_at("comfort_reason", "condensation_reason")
  end

  def test_no_inputs_leave_both_results_open_and_still_show_what_is_calculated
    place(2.0)
    row = rows.first
    assert_equal %w[heating_temperature_missing required_frsi_missing],
                 %w[comfort condensation].map { |criterion| code(row, criterion) }
    assert_equal [2.4, nil], row.values_at("head_height_m", "u_allowed_w_m2k")
    assert_in_delta 0.8697, row.fetch("frame_frsi"), 1e-4
    assert_equal({ "heating_99_c" => nil, "required_frsi" => nil }, check.fetch("inputs"))
  end

  def test_what_is_entered_for_one_lite_changes_that_lite_alone_and_undoes_in_one_step
    inputs
    place(2.0)
    before = rows
    steps = @model.operations.length
    enter(@top => { "comfort_exemption" => "ada_door", "condensation_by" => "test", "head_height_m" => 5.0,
                    "rated_u_w_m2k" => 4.0 })
    assert_equal 1, @model.operations.length - steps
    top, bottom = rows
    assert_equal [5.0, "typed", 4.0, "rated", "exempt", "shown_by_test", "House room"],
                 top.values_at("head_height_m", "head_source", "u_w_m2k", "u_source", "comfort", "condensation",
                               "space_name")
    assert_equal before.last, bottom
    enter(@top => { "head_height_m" => 5.0, "rated_u_w_m2k" => 4.0 })
    assert_equal %w[fail pass], results.first
  end

  def test_an_element_the_type_no_longer_has_is_ignored
    inputs
    place(2.0)
    before = check
    enter("wel_Gone00000001" => { "comfort_exemption" => "ada_door" })
    assert_equal before, check
  end

  # Two Types may use one element id for different lites, as one written from the other's elements does.
  def test_what_was_entered_does_not_follow_the_window_to_another_type_with_the_same_element_ids
    inputs
    place(2.0)
    enter(@bottom => { "comfort_exemption" => "ada_door", "condensation_by" => "test", "rated_u_w_m2k" => 0.1 })
    swapped = type_values.fetch("elements").reverse.each_with_index.map do |cell, row|
      cell.merge("row_span" => [row, row])
    end
    other = create("types", "name" => "Reversed", "rows_m" => [1.0, 1.0], "columns_m" => [1.0], "elements" => swapped)
    done("ph_composer.windows.units.swap_type", "units" => [units.first.fetch("reference")], "type_id" => other)
    assert_equal [[@bottom, 2.4, "calculated", "pass", "pass"], [@top, 1.4, "calculated", "pass", "pass"]],
                 rows("element_id", "head_height_m", "u_source", "comfort", "condensation")
  end

  def test_a_type_with_a_blank_dimension_leaves_its_own_lites_open_and_no_others
    inputs
    place(2.0)
    whole = rows
    other = create("types", "name" => "Blank", "rows_m" => [1.0], "columns_m" => [1.0],
                            "elements" => [type_values.fetch("elements").first])
    first_type, @type_id = [@type_id, other]
    place(5.0)
    kind = W::Types::KIND
    kind.store.write(@model, kind.store.read(@model, other).merge("rows_m" => [nil]))
    @type_id = first_type
    blank, others = rows.partition { |row| row.fetch("type_name") == "Blank" }
    assert_equal whole, others
    assert_equal [%w[not_checked geometry_unknown pass]],
                 blank.map { |row| [row.fetch("comfort"), code(row, "comfort"), row.fetch("condensation")] }
  end

  def test_values_stored_by_another_version_are_not_judged_as_if_there_were_none
    inputs
    place(2.0)
    entity = U::Occurrences.all(PhComposer::Scope.active(@model)).first.entity
    envelope = WC::UnitValues::EXTENSION.envelope("window_type_id" => @type_id, "lites" => {})
                                        .merge("schema_version" => 2)
    U::STORE.write(entity, U::STORE.read(entity).merge("extension_data" => { NAMESPACE => envelope }))
    assert_equal [%w[not_checked not_checked]] * 2, results
    assert_equal "values_unreadable", code(rows.first, "comfort")
  end

  def test_a_stretched_window_needs_a_rated_u_value
    inputs
    place(2.0)
    entity = U::Occurrences.all(PhComposer::Scope.active(@model)).first.entity
    entity.transformation = entity.transformation * Geom::Transformation.scaling(1.5, 1, 1)
    assert_equal [%w[not_checked u_value_other_size]] * 2,
                 rows.map { |row| [row.fetch("comfort"), code(row, "comfort")] }
    enter(@top => { "rated_u_w_m2k" => 0.7 })
    assert_equal %w[pass not_checked], rows("comfort").flatten
  end

  def test_a_negative_calculated_u_value_is_never_a_pass
    inputs(:heating_99_c => 25.0)
    place(2.0)
    done("ph_composer.windows.frames.update", "id" => @frame, "values" => { "psi_g_w_mk" => -0.5 },
                                              "expected_values" => {})
    assert_operator rows.first.fetch("u_w_m2k"), :<, 0
    assert_equal ["check"], rows("comfort").flatten.uniq
  end

  # A copy of `group` one storey up, holding the same Zone id, as a copy already in the Model does until it is made
  # independent. Its lites are over the first one's Space floor as well as their own.
  def copy_up(group)
    copy = Sketchup::Group.new(5000, group.entities,
                               :transformation => Geom::Transformation.translation([0, 0, 3 * INCHES]))
    record = PhComposer::Zones::ZONE_STORE.read(group)
    PhComposer::Zones::ZONE_STORE.write(copy, record) if record
    @model.entities << copy
    treat_duplicates_as_existing
  end

  # Each lite's height and where it comes from, by the outermost Group its Window is in.
  def heights
    check.fetch("lites").group_by { |row| row.dig("unit", "entity_path", 0) }.transform_values do |rows|
      rows.map { |row| row.values_at("head_height_m", "head_source") }
    end
  end

  FROM_SPACE = [[2.4, "space_floor"], [1.4, "space_floor"]].freeze

  def test_a_lite_in_a_zone_copied_with_its_space_is_measured_from_the_copied_space
    @model.entities.erase_entities([@house, @room])
    @model.entities << Sketchup::Group.new(900, Sketchup::Entities.new([@house, @room]))
    place(2.0, :within => [900])
    copy_up(@model.entities.to_a.find { |entity| entity.persistent_id == 900 })
    assert_equal({ 900 => FROM_SPACE, 5000 => FROM_SPACE }, heights)
  end

  def test_a_lite_in_a_zone_copied_without_its_space_is_measured_from_the_copys_own_floor
    place(2.0)
    copy_up(@house)
    assert_equal({ 1000 => FROM_SPACE, 5000 => [[2.6, "zone_floor"], [1.6, "zone_floor"]] }, heights)
  end

  def test_a_zone_without_a_space_is_measured_from_its_floor_and_a_fail_asks_for_a_height
    inputs
    @model.entities.erase_entities([@room])
    place(2.0)
    enter(@top => { "rated_u_w_m2k" => 3.0 })
    top, bottom = rows
    assert_equal [2.6, "zone_floor", "check", nil],
                 top.values_at("head_height_m", "head_source", "comfort", "space_name")
    assert_equal "zone_floor", code(top, "comfort")
    assert_equal "pass", bottom.fetch("comfort")
  end

  def test_a_window_on_no_face_has_no_floor_and_keeps_its_condensation_result
    inputs
    place(2.0)
    U::Occurrences.all(PhComposer::Scope.active(@model)).first.entity.glued_to = nil
    row = rows.first
    assert_equal [nil, nil, "not_checked", "pass"],
                 row.values_at("zone_name", "head_height_m", "comfort", "condensation")
    assert_equal "no_floor", code(row, "comfort")
  end

  def test_windows_with_no_type_or_in_a_zone_export_leaves_out_are_counted_and_not_listed
    inputs
    barn = add_zone(3000, "B", "Barn", :x_min => 50)
    place(2.0, 5.0)
    place(2.0, :group => barn)
    row = assignment_query("ph_composer.zones.occurrences").fetch("zones").find { |zone| zone["id"].end_with?("BBB") }
    values = row.fetch("values")
    done("ph_composer.zones.update", "reference" => row.fetch("reference"), "expected_values" => values,
                                     "values" => values.merge("building_segment_id" => nil))
    lost = U::Occurrences.all(PhComposer::Scope.active(@model)).first
    U::STORE.write(lost.entity, lost.record.merge("window_type_id" => "wnt_Unknown00000"))
    counts = check.fetch("counts")
    assert_equal [2, 1, 1], counts.values_at("lites", "windows_without_type", "windows_left_out")
    assert_equal ["House"], rows("zone_name").flatten.uniq
    assert_equal({ "pass" => 2, "fail" => 0, "check" => 0, "not_checked" => 0, "exempt" => 0 },
                 counts.fetch("comfort"))
    assert_equal({ "pass" => 2, "fail" => 0, "check" => 0, "not_checked" => 0, "shown_by_test" => 0 },
                 counts.fetch("condensation"))
  end

  def test_the_pages_joined_are_the_whole_read_and_each_carries_the_counts
    inputs
    place(2.0, 5.0)
    whole = check
    found = []
    cursor = nil
    loop do
      page = assignment_query("#{LITES}.list", { "limit" => 3, "cursor" => cursor }.compact)
      assert_equal [4, whole.fetch("counts"), whole.fetch("inputs")], page.values_at("total", "counts", "inputs")
      found.concat(page.fetch("lites"))
      break unless (cursor = page.fetch("next_cursor"))
    end
    assert_equal whole.fetch("lites"), found
  end

  def test_a_page_refuses_a_bad_limit_or_cursor_before_the_walk_and_cuts_a_long_name
    place(2.0)
    entity = U::Occurrences.all(PhComposer::Scope.active(@model)).first.entity
    entity.name = "W" * 9000
    page = assignment_query("#{LITES}.list", "limit" => 1)
    assert_equal ["W" * 256, ["name"]], page.fetch("lites").first.values_at("name", "truncated")
    entity.set_attribute(U::STORE.dictionary, U::STORE.key, "{")
    codes = [{ "limit" => 0 }, { "cursor" => "x" }, {}].map do |params|
      API.query(:context => @context, :name => "#{LITES}.list", :params => params).fetch("code")
    end
    assert_equal %w[query.limit_invalid params.invalid record.unreadable], codes
  end

  def test_the_required_factor_is_above_0_and_below_1_and_guards_what_was_read
    unset = assignment_query("#{SETTINGS}.get")
    assert_equal({ "required_frsi" => nil, "required_frsi_note" => "" }, unset)
    set = ->(value, expected) do
      assignment_invoke("#{SETTINGS}.update", "values" => unset.merge("required_frsi" => value),
                                              "expected_values" => expected)
    end
    [0, 1, 1.2].each { |value| assert_equal "params.invalid", set.call(value, unset).fetch("code") }
    assert_equal "completed", set.call(0.7, unset).fetch("status")
    assert_equal "target.changed", set.call(0.8, unset).fetch("code")
    assert_equal 0.7, assignment_query("#{SETTINGS}.get").fetch("required_frsi")
  end

  # The longest note, each character escaped to its longest, still reads back over an agent connection.
  def test_the_longest_note_fits_an_agents_reply_and_a_longer_one_refuses
    unset = assignment_query("#{SETTINGS}.get")
    update = lambda do |length|
      assignment_invoke("#{SETTINGS}.update", "values" => unset.merge("required_frsi_note" => "\u0001" * length),
                                              "expected_values" => assignment_query("#{SETTINGS}.get"))
    end
    longest = WC::Settings::NOTE_LENGTH
    assert_equal "params.invalid", update.call(longest + 1).fetch("code")
    changed = update.call(longest)
    assert_equal "completed", changed.fetch("status")
    read = API.query(:context => @context, :name => "#{SETTINGS}.get")
    [changed, read].each { |reply| assert_operator JSON.generate(reply).bytesize, :<, PhComposer::Pages.reply_bytes }
    assert_equal "completed", update.call(0).fetch("status")
  end

  def test_the_check_reads_without_writing_and_is_in_no_panel_section
    inputs
    place(2.0)
    steps = @model.operations.length
    check
    assert_equal steps, @model.operations.length
    sections = PhComposer::Registry.current.snapshot_sections.values
    assert_empty(sections.select { |section| section.owner == WC::FEATURE_ID })
  end

  # What export hands to the translation, and the findings about it.
  def extract
    built = PhComposer::Export::Collection.build(@model, :run_id => "comfort")
    [JSON.generate(built.document.reject { |key, _| key == "findings" }), built.findings]
  end

  def test_a_model_with_these_values_exports_the_same_file_and_one_more_note
    place(2.0)
    file, findings = extract
    inputs
    done("#{DESIGN}.update", "values" => { "heating_99_c" => nil }, "expected_values" => { "heating_99_c" => -12.0 })
    enter(@top => { "comfort_exemption" => "ada_door", "rated_u_w_m2k" => 1.2 })
    noted_file, noted = extract
    assert_equal file, noted_file
    added = noted - findings
    assert_equal [["export.metadata_omitted", units.first.fetch("id")]],
                 added.map { |row| row.values_at("code", "object_id") }
    assert_empty findings - noted
    preflight = API.export_preflight(:context => @context)
    refute preflight.dig("value", "findings").any? { |row| row["code"].start_with?("extension.") }, preflight.inspect
  end
end
