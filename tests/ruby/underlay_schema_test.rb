# frozen_string_literal: true

require_relative "../test_helper"

# The underlay mark and the grid as stored (context/CONTRACTS.md, "Underlays").
class UnderlaySchemaTest < PhComposerTestCase
  Schema = PhComposer::Underlays::Schema
  STORE = PhComposer::Records::EntityStore

  RECORD = { "schema_version" => 1, "id" => "und_Ab12Cd34Ef56", "kind" => "plan", "file_name" => "first-floor.dxf",
             "source_sha256" => "a" * 64, "tag_persistent_id" => 4821,
             "fit" => { "drawing_m" => [[0, 0], [9.144, 0]], "model_m" => [[0, 0, 3.2], [9.144, 0, 3.2]],
                        "scale" => 1.0 } }.freeze

  def test_name_cannot_disclose_folders_and_optional_metadata_is_preserved
    refute_empty Schema.record_problems(RECORD.merge("file_name" => "/tmp/demo.dxf"))
    refute_empty Schema.record_problems(RECORD.merge("file_name" => "C:\\demo.dxf"))
    assert_empty Schema.record_problems(RECORD.merge("user_data" => {}, "extension_data" => {}))
  end

  def test_a_placed_record_and_a_marked_group_with_no_file_or_fit_read
    assert_empty Schema.record_problems(RECORD)
    assert_empty Schema.record_problems(RECORD.merge("file_name" => nil, "source_sha256" => nil, "fit" => nil))
  end

  def test_a_record_with_a_folder_path_shape_or_a_bad_kind_or_fit_does_not_read
    refute_empty Schema.record_problems(RECORD.merge("kind" => "section"))
    refute_empty Schema.record_problems(RECORD.merge("id" => "zon_Ab12Cd34Ef56"))
    refute_empty Schema.record_problems(RECORD.merge("fit" => RECORD["fit"].merge("scale" => 0)))
    refute_empty Schema.record_problems(RECORD.merge("path" => "/Users/someone/first-floor.dxf"))
  end

  def test_the_mark_claims_skips_every_walk_and_does_not_end_the_version_walk
    group = Sketchup::Group.new(1)
    Schema::STORE.write(group, RECORD)
    assert STORE.claimed?([group])
    assert STORE.skips_walk?(group)
    refute STORE.stops_version_walk?(group)
    refute STORE.skips_walk?(Sketchup::Group.new(2))
  end

  def test_grid_labels_are_unique_within_each_list_and_a_grid_line_needs_two_points_apart
    grid = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 10]] },
                         { "label" => "A ", "points_m" => [[5, 0], [5, 0.005]] }],
             "heights" => [{ "label" => "A", "height_m" => 3.2 }] }

    assert_equal ["$.lines repeats the label A", "$.lines[1].points_m are under 10 mm apart"],
                 Schema.grid_problems(grid)
    assert_empty Schema.grid_problems(Schema::EMPTY_GRID)
  end
end
