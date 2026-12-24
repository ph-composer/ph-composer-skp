# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/window_record_fixtures"

# What a Window Type element exports as, and an opaque one's U-value: the stored form, each grid gesture, the
# thermal result and totals, the drawn definition and the library row (context/CONTRACTS.md, "Export as").
class WindowElementExportTest < PhComposerTestCase
  include WindowRecordFixtures

  E = W::ElementExport
  U = W::Units
  RATED = { "u_source" => "rated", "rated_u_w_m2k" => 1.2, "equipment_u_w_m2k" => 2.839 }.freeze
  DEFAULT_PSI = "psi_AAAAAAAAAAAA"

  def door(cell, opaque = RATED)
    cell.merge("export_as" => "opaque_door", "opaque" => opaque)
  end

  # `count` elements of 1 x 2 m side by side, each with the same products and a panel of `g_value`.
  def type(count = 1)
    record = window_record("rows_m" => [2.0], "columns_m" => [1.0] * count)
    record["elements"] = count.times.map do |column|
      W::Types.blank(0, column, :identity => window_allocator)
              .merge("name" => "Element #{column + 1}", "glazing_id" => "glz_AAAAAAAAAAAA",
                     "frames" => W::Types::SIDES.to_h { |side| [side, "frm_AAAAAAAAAAAA"] },
                     "operation" => { "type" => "fixed", "directions" => [] })
    end
    record
  end

  def products(g_value: 0)
    { "frames" => { "frm_AAAAAAAAAAAA" => { "id" => "frm_AAAAAAAAAAAA", "width_m" => 0.1, "uf_w_m2k" => 1.0,
                                            "psi_g_w_mk" => 0.03 } },
      "glazings" => { "glz_AAAAAAAAAAAA" => { "id" => "glz_AAAAAAAAAAAA", "ug_w_m2k" => 0.6,
                                              "g_value" => g_value } },
      "psi_install_types" => { DEFAULT_PSI => { "id" => DEFAULT_PSI, "psi_w_mk" => 0.04 } } }
  end

  def calculate(record, **options)
    W::Thermal.calculate(record, products(**options), DEFAULT_PSI)
  end

  def set(record, values)
    id = record["elements"].first["id"]
    W::GridOperations.set_element_export(record, values.merge("element_id" => id))
  end

  def codes(detail)
    detail.fetch("findings").map { |finding| finding.fetch("code") }
  end

  def test_an_element_without_the_fields_is_a_window_and_the_fields_are_closed_and_bounded
    record = type
    cell = record["elements"].first
    assert_equal ["window", nil, false], [E.choice(cell), E.u_source(cell), E.opaque?(cell)]
    assert_empty W::Types::KIND.problems(record)
    accepted = [door(cell), cell.merge("export_as" => "window"), cell.merge("export_as" => "opaque_panel"),
                door(cell, RATED.merge("rated_u_w_m2k" => 5.5)), door(cell, RATED.merge("rated_u_w_m2k" => nil))]
    accepted.each { |element| assert_empty W::Types::KIND.problems(record.merge("elements" => [element])) }
    refused = [cell.merge("export_as" => "sleeve"), door(cell, RATED.merge("rated_u_w_m2k" => 0)),
               door(cell, RATED.merge("equipment_u_w_m2k" => 5.51)), door(cell, RATED.merge("films" => true)),
               door(cell, "u_source" => "rated"), cell.merge("opaque" => nil)]
    refused.each { |element| refute_empty W::Types::KIND.problems(record.merge("elements" => [element])), element }
  end

  def test_an_empty_element_refuses_both_fields
    empty = W::Types.blank(0, 0, :identity => window_allocator).merge("kind" => "empty")
    [{ "export_as" => "window" }, { "opaque" => RATED }].each do |field|
      assert_includes W::Types::KIND.problems(type.merge("elements" => [empty.merge(field)])),
                      "Empty elements are wall area and have no Export as or opaque U-value."
    end
    record = type.merge("elements" => [empty])
    assert_raises(PhComposer::CodedError) { set(record, "export_as" => "opaque_door") }
  end

  def test_door_to_equipment_and_back_keeps_both_values_the_products_and_the_operation
    record = type
    original = PhComposer::DeepCopy.call(record)
    rated = set(record, "export_as" => "opaque_door", "u_source" => "rated", "rated_u_w_m2k" => 1.2)
    assert_equal original, record
    equipment = set(rated, "export_as" => "through_wall_equipment")
    assert_equal({ "u_source" => "rated", "rated_u_w_m2k" => 1.2, "equipment_u_w_m2k" => 2.839 },
                 equipment["elements"].first["opaque"])
    typed = set(equipment, "export_as" => "through_wall_equipment", "rated_u_w_m2k" => 3.1)
    back = set(typed, "export_as" => "opaque_door")
    assert_equal [1.2, "rated"], [E.rated_u(back["elements"].first), E.u_source(back["elements"].first)]
    assert_equal 3.1, E.rated_u(set(back, "export_as" => "through_wall_equipment")["elements"].first)
    kept = %w[glazing_id frames installs operation]
    assert_equal original["elements"].first.slice(*kept), back["elements"].first.slice(*kept)
    window = set(back, "export_as" => "window")["elements"].first
    refute window.key?("export_as")
    assert_equal 1.2, window.dig("opaque", "rated_u_w_m2k")
  end

  def test_equipment_starts_at_r2_stays_blank_when_cleared_and_keeps_a_doors_source
    started = set(type, "export_as" => "through_wall_equipment")
    assert_equal 2.839, E.rated_u(started["elements"].first)
    typed = set(started, "export_as" => "through_wall_equipment", "rated_u_w_m2k" => 3.0)
    assert_equal "frame_and_panel", typed["elements"].first.dig("opaque", "u_source")
    cleared = set(started, "export_as" => "through_wall_equipment", "rated_u_w_m2k" => nil)
    assert_nil E.rated_u(cleared["elements"].first)
    returned = set(set(cleared, "export_as" => "window"), "export_as" => "through_wall_equipment")
    assert_nil E.rated_u(returned["elements"].first), "a cleared value stays cleared through a window and back"
    written = type["elements"].first.merge("export_as" => "through_wall_equipment")
    assert_equal 2.839, E.rated_u(written), "written whole, it starts there too"
    assert_equal "rated", E.u_source(cleared["elements"].first)
    [{ "export_as" => "through_wall_equipment", "u_source" => "frame_and_panel" },
     { "export_as" => "window", "rated_u_w_m2k" => 1.0 }].each do |values|
      assert_equal "validation.failed", assert_raises(PhComposer::CodedError) { set(type, values) }.code
    end
  end

  # An element that never was opaque and one set back to a window with nothing kept are stored alike.
  def test_a_window_with_nothing_kept_is_stored_without_the_fields
    record = type
    assert_equal record, set(set(record, "export_as" => "opaque_door"), "export_as" => "window")
  end

  def test_paste_merge_split_and_flip_carry_the_fields_and_empty_drops_them
    record = type(2)
    left, right = record["elements"]
    record["elements"] = [door(left), right]
    paste = lambda do |from, to|
      W::GridOperations.paste(record, "source_id" => from["id"], "ids" => [to["id"]])["elements"]
                       .find { |cell| cell["id"] == to["id"] }
    end
    assert_equal ["opaque_door", RATED], paste.call(left, right).values_at("export_as", "opaque")
    assert_empty paste.call(right, left).keys & E::FIELDS, "a window pasted onto a door leaves nothing of the door"

    merged = W::GridOperations.merge(record, { "ids" => [right["id"], left["id"]] }, window_allocator)
    assert_equal [["opaque_door", RATED]], merged["elements"].map { |cell| cell.values_at("export_as", "opaque") }
    split = W::GridOperations.split(merged, { "element_id" => merged["elements"].first["id"] }, window_allocator)
    assert_equal [["opaque_door", RATED]] * 2, split["elements"].map { |cell| cell.values_at("export_as", "opaque") }
    flipped = W::GridOperations.flip(record)["elements"].find { |cell| cell["id"] == left["id"] }
    assert_equal ["opaque_door", [1, 1]], flipped.values_at("export_as", "column_span")

    empty = W::GridOperations.kind(record, "ids" => [left["id"]], "kind" => "empty")
    assert_empty W::Types::KIND.problems(empty)
    assert_empty empty["elements"].find { |cell| cell["id"] == left["id"] }.keys & E::FIELDS
  end

  def test_a_rated_element_needs_no_products_and_loses_u_times_area_with_its_installs
    record = type
    record["elements"] = [door(W::Types.blank(0, 0, :identity => window_allocator))]
    thermal = calculate(record)
    detail = thermal.fetch("elements").first
    assert_empty detail.fetch("findings")
    assert detail.fetch("complete")
    assert_in_delta 1.2 * 2.0, detail["h_construction_w_k"], 1e-12
    assert_in_delta 0.04 * 6.0, detail["h_install_w_k"], 1e-12
    assert_in_delta 1.2, detail["uw_w_m2k"], 1e-12
    assert_equal %w[opaque_door rated], detail.values_at("export_as", "u_source")
    assert_equal 2.839, calculate(set(window_record("rows_m" => [0.3], "columns_m" => [0.6]),
                                      "export_as" => "through_wall_equipment")).dig("elements", 0, "uw_w_m2k")
    # The mockup's door loses the same either way: rated at the Uw its Frame and panel give.
    parts = type
    parts["elements"].first["export_as"] = "opaque_door"
    worked_out = calculate(parts).fetch("elements").first
    window = calculate(type).fetch("elements").first
    assert_equal window.slice("uw_w_m2k", "h_construction_w_k", "h_install_w_k"),
                 worked_out.slice("uw_w_m2k", "h_construction_w_k", "h_install_w_k")
    assert_equal "frame_and_panel", worked_out["u_source"]
  end

  def test_a_blank_rating_a_transmitting_panel_and_low_equipment_each_have_their_finding
    record = type
    cell = record["elements"].first
    detail = lambda do |element, **options|
      calculate(record.merge("elements" => [element]), **options).fetch("elements").first
    end
    blank = detail.call(door(cell, RATED.merge("rated_u_w_m2k" => nil)))
    assert_equal [["window_type.opaque_u_missing"], false, nil], [codes(blank), blank["complete"], blank["uw_w_m2k"]]
    panel = cell.merge("export_as" => "opaque_panel")
    sunny = detail.call(panel, :g_value => 0.4)
    assert_equal [["window_type.opaque_panel_transmits"], false], [codes(sunny), sunny["complete"]]
    assert_empty codes(detail.call(panel))
    assert_empty codes(detail.call(cell)), "a window with a g-value of 0 has no finding"
    equipment = ->(u) { set(record, "export_as" => "through_wall_equipment", "rated_u_w_m2k" => u)["elements"].first }
    better = detail.call(equipment.call(1.5))
    assert_equal [["window_type.equipment_u_low"], true], [codes(better), better["complete"]]
    [2.839, 0.5 * 5.678263].each { |u| assert_empty codes(detail.call(equipment.call(u))), u }
  end

  def test_totals_keep_uw_to_windows_and_a_shared_edge_has_no_install_loss
    record = type(2)
    mixed = record.merge("elements" => [door(record["elements"][0]), record["elements"][1]])
    window = calculate(record).fetch("elements")[1]
    thermal = calculate(mixed)
    assert_equal window["uw_w_m2k"], thermal["uw_w_m2k"]
    assert_equal [2.0, 2.0, 0.0], thermal.values_at("area_m2", "opaque_area_m2", "empty_area_m2")
    assert_in_delta 2.4, thermal["h_opaque_w_k"], 1e-12
    assert_in_delta 1.2, thermal["u_opaque_w_m2k"], 1e-12
    # Two horizontal sides of 1 m and one vertical of 2 m; the side it shares with the window has none.
    assert_in_delta 0.04 * 4.0, thermal["h_opaque_install_w_k"], 1e-12
    assert_in_delta (2.4 + 0.16) / 2.0, thermal["u_opaque_effective_w_m2k"], 1e-12
    shared = thermal.fetch("elements").map { |detail| detail["edges"].map { |edge| edge["install"]["source"] } }
    assert_equal [%w[default shared default default], %w[default default default shared]], shared
    assert thermal["complete"]
  end

  def test_a_type_with_no_windows_has_no_uw_and_one_with_no_opaque_element_no_opaque_value
    record = type
    windows = calculate(record)
    assert_equal [0, nil, nil], windows.values_at("opaque_area_m2", "h_opaque_w_k", "u_opaque_w_m2k")
    opaque = calculate(record.merge("elements" => [door(record["elements"].first)]))
    assert_equal [0, nil, nil], opaque.values_at("area_m2", "uw_w_m2k", "u_effective_w_m2k")
    assert_in_delta 1.2, opaque["u_opaque_w_m2k"], 1e-12
    assert_empty opaque["findings"]
    assert opaque["complete"]
    JSON.generate(opaque)
  end

  def test_a_rated_element_does_not_report_a_missing_glazing_or_frame_it_keeps
    record = type
    record["elements"].first.merge!("glazing_id" => "glz_GONE00000000")
    held = products
    find = ->(cell) { W::Snapshot.product_findings(record.merge("elements" => [cell]), held).map { |row| row["side"] } }
    assert_equal ["glazing"], find.call(record["elements"].first)
    rated = door(record["elements"].first)
    assert_empty find.call(rated)
    rated["installs"] = rated["installs"].merge("top" => "psi_GONE00000000")
    assert_equal ["top"], find.call(rated)
  end

  def test_an_opaque_element_is_drawn_solid_and_a_change_of_export_as_changes_the_signature
    model = Sketchup.active_model
    record = type(2)
    mixed = record.merge("elements" => [door(record["elements"][0]), record["elements"][1]])
    plan = U::DefinitionPlan.build(mixed)
    definition = U::DefinitionWriter.create(:model => model, :type => mixed, :plan => plan)
    names = definition.entities.grep(Sketchup::Face).map { |face| [face.material.name, face.back_material.name].uniq }
    assert_equal [["PhComposer_Window_Opaque"], ["PhComposer_Window_Glass"]], names
    assert_equal 1.0, model.materials["PhComposer_Window_Opaque"].alpha
    assert_equal 2, plan.panes.length, "one Face an element, with no Frame drawn"
    signatures = %w[window opaque_door through_wall_equipment opaque_panel].map do |choice|
      cell = record["elements"][0].merge("export_as" => choice)
      U::DefinitionPlan.build(record.merge("elements" => [cell, record["elements"][1]])).signature
    end
    assert_equal 4, signatures.uniq.length
    assert_equal U::DefinitionPlan.build(record).signature, signatures.first, "absent is a window"
    revalued = U::DefinitionPlan.build(mixed.merge("elements" => [door(record["elements"][0], RATED.merge(
      "rated_u_w_m2k" => 2.0
    )), record["elements"][1]]))
    assert_equal plan.signature, revalued.signature, "a value alone redraws nothing"
  end

  # The digest this row had before elements had the fields: an imported Type's stored fingerprint must still be
  # current.
  BEFORE_EXPORT_AS = "e419b3215187fd1380ac57f6fb962865e0d72413bf640fca1fc6be9cdebd71c8"

  def test_a_library_row_without_the_fields_keeps_its_fingerprint_and_one_with_them_goes_both_ways
    library = W::TypeLibrary
    row = library.reverse(type.merge("id" => "wnt_AAAAAAAAAAAA"))
    assert_equal BEFORE_EXPORT_AS, library.fingerprint(row)
    cell = row["elements"].first
    spelled = cell.merge("export_as" => "window", "opaque" => E::DEFAULTS)
    assert_equal BEFORE_EXPORT_AS, library.fingerprint(row.merge("elements" => [spelled]))
    refute_equal BEFORE_EXPORT_AS, library.fingerprint(row.merge("elements" => [door(cell)]))

    written = library.reverse(type.merge("id" => "wnt_AAAAAAAAAAAA", "elements" => [door(cell)]))
    assert_empty PhComposer::JsonSchema.validate(written, library.wire_schema)
    assert_equal door(cell), library.map(written)["elements"].first
    whole = library.map(written.merge("elements" => [door(cell, RATED.merge("rated_u_w_m2k" => 2))]))
    assert_equal 2.0.to_s, whole["elements"].first.dig("opaque", "rated_u_w_m2k").to_s
    assert_equal "library.row_semantic_invalid", assert_raises(PhComposer::CodedError) {
      library.map(written.merge("elements" => [door(cell, RATED.merge("rated_u_w_m2k" => 9))]))
    }.code
  end
end
