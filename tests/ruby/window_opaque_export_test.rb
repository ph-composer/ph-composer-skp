# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# The Door and installation rows of the Window Type elements that export as opaque, from a native Model: two 10 m by
# 8 m by 3 m Zones, House with an opaque door beside its sidelight on the floor line and again above it, 60 equal
# sleeves in its north wall and a panel in its roof, and Annex with one sleeve. The extraction golden feeds the METr
# and WUFI-Passive round trips (tests/python/test_door_phx_round_trip.py).
class WindowOpaqueExportTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include FixtureFiles
  include SpaceFixtures
  include WindowRecordFixtures

  X = PhComposer::Windows::ExportProjection
  U = PhComposer::Windows::Units
  SIDES = PhComposer::Windows::Types::SIDES
  GOLDEN = File.join(TESTS_ROOT, "fixtures", "windows", "opaque_types_extraction.json")
  SECTIONS = [PhComposer::Assemblies::ExportProjection::SECTION, PhComposer::Zones::ExportProjection::SECTION, X::FACES,
              X::CONSTRUCTIONS, X::APERTURES, X::DOORS, X::OPAQUE_INSTALLS].freeze
  HOUSE = "zon_HHHHHHHHHHHH"
  ANNEX = "zon_NNNNNNNNNNNN"
  ENTRY = "wnt_Entry0000001"
  SLEEVE = "wnt_Sleeve000001"
  PANEL = "wnt_Panel0000001"
  STANDARD = "psi_Standard0001"
  SILL = "psi_Sill00000001"

  def setup
    super
    PhComposer.compose unless PhComposer::Registry.installed?(W::FEATURE_ID)
    @model = Sketchup.active_model
    @assembly_id = seed_export_construction
    @house = box(1000, "H", "House", "Main", [0, 10, 0, 8], :space => false)
    @annex = box(2000, "N", "Annex", "Main", [20, 30, 0, 8], :space => false)
    @model.entities << @house << @annex
    product("frames", "id" => "frm_Door00000001", "name" => "Door frame", "width_m" => 0.1, "uf_w_m2k" => 1.0,
                      "psi_g_w_mk" => 0.03)
    product("glazings", "id" => "glz_Panel0000001", "name" => "Panel", "ug_w_m2k" => 0.6, "g_value" => 0)
    product("glazings", "id" => "glz_Glass0000001", "name" => "Glass", "ug_w_m2k" => 0.6, "g_value" => 0.5)
    product("psi_install_types", "id" => STANDARD, "name" => "Standard", "psi_w_mk" => 0.04)
    product("psi_install_types", "id" => SILL, "name" => "Sill", "psi_w_mk" => 0.0)
    W::Settings::SERVICE.store.write(@model, W::Settings::DEFAULTS.merge("default_psi_install_id" => STANDARD,
                                                                         "default_install_depth_m" => 0.1))
  end

  def product(collection, values)
    kind = W::Products::KINDS.fetch(collection)
    kind.store.write(@model, W::Products.defaults(collection, values).merge("schema_version" => 1,
                                                                            "id" => values.fetch("id")))
  end

  def element(id, column = 0, **values)
    W::Types.blank(0, column).merge("id" => id, "name" => id[/[A-Z][a-z]+/])
            .merge(values.to_h { |key, value| [key.to_s, value] })
  end

  def rated(choice, u_w_m2k)
    { :export_as => choice, :opaque => { "u_source" => "rated", "rated_u_w_m2k" => nil, "equipment_u_w_m2k" => nil }
      .merge(W::ElementExport.rated_field(choice) => u_w_m2k) }
  end

  def made_of(glazing_id)
    { :glazing_id => glazing_id, :frames => SIDES.to_h { |side| [side, "frm_Door00000001"] },
      :operation => { "type" => "fixed", "directions" => [] } }
  end

  # Stored and drawn; `columns` are its elements left to right.
  def write_type(id, name, height, columns)
    record = W::Types.defaults({ "name" => name }).merge("id" => id, "schema_version" => 1, "rows_m" => [height],
                                                         "columns_m" => columns.map(&:first),
                                                         "elements" => columns.map(&:last))
    assert_empty W::Types::KIND.problems(record)
    W::Types::KIND.store.write(@model, record)
    definition = U::DefinitionWriter.create(:model => @model, :type => record,
                                            :plan => U::DefinitionPlan.build(record))
    index = U::DefinitionIndex.read(@model)
    U::DefinitionIndex.write(@model, index.merge(id => definition.persistent_id), :expected => index)
    record
  end

  # A Unit of the Type with its top left corner, seen from outside, at `corner`.
  def place(group, face_index, type_id, unit_id, corner, user_data: {})
    face = group.entities.grep(Sketchup::Face).fetch(face_index)
    plane = W::Placement::Plane.new(PhComposer::FaceCapture.call(face, Geom::Transformation.new))
    axes = [plane.x_axis, plane.y_axis, plane.normal].flat_map { |axis| axis + [0] }
    definition = U::DefinitionIndex.resolve(@model, type_id)
    unit = group.entities.add_instance(definition, Geom::Transformation.new(axes + corner.map { |v| v * INCHES } + [1]))
    unit.glued_to = face
    U.write(unit, "id" => unit_id, "schema_version" => 1, "window_type_id" => type_id, "anchor" => "sill_center",
                  "user_data" => user_data)
    unit
  end

  # box's Faces in order: Floor, RoofCeiling, then the west, east, south and north Walls.
  ROOF, EAST, SOUTH, NORTH = 1, 3, 4, 5

  def reference
    door = element("wel_Door00000001", 0, **rated("opaque_door", 1.2))
    door["installs"]["bottom"] = SILL
    write_type(ENTRY, "Entry", 2.0, [[1.0, door], [0.5, element("wel_Side00000001", 1, **made_of("glz_Glass0000001"))]])
    write_type(SLEEVE, "Sleeve", 0.3,
               [[0.6, element("wel_Sleeve000001", 0, **rated("through_wall_equipment", 2.839))]])
    write_type(PANEL, "Panel", 1.0,
               [[1.0, element("wel_Panel0000001", 0, :export_as => "opaque_panel", **made_of("glz_Panel0000001"))]])
    place(@house, SOUTH, ENTRY, "wun_Entry0000001", [2, 0, 2], :user_data => { "firm" => { "tag" => "north" } })
    place(@house, SOUTH, ENTRY, "wun_Entry0000002", [6, 0, 2.6])
    60.times do |index|
      # The north wall is seen from outside with x running west.
      corner = [9.5 - (index % 12) * 0.75, 8, 0.8 + (index / 12) * 0.45]
      place(@house, NORTH, SLEEVE, format("wun_Sleeve%06d", index + 1), corner)
    end
    place(@house, ROOF, PANEL, "wun_Panel0000001", [4, 5, 3])
    place(@annex, EAST, SLEEVE, "wun_Sleeve000061", [30, 2, 1.5])
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "opaque-types", :contributors => SECTIONS)
  end

  def rows(extraction, section)
    extraction.document.fetch("sections").fetch(section).fetch("records")
  end

  def preflight
    request = PhComposer::HandlerRequest.new(:model => @model, :session => PhComposer::Sessions.for(@model),
                                             :registry => PhComposer::Registry.current,
                                             :engine => PhComposer::Records::Engine.new(
                                               @model, PhComposer::Registry.current.catalog
                                             ))
    X.preflight(request).fetch("findings")
  end

  def test_opaque_elements_leave_as_doors_and_the_sidelight_as_an_aperture
    reference
    assert_empty preflight
    extraction = extract
    doors = rows(extraction, X::DOORS)
    by_type = doors.group_by { |row| row.fetch("type_name") }
    assert_equal({ "Entry" => 2, "Panel" => 1, "Sleeve" => 61 }, by_type.transform_values(&:length))
    door = by_type.fetch("Entry").find { |row| row["unit_id"] == "wun_Entry0000001" }
    assert_equal ["wun_Entry0000001", "wel_Door00000001", "Entry / Door", HOUSE, 1.2, true,
                  { "firm" => { "tag" => "north" } }],
                 door.values_at("unit_id", "element_id", "name", "zone_id", "u_w_m2k", "is_exterior_door", "user_data")
    assert_equal "wdr_#{PhComposer::CanonicalJson.digest(%w[wun_Entry0000001 wel_Door00000001])}", door["id"]
    assert_equal [[2.839, false]], by_type.fetch("Sleeve").map { |row|
      row.values_at("u_w_m2k", "is_exterior_door")
    }.uniq
    # The panel's own Uw: 0.8 m square of 0.6, a 0.1 m frame of 1.0 and 3.2 m of glazing edge at 0.03.
    panel = by_type.fetch("Panel").first
    assert_in_delta 0.64 * 0.6 + 0.36 * 1.0 + 3.2 * 0.03, panel["u_w_m2k"], 1e-9
    assert_equal false, panel["is_exterior_door"]
    assert_equal ["Entry / Side"] * 2, rows(extraction, X::APERTURES).map { |row| row["name"] }
    assert_equal 1, rows(extraction, X::CONSTRUCTIONS).length, "an opaque element has no window construction"
    write_or_compare(GOLDEN, extraction.document)
  end

  # Grouped per Zone, Type, Psi-Install Type and length: 60 sleeves are two rows, not 240. The door's sill has a
  # psi-value of 0 and its right side is the sidelight's, so neither leaves.
  def test_equal_sides_are_one_install_row_with_a_quantity
    reference
    found = rows(extract, X::OPAQUE_INSTALLS)
    assert_equal [
      ["Entry: Standard, 1.000 m", HOUSE, 2, 1.0], ["Entry: Standard, 2.000 m", HOUSE, 2, 2.0],
      ["Panel: Standard, 1.000 m", HOUSE, 4, 1.0],
      ["Sleeve: Standard, 0.300 m", ANNEX, 2, 0.3], ["Sleeve: Standard, 0.300 m", HOUSE, 120, 0.3],
      ["Sleeve: Standard, 0.600 m", ANNEX, 2, 0.6], ["Sleeve: Standard, 0.600 m", HOUSE, 120, 0.6]
    ].sort, found.map { |row|
      first, last = row.fetch("points_m")
      length = Math.sqrt(first.zip(last).sum { |a, b| (a - b)**2 })
      [*row.values_at("display_name", "zone_id", "quantity"), length.round(9)]
    }.sort
    assert_equal found.length, found.map { |row| row["id"] }.uniq.length
    assert_equal [[STANDARD, "Standard", 0.04]],
                 found.map { |row| row.values_at("install_id", "install_name", "psi_w_mk") }.uniq
    top = found.find { |row| row["display_name"] == "Entry: Standard, 1.000 m" }
    assert_equal [[2.0, 2.0], [3.0, 2.0]], top["points_m"].map { |x, _y, z| [x.round(9), z.round(9)] }.sort
  end

  def test_the_rows_do_not_depend_on_the_order_the_units_are_read_in
    reference
    first = extract.document
    entities = @house.entities.to_a
    @model.entities.clear!
    reordered = Sketchup::Group.new(1000, Sketchup::Entities.new(entities.reverse), :name => "House")
    @house.attribute_dictionaries.each { |dictionary|
      dictionary.each { |key, value| reordered.set_attribute(dictionary.name, key, value) }
    }
    @model.entities << @annex << reordered
    second = extract.document
    [X::DOORS, X::OPAQUE_INSTALLS].each do |section|
      assert_equal first.dig("sections", section), second.dig("sections", section), section
    end
  end

  # The copy's Unit has its own id once its Zone does, so its Door does too, and its sides are its own Zone's.
  def test_a_copied_zones_opaque_unit_leaves_as_a_door_of_its_own
    write_type(SLEEVE, "Sleeve", 0.3, [[0.6, element("wel_Sleeve000001", **rated("through_wall_equipment", 2.839))]])
    place(@annex, EAST, SLEEVE, "wun_Sleeve000001", [30, 2, 1.5])
    @model.entities.erase_entities(@house)
    copy = Sketchup::Group.new(3000, @annex.entities, :name => "Annex copy")
    copy.transformation = Geom::Transformation.translation([0, 20 * INCHES, 0])
    copy.set_attribute("ph_composer.zone", "record", @annex.get_attribute("ph_composer.zone", "record"))
    @model.entities << copy
    treat_duplicates_as_existing(@model)
    session = PhComposer::Sessions.for(@model)
    context = PhComposer::API.connect(:session_id => session.id)
    result = PhComposer::API.invoke(:context => context, :name => "ph_composer.zones.make_independent",
                                    :params => { "zone_path" => [copy.persistent_id] },
                                    :request => { "sequence" => 1, "expected_revision" => session.revision })
    assert_equal "completed", result["status"], result.inspect

    extraction = extract
    doors = rows(extraction, X::DOORS)
    %w[id unit_id zone_id host_face_id].each { |key| assert_equal 2, doors.map { |row| row[key] }.uniq.length, key }
    installs = rows(extraction, X::OPAQUE_INSTALLS).group_by { |row| row["zone_id"] }
    assert_equal doors.map { |row| row["zone_id"] }.sort, installs.keys.sort
    installs.each_value { |held| assert_equal [2, 2], held.map { |row| row["quantity"] } }
  end

  def test_the_models_default_value_leaves_under_the_settings_record
    W::Settings::SERVICE.store.write(@model, W::Settings::DEFAULTS.merge("default_install_depth_m" => 0.1))
    write_type(SLEEVE, "Sleeve", 0.3, [[0.6, element("wel_Sleeve000001", **rated("through_wall_equipment", 2.839))]])
    place(@house, SOUTH, SLEEVE, "wun_Sleeve000001", [2, 0, 2])
    assert_equal [[W::Settings::SLOT_ID, W::Settings::DEFAULT_VALUE_NAME, 0.04]],
                 rows(extract, X::OPAQUE_INSTALLS).map { |row|
                   row.values_at("install_id", "install_name", "psi_w_mk")
                 }.uniq
  end

  # One placed element at a time: what the preflight says, and whether the row blocks.
  def findings_of(element)
    write_type(SLEEVE, "Sleeve", 1.0, [[1.0, element]])
    place(@house, SOUTH, SLEEVE, "wun_Sleeve000001", [2, 0, 2])
    preflight.map { |row| row.values_at("code", "blocks_export") }
  end

  def test_a_rated_element_with_no_value_blocks
    assert_equal [["window_type.opaque_u_missing", true]],
                 findings_of(element("wel_Sleeve000001", **rated("opaque_door", nil)))
    refused = assert_raises(PhComposer::Export::Blocked) { extract }
    assert_equal "window_type.opaque_u_missing", refused.code
  end

  # The Python section refuses this value too, since its resistance is not finite.
  def test_a_value_too_small_to_have_a_resistance_blocks
    assert_equal [["window_type.construction_unavailable", true]],
                 findings_of(element("wel_Sleeve000001", **rated("opaque_door", 1e-310)))
  end

  # A caller may write a band as 1 or as 1.0.
  def test_a_square_sleeve_is_one_install_row_however_its_sides_are_written
    write_type(SLEEVE, "Sleeve", 1.0, [[1, element("wel_Sleeve000001", **rated("through_wall_equipment", 2.839))]])
    place(@house, SOUTH, SLEEVE, "wun_Sleeve000001", [2, 0, 2])
    assert_equal [4], rows(extract, X::OPAQUE_INSTALLS).map { |row| row["quantity"] }
  end

  def test_a_panel_that_lets_sun_in_blocks
    assert_equal [["window_type.opaque_panel_transmits", true]],
                 findings_of(element("wel_Sleeve000001", :export_as => "opaque_door", **made_of("glz_Glass0000001")))
  end

  def test_equipment_better_than_r2_warns_and_exports
    assert_equal [["window_type.equipment_u_low", false]],
                 findings_of(element("wel_Sleeve000001", **rated("through_wall_equipment", 1.5)))
    assert_equal [1.5], rows(extract, X::DOORS).map { |row| row["u_w_m2k"] }
  end

  # The highest U-value the opaque construction takes is lower than a window's: 6 W/m2K leaves as a window only.
  def test_a_worked_out_u_value_past_the_limit_blocks_an_opaque_element_and_not_a_window
    product("glazings", "id" => "glz_Panel0000001", "name" => "Thin panel", "ug_w_m2k" => 8.5, "g_value" => 0)
    values = made_of("glz_Panel0000001")
    assert_equal [["window_type.construction_unavailable", true]],
                 findings_of(element("wel_Sleeve000001", :export_as => "opaque_panel", **values))
    window = W::Types::KIND.store.read(@model, SLEEVE).merge("elements" => [element("wel_Sleeve000001", **values)])
    W::Types::KIND.store.write(@model, window)
    assert_empty preflight
  end

  def test_a_rated_element_exports_whatever_became_of_the_products_it_keeps
    kept = element("wel_Sleeve000001", **made_of("glz_GONE00000000"), **rated("opaque_door", 1.2))
    assert_empty findings_of(kept)
    assert_equal [1.2], rows(extract, X::DOORS).map { |row| row["u_w_m2k"] }
  end

  def test_the_report_lists_the_elements_their_installs_and_what_each_face_keeps
    registered = PhComposer::Registry.current.export_contributors.fetch(X::DOORS)
    result = {
      X::DOORS => {
        "opaque_elements" => %w[one two].map do |id|
          { "identifier" => id, "unit_id" => id, "type_id" => SLEEVE, "type_name" => "<Sleeve>", "zone_id" => HOUSE,
            "face_id" => "fac_North", "is_exterior_door" => false, "u_w_m2k" => 2.839, "area_m2" => 0.18 }
        end,
        "opaque_face_areas" => [{ "face_id" => "fac_North", "zone_id" => HOUSE, "gross_area_m2" => 30.0,
                                  "glazed_area_m2" => 1.5, "opaque_element_area_m2" => 0.36, "net_area_m2" => 28.14 }]
      },
      X::OPAQUE_INSTALLS => { "opaque_install_runs" => [
        { "identifier" => "wit", "display_name" => "Sleeve", "zone_id" => HOUSE, "type_id" => SLEEVE,
          "type_name" => "<Sleeve>", "install_id" => STANDARD, "install_name" => "Standard", "group" => "15-Ambient",
          "psi_w_mk" => 0.04, "quantity" => 4, "length_m" => 0.6, "heat_loss_w_k" => 0.096 }
      ] }
    }
    report = lambda do |value, units|
      registered.report.call(PhComposer::Export::ResultView.new(value, registered), units).join
    end
    html = report.call(result, "si")
    assert_includes html, "<h2>Opaque elements</h2>"
    assert_includes html, "<td>&lt;Sleeve&gt;</td><td>#{HOUSE}</td><td>2</td><td>No</td><td>2.839</td><td>0.36</td>"
    assert_includes html, "<td>Standard</td><td>4</td><td>0.6</td><td>0.04</td><td>0.096</td>"
    assert_includes html, "<td>fac_North</td><td>30</td><td>1.5</td><td>0.36</td><td>28.14</td>"
    assert_includes report.call(result, "ip"), "<td>0.5</td><td>3.88</td>"
    assert_includes report.call(result.slice(X::DOORS), "si"), "no installation loss"
    assert_equal "", report.call({}, "si")
  end
end
