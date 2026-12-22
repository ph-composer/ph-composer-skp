# frozen_string_literal: true

require "json"
require_relative "../test_helper"
class ZonesDrawTest < PhComposerTestCase
  BV = PhComposer::BuildingVersions
  Z = PhComposer::Zones
  FG = PhComposer::FaceGeometry
  API = PhComposer::API

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def rect(x0, y0, x1, y1)
    [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
  end

  def draw(zones, preview: false, digest: nil)
    if preview
      return API.preview(:context => @context, :name => "ph_composer.zones.draw",
                         :params => { "zones" => zones })
    end
    request = { "sequence" => next_seq, "expected_revision" => @session.revision }
    request["proposal_digest"] = digest if digest
    API.invoke(:context => @context, :name => "ph_composer.zones.draw",
               :params => { "zones" => zones }, :request => request)
  end

  def next_seq
    @sequence = (@sequence || 0) + 1
  end

  def world_normals(zone_occ)
    matrix = zone_occ.transform.to_a
    zone_occ.entity.entities.grep(Sketchup::Face).map do |face|
      normal = face.normal
      FG.world_normal([normal.x, normal.y, normal.z], matrix).map { |v| v.round(6) }
    end
  end

  def zone_world_bounds_m(zone_occ)
    transform = zone_occ.transform
    points = zone_occ.entity.entities.grep(Sketchup::Face).flat_map do |face|
      face.vertices.map { |vertex| vertex.position.transform(transform) }
    end
    {
      :min_x => points.map(&:x).min * FG::INCH_TO_M, :max_x => points.map(&:x).max * FG::INCH_TO_M,
      :min_y => points.map(&:y).min * FG::INCH_TO_M, :max_y => points.map(&:y).max * FG::INCH_TO_M,
      :min_z => points.map(&:z).min * FG::INCH_TO_M, :max_z => points.map(&:z).max * FG::INCH_TO_M
    }
  end

  def seed_model_segment
    @model.set_attribute(Z::Options::SEGMENTS.store.dictionary, "bsg_Seed00000001",
                         JSON.generate("id" => "bsg_Seed00000001", "schema_version" => 1,
                                       "name" => "Seed", "colour" => "#112233",
                                       "export_identifier" => "bseg_seed00000001"))
  end

  def assert_classified_and_untagged(zones)
    untagged = @model.layers[0]
    zones.each do |zone|
      assert_equal untagged, zone.entity.layer if zone.entity.respond_to?(:layer)
      zone.entity.entities.grep(Sketchup::Face).each do |face|
        assert_kind_of Hash, Z::Faces::FACE_STORE.read(face)
        assert_kind_of Hash, Z::STAMP_STORE.read(face)
        assert_equal untagged, face.layer if face.respond_to?(:layer)
        Array(face.edges).each { |edge| assert_equal untagged, edge.layer if edge.respond_to?(:layer) }
      end
    end
  end

  def zone_volume_m3(zone)
    PhComposer::EnclosedVolume.m3(zone.entity.entities.grep(Sketchup::Face).map do |face|
      PhComposer::FaceCapture.call(face, zone.transform).loops_m
    end)
  end

  def test_draws_basement_and_upper_zone_creating_first_version_in_one_undo_step
    seed_model_segment
    @model.active_layer = @model.layers.add("ActiveTag") if @model.layers.respond_to?(:add)
    l_shape = [[0, 0], [10, 0], [10, 4], [4, 4], [4, 8], [0, 8]]
    before_ops = @model.operations.length

    result = draw([
      { "outline_m" => rect(0, 0, 10, 8), "base_height_m" => -3.0, "top_height_m" => 0.0,
        "name" => "Basement", "ground_depth_mm" => 0.0 },
      { "outline_m" => l_shape, "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "Level 1" }
    ])

    assert_equal %w[completed committed], result.values_at("status", "effect"), result.inspect
    value = result.fetch("value")
    assert_equal [true, BV::DEFAULT_FIRST_NAME, 2],
                 [value.fetch("created_version"), value.fetch("version_name"), value.fetch("zone_ids").length]
    assert_equal before_ops + 1, @model.operations.length

    version = BV.index(@model).first
    assert_equal value.fetch("version_id"), version.id
    assert_nil @model.attribute_dictionary(Z::Options::SEGMENTS.store.dictionary)&.[]("bsg_Seed00000001")
    assert_kind_of String, version.entity.get_attribute(Z::Options::SEGMENTS.store.dictionary, "bsg_Seed00000001")

    zones = Z::Occurrences.zones(PhComposer::Scope.active(@model))
    basement = zones.find { |zone| zone.record["name"] == "Basement" }
    upper = zones.find { |zone| zone.record["name"] == "Level 1" }
    assert_equal [6, 8], [basement, upper].map { |zone| zone.entity.entities.grep(Sketchup::Face).length }
    assert_includes world_normals(basement), [0.0, 0.0, -1.0]
    assert_includes world_normals(basement), [0.0, 0.0, 1.0]
    assert_in_delta 240.0, zone_volume_m3(basement), 1.0e-3
    assert_in_delta 168.0, zone_volume_m3(upper), 1.0e-3
    assert_classified_and_untagged([basement, upper])
    kinds = result.fetch("affected").map { |row| row["kind"] }
    assert_equal [1, 2, 0], [kinds.count("building_version"), kinds.count("zone"), kinds.count("face")]

    @model.undo
    assert_nil BV.state(@model)
    assert_empty BV.index(@model)
    @model.redo
    assert_equal 2, Z::Occurrences.zones(PhComposer::Scope.active(@model)).length
  end

  def test_draws_correctly_under_translated_rotated_and_mirrored_building_version
    first = draw([{ "outline_m" => rect(0, 0, 2, 2), "base_height_m" => 0.0, "top_height_m" => 2.0 }])
    assert_equal "completed", first.fetch("status"), first.inspect
    version = BV.index(@model).first
    rot90 = Geom::Transformation.new([0.0, 1.0, 0.0, 0.0,
                                      -1.0, 0.0, 0.0, 0.0,
                                      0.0, 0.0, 1.0, 0.0,
                                      0.0, 0.0, 0.0, 1.0])
    translate = Geom::Transformation.translation([20.0 / FG::INCH_TO_M, -10.0 / FG::INCH_TO_M, 5.0 / FG::INCH_TO_M])
    mirror = Geom::Transformation.scaling(-1.0, 1.0, 1.0)
    version.entity.transformation = translate * rot90 * mirror

    result = draw([{ "outline_m" => rect(1, 2, 6, 5), "base_height_m" => 3.0, "top_height_m" => 6.0,
                     "name" => "Transformed" }])
    assert_equal "completed", result.fetch("status"), result.inspect

    zone = Z::Occurrences.zones(PhComposer::Scope.active(@model)).find { |item| item.record["name"] == "Transformed" }
    bounds = zone_world_bounds_m(zone)
    assert_in_delta 1.0, bounds[:min_x], 1.0e-5
    assert_in_delta 6.0, bounds[:max_x], 1.0e-5
    assert_in_delta 2.0, bounds[:min_y], 1.0e-5
    assert_in_delta 5.0, bounds[:max_y], 1.0e-5
    assert_in_delta 3.0, bounds[:min_z], 1.0e-5
    assert_in_delta 6.0, bounds[:max_z], 1.0e-5

    normals = world_normals(zone)
    assert_equal [[0.0, 0.0, -1.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0],
                  [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [-1.0, 0.0, 0.0]].sort, normals.sort
  end

  def test_respects_suggest_on_make_false
    settings = Z::Faces::Settings.read(@model)
    API.invoke(:context => @context, :name => "ph_composer.zones.settings.update",
               :params => { "values" => settings.merge("suggest_on_make" => false), "expected_values" => settings },
               :request => { "sequence" => next_seq, "expected_revision" => @session.revision })

    result = draw([{ "outline_m" => rect(0, 0, 5, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_equal "completed", result.fetch("status"), result.inspect
    zone = Z::Occurrences.zones(PhComposer::Scope.active(@model)).first
    zone.entity.entities.grep(Sketchup::Face).each do |face|
      assert_nil Z::Faces::FACE_STORE.read(face)
      assert_nil Z::STAMP_STORE.read(face)
    end
  end

  def test_reserves_explicit_names_and_handles_segment_and_level_options
    created = draw([{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0,
                      "name" => "Seed" }])
    assert_equal "completed", created.fetch("status")
    options = API.query(:context => @context, :name => "ph_composer.zones.options.all", :params => {}).fetch("value")
    default_seg = options.fetch("default_segment_id")
    managed = API.invoke(
      :context => @context, :name => "ph_composer.zones.options.manage",
      :params => {
        "collection" => "level",
        "options" => [{ "id" => "new:1", "name" => "L1", "colour" => "#AA0000" }],
        "expected_options" => [], "default_segment_id" => default_seg,
        "expected_default_segment_id" => default_seg, "replacements" => {}
      },
      :request => { "sequence" => next_seq, "expected_revision" => @session.revision }
    )
    level_id = managed.dig("value", "created_ids", "new:1")

    result = draw([
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 },
      { "outline_m" => rect(4, 0, 8, 4), "base_height_m" => 0.0, "top_height_m" => 3.0,
        "name" => "Zone 1", "building_segment_id" => nil, "level_id" => level_id, "ground_depth_mm" => -500.0 }
    ])
    assert_equal "completed", result.fetch("status"), result.inspect
    zones = Z::Occurrences.zones(PhComposer::Scope.active(@model))
    by_id = zones.to_h { |zone| [zone.record.fetch("id"), zone.record] }
    first_rec = by_id.fetch(result.dig("value", "zone_ids", 0))
    second_rec = by_id.fetch(result.dig("value", "zone_ids", 1))
    assert_equal "Zone 2", first_rec.fetch("name")
    assert_equal default_seg, first_rec.fetch("building_segment_id")
    assert_equal "Zone 1", second_rec.fetch("name")
    assert_nil second_rec.fetch("building_segment_id")
    assert_equal level_id, second_rec.fetch("level_id")
    assert_in_delta(-500.0, second_rec.fetch("ground_depth_mm"), 1.0e-6)
  end

  def test_batch_and_single_row_refusals_write_nothing
    single = draw([{ "outline_m" => [[0, 0], [4, 4], [4, 0], [0, 4]], "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_equal %w[refused none geometry.invalid], single.values_at("status", "effect", "code")
    assert_equal 1, single.fetch("message").scan("Nothing was written.").length
    assert_equal 0, single.dig("detail", "refused", 0, "index")

    multi = draw([
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 },
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 3.0, "top_height_m" => 3.0 },
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0,
        "building_segment_id" => "bsg_000000000000" },
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0,
        "level_id" => "lvl_000000000000" }
    ])
    assert_equal %w[refused none], multi.values_at("status", "effect")
    assert_includes multi.fetch("message"), "3 of 4 Zones were refused"
    assert_equal [[1, "geometry.invalid"], [2, "target.not_found"], [3, "target.not_found"]],
                 multi.dig("detail", "refused").map { |row| row.values_at("index", "code") }
    assert_nil BV.state(@model)
  end

  def test_closes_open_edit_context_and_refuses_inactive_or_locked_or_shared_version
    wrapper = Sketchup::Group.new(901, Sketchup::Entities.new)
    @model.entities << wrapper
    @model.active_path = [wrapper]

    other = Sketchup::Model.new
    Sketchup.active_model = other
    inactive = draw([{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_equal "session.inactive", inactive.fetch("code"), inactive.inspect

    Sketchup.active_model = @model
    before_ops = @model.operations.length
    ok = draw([{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_equal "completed", ok.fetch("status"), ok.inspect
    assert_nil @model.active_path
    assert_equal before_ops + 1, @model.operations.length

    version = BV.index(@model).first
    version.entity.locked = true
    assert_equal "target.locked",
                 draw([{ "outline_m" => rect(4, 0, 8, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
                   .fetch("code")
    version.entity.locked = false

    @model.entities.add_instance(version.entity.definition, Geom::Transformation.new)
    assert_equal "target.shared_definition",
                 draw([{ "outline_m" => rect(4, 0, 8, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
                   .fetch("code")
  end

  def test_preview_digest_parity_and_mid_batch_failure_rolls_back
    zones = [{ "outline_m" => rect(0, 0, 5, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }]
    preview = draw(zones, :preview => true)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    digest = preview.fetch("proposal_digest")
    assert_kind_of String, digest

    invoked = draw(zones, :digest => digest)
    assert_equal "completed", invoked.fetch("status"), invoked.inspect
    assert_equal preview.dig("value", "zone_ids"), invoked.dig("value", "zone_ids")
    assert_equal digest, invoked.fetch("proposal_digest")

    @model.undo
    calls = 0
    original = Sketchup::Entities.instance_method(:add_face)
    Sketchup::Entities.define_method(:add_face) do |points|
      calls += 1
      return nil if calls == 3

      original.bind_call(self, points)
    end
    begin
      failed = draw(zones)
      assert_equal %w[failed rolled_back], failed.values_at("status", "effect"), failed.inspect
      assert_nil BV.state(@model)
      assert_empty BV.index(@model)
    ensure
      Sketchup::Entities.define_method(:add_face, original)
    end
  end

  def test_adjacent_drawn_zones_solve_with_zero_findings
    drawn = draw([
      { "outline_m" => rect(0, 0, 5, 4), "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "West" },
      { "outline_m" => rect(5, 0, 10, 4), "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "East" }
    ])
    assert_equal "completed", drawn.fetch("status"), drawn.inspect
    zones = Z::Occurrences.zones(PhComposer::Scope.active(@model))
    solved = API.invoke(:context => @context, :name => "ph_composer.zones.solve_adjacency",
                        :params => { "zones" => zones.map(&:reference) },
                        :request => { "sequence" => next_seq, "expected_revision" => @session.revision })
    assert_equal "completed", solved.fetch("status"), solved.inspect
    assert_empty solved.fetch("findings")
    assert_equal 1, solved.dig("value", "pair_ids").length, solved.inspect
    faces = API.query(:context => @context, :name => "ph_composer.zones.faces.list", :params => {}).fetch("value")
    surface_faces = faces.fetch("faces").select { |row| row.dig("values", "boundary_condition") == "Surface" }
    assert_equal 2, surface_faces.length, faces.inspect
  end

  def test_hundred_drawn_and_refused_zones_fit_reply_budget
    limit = Z::Draw::LIMIT
    rows = limit.times.map do |i|
      x = (i % 10) * 5.0
      y = (i / 10) * 5.0
      { "outline_m" => rect(x, y, x + 4.0, y + 4.0), "base_height_m" => 0.0, "top_height_m" => 3.0 }
    end
    result = draw(rows)
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal limit, result.dig("value", "zone_ids").length
    zone_row = result.fetch("affected").find { |row| row["kind"] == "zone" }
    path_text = zone_row.dig("reference", "zone_path").join(",")
    longer = limit * ((2 * 8) - path_text.length)
    assert_operator JSON.generate(result).bytesize + longer, :<, PhComposer::Pages::REPLY_BYTES

    bad_rows = limit.times.map do |i|
      { "outline_m" => rect(i * 5.0, 0, i * 5.0 + 4.0, 4.0), "base_height_m" => 3.0, "top_height_m" => 1.0 }
    end
    refused = draw(bad_rows)
    assert_equal "refused", refused.fetch("status")
    assert_equal limit, refused.dig("detail", "refused").length
    assert_operator JSON.generate(refused).bytesize, :<, PhComposer::Pages::REPLY_BYTES
  end

  def test_refuses_unadopted_choices_and_singular_active_version_transform
    building = @model.entities.add_group
    BV.write_record(building, BV.build_record(:id => "bvr_AAAAAAAAAAAA", :name => "Building"))
    BV.write_state(@model, :active_id => "bvr_AAAAAAAAAAAA", :order => ["bvr_AAAAAAAAAAAA"])
    copied_seg = { "id" => "bsg_Copied000001", "schema_version" => 1, "name" => "Other",
                   "colour" => "#224466", "export_identifier" => "bseg_copied000001" }
    zone = building.entities.add_group
    Z::ZONE_STORE.write(zone, {
      "id" => "zon_Copied000001", "schema_version" => 3, "name" => "Copied",
      "building_segment_id" => copied_seg["id"], "level_id" => nil, "ground_depth_mm" => 0.0,
      "user_data" => {}, "extension_data" => {},
      "choice_evidence" => { "source_model_id" => "zmo_Other0000001", "building_segment" => copied_seg, "level" => nil }
    })

    row = [{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }]
    assert_equal "zone.options_adoption_required", draw(row).fetch("code")

    building.transformation = Geom::Transformation.scaling(0.0, 1.0, 1.0)
    assert_equal "geometry.invalid", draw(row, :preview => true).fetch("code")
    assert_equal "geometry.invalid", draw(row).fetch("code")
  end

  def test_nonzero_ground_depth_tolerance_overflow_and_long_id_refusal_budget
    result = draw([
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.1, "top_height_m" => 3.1,
        "name" => "AtDepth", "ground_depth_mm" => 100.0 },
      { "outline_m" => rect(4, 0, 8, 4), "base_height_m" => 0.101, "top_height_m" => 3.101,
        "name" => "AboveDepth", "ground_depth_mm" => 100.0 }
    ])
    assert_equal "completed", result.fetch("status"), result.inspect
    zones = Z::Occurrences.zones(PhComposer::Scope.active(@model))
    floor_bc = lambda do |name|
      zone = zones.find { |item| item.record["name"] == name }
      records = zone.entity.entities.grep(Sketchup::Face).map { |face| Z::Faces::FACE_STORE.read(face) }
      records.find { |record| record["face_type"] == "Floor" }.fetch("boundary_condition")
    end
    assert_equal "Ground", floor_bc.call("AtDepth")
    assert_equal "Outdoors", floor_bc.call("AboveDepth")

    overflow = [{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 10**400, "top_height_m" => 10**400 + 3 }]
    assert_equal "geometry.invalid", draw(overflow, :preview => true).fetch("code")
    assert_equal "geometry.invalid", draw(overflow).fetch("code")

    long_id = "bsg_#{'z' * 180}"
    long_rows = Z::Draw::LIMIT.times.map do
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0,
        "building_segment_id" => long_id }
    end
    refused = draw(long_rows)
    assert_equal "refused", refused.fetch("status")
    assert_operator JSON.generate(refused).bytesize, :<, PhComposer::Pages::REPLY_BYTES
  end

  def test_refuses_invertible_transform_overflow_for_single_row_in_batch
    first = draw([{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_equal "completed", first.fetch("status"), first.inspect
    version = BV.index(@model).first
    version.entity.transformation = Geom::Transformation.scaling(1.0e-300, 1.0e150, 1.0e150)
    ops_before = @model.operations.length
    zones_before = Z::Occurrences.zones(PhComposer::Scope.active(@model)).length

    batch = [
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 },
      { "outline_m" => rect(1.0e7, 0, 1.0e7 + 4.0, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }
    ]
    [draw(batch, :preview => true), draw(batch)].each do |outcome|
      assert_equal %w[refused none geometry.invalid], outcome.values_at("status", "effect", "code"), outcome.inspect
      refused_rows = outcome.dig("detail", "refused")
      assert_equal [[1, "geometry.invalid"]], refused_rows.map { |row| row.values_at("index", "code") }
      assert_includes refused_rows.dig(0, "message"), "Transformed outline coordinates"
    end
    assert_equal ops_before, @model.operations.length
    assert_equal zones_before, Z::Occurrences.zones(PhComposer::Scope.active(@model)).length
  end
end
