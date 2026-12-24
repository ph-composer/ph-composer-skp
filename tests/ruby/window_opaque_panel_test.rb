# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/fixture_files"
require_relative "../support/window_record_fixtures"

# Owns tests/fixtures/windows/opaque_panel.json: Window Types with every state an opaque element can be in, as
# `types.all` answers them, with the products they name and the rules the panel repeats. The Window Types tab's
# JavaScript tests and the UI preview draw these answers, so what they show is what Ruby sends. Every value is
# synthetic.
class WindowOpaquePanelTest < PhComposerTestCase
  include FixtureFiles
  include WindowRecordFixtures

  E = W::ElementExport
  SIDES = W::Types::SIDES
  GOLDEN = File.expand_path("../fixtures/windows/opaque_panel.json", __dir__)
  DOOR_FRAME, FIXED_FRAME, LOUVER_FRAME = %w[frm_DoorFrame120 frm_FixedFrame9 frm_AluminumBlk].freeze
  PANEL, GLASS, SHEET = %w[glz_DoorPanel000 glz_TripleGlass0 glz_SheetMetal00].freeze
  WALL_EDGE, SLEEVE_EDGE = %w[psi_WallEdge0000 psi_SleeveEdge00].freeze
  FRAMES = { DOOR_FRAME => { "name" => "Door frame 120", "width_m" => 0.12, "uf_w_m2k" => 1.6, "psi_g_w_mk" => 0.05 },
             FIXED_FRAME => { "name" => "Fixed frame 90", "width_m" => 0.09, "uf_w_m2k" => 1.1,
                              "psi_g_w_mk" => 0.035 },
             LOUVER_FRAME => { "name" => "Aluminium frame 60", "width_m" => 0.06, "uf_w_m2k" => 7.0,
                               "psi_g_w_mk" => 0.0 } }.freeze
  GLAZINGS = { PANEL => { "name" => "Insulated door panel", "ug_w_m2k" => 0.8, "g_value" => 0.0 },
               GLASS => { "name" => "Triple glazing", "ug_w_m2k" => 0.6, "g_value" => 0.5 },
               SHEET => { "name" => "Sheet metal panel", "ug_w_m2k" => 5.6, "g_value" => 0.0 } }.freeze
  INSTALLS = { WALL_EDGE => { "name" => "Wall edge", "psi_w_mk" => 0.04 },
               SLEEVE_EDGE => { "name" => "Sleeve edge", "psi_w_mk" => 0.1 } }.freeze
  SETTINGS = { "default_psi_install_id" => WALL_EDGE, "default_psi_install_w_mk" => 0.04,
               "default_install_depth_m" => 0.1 }.freeze

  def element(name, frame, glazing, exporting = {}, **changes)
    W::Types.blank(0, 0, :identity => window_allocator).merge(
      { "name" => name, "glazing_id" => glazing, "frames" => SIDES.to_h { |side| [side, frame] },
        "operation" => frame && { "type" => "swing", "directions" => ["left"] } },
      changes.transform_keys(&:to_s), exporting
    )
  end

  def opaque(choice, **values)
    { "export_as" => choice, "opaque" => E::DEFAULTS.merge(values.transform_keys(&:to_s)) }
  end

  def rated(value)
    opaque("opaque_door", :u_source => "rated", :rated_u_w_m2k => value)
  end

  def sleeve(exporting)
    element("Sleeve", nil, nil, exporting, :installs => SIDES.to_h { |side| [side, SLEEVE_EDGE] })
  end

  def types
    door_size = [[2.13], [0.91]]
    sleeve_size = [[0.41], [1.07]]
    sidelight = element("Sidelight", FIXED_FRAME, GLASS, :column_span => [1, 1],
                                                         :operation => { "type" => "fixed", "directions" => [] })
    { "DoorAsWindow" => ["101 Door as a window", *door_size, element("Door", DOOR_FRAME, PANEL)],
      "DoorWorked00" => ["102 Entry door", *door_size, element("Door", DOOR_FRAME, PANEL, opaque("opaque_door"))],
      "DoorRated000" => ["103 Service door", *door_size, element("Door", DOOR_FRAME, PANEL, rated(1.2))],
      "DoorBlank000" => ["104 Door, no value yet", *door_size, element("Door", nil, nil, rated(nil))],
      "DoorSidelite" => ["105 Door, sidelight", [2.13], [0.91, 0.45],
                         element("Door", DOOR_FRAME, PANEL, opaque("opaque_door")), sidelight],
      "DoorGlazed00" => ["106 Glazed door", *door_size, element("Door", DOOR_FRAME, GLASS, opaque("opaque_door"))],
      "PanelMetal00" => ["201 Sheet metal panel", *door_size,
                         element("Panel", LOUVER_FRAME, SHEET, opaque("opaque_panel"))],
      "Sleeve000000" => ["301 Heat pump sleeve", *sleeve_size, sleeve("export_as" => "through_wall_equipment")],
      "SleeveBetter" => ["302 Tested sleeve", *sleeve_size,
                         sleeve(opaque("through_wall_equipment", :equipment_u_w_m2k => 1.5))],
      "SleeveNoSize" => ["303 Sleeve, no size yet", [nil], [1.07],
                         sleeve("export_as" => "through_wall_equipment")] }
  end

  def rows(records)
    { "records" => records.map do |id, values|
      { "id" => id, "display_label" => values.fetch("name"), "values" => values, "user_data" => {},
        "extension_data" => {}, "findings" => [] }
    end }
  end

  def products
    { "frames" => FRAMES, "glazings" => GLAZINGS, "psi_install_types" => INSTALLS }.transform_values do |records|
      records.to_h { |id, values| [id, values.merge("id" => id)] }
    end
  end

  def type_rows
    types.map do |id, (name, rows_m, columns_m, *elements)|
      record = { "id" => "wnt_#{id}", "schema_version" => 1, "name" => name, "rows_m" => rows_m,
                 "columns_m" => columns_m, "elements" => elements, "product_photos" => [] }
      assert_empty W::Types::KIND.problems(record), name
      view = { "id" => record.fetch("id"), "display_label" => name, "user_data" => {}, "extension_data" => {},
               "values" => record.reject { |key, _| %w[id schema_version].include?(key) } }
      W::Snapshot.type(view, record, products, SETTINGS)
    end
  end

  def test_the_opaque_types_the_panel_and_the_preview_draw
    write_or_compare(GOLDEN, "types" => { "records" => type_rows, "unreadable" => [] },
                             "frames" => rows(FRAMES), "glazings" => rows(GLAZINGS),
                             "psi_install_types" => rows(INSTALLS), "settings" => SETTINGS,
                             "rules" => { "choices" => E::CHOICES, "u_sources" => E::U_SOURCES,
                                          "defaults" => E::DEFAULTS, "max_u_w_m2k" => E::MAX_U_W_M2K,
                                          "r2_u_w_m2k" => E::R2_U_W_M2K })
  end
end
