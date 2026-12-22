# frozen_string_literal: true

require "json"
require_relative "../test_helper"
class SpacesDrawTest < PhComposerTestCase
  BV = PhComposer::BuildingVersions
  Z = PhComposer::Zones
  S = PhComposer::Spaces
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

  def next_seq
    @sequence = (@sequence || 0) + 1
  end

  def draw_zones(zones)
    API.invoke(:context => @context, :name => "ph_composer.zones.draw",
               :params => { "zones" => zones },
               :request => { "sequence" => next_seq, "expected_revision" => @session.revision })
  end

  def draw_spaces(spaces, preview: false, digest: nil)
    if preview
      return API.preview(:context => @context, :name => "ph_composer.spaces.draw",
                         :params => { "spaces" => spaces })
    end
    request = { "sequence" => next_seq, "expected_revision" => @session.revision }
    request["proposal_digest"] = digest if digest
    API.invoke(:context => @context, :name => "ph_composer.spaces.draw",
               :params => { "spaces" => spaces }, :request => request)
  end

  def zone_refs
    Z::Occurrences.zones(PhComposer::Scope.active(@model)).map(&:reference)
  end

  def space_floor_z_m(space)
    space.volumes.first.entity.entities.grep(Sketchup::Face).first.vertices.first
         .position.transform(space.volumes.first.transform).z * FG::INCH_TO_M
  end

  def assert_spaces_locked_upward_and_untagged(spaces)
    untagged = @model.layers[0]
    spaces.each do |sp|
      assert_equal untagged, sp.entity.layer if sp.entity.respond_to?(:layer)
      volume = sp.volumes.first
      assert volume.entity.locked?
      face = volume.entity.entities.grep(Sketchup::Face).first
      normal = face.normal
      world = FG.world_normal([normal.x, normal.y, normal.z], volume.transform.to_a)
      assert_operator world[2], :>, 0.99
      assert_equal untagged, face.layer if face.respond_to?(:layer)
      Array(face.edges).each { |edge| assert_equal untagged, edge.layer if edge.respond_to?(:layer) }
    end
  end

  def test_draws_adjacent_edge_sharing_spaces_and_concave_mezzanine_in_one_undo_step
    drawn_zone = draw_zones([{ "outline_m" => rect(0, 0, 12, 8), "base_height_m" => 1.0, "top_height_m" => 6.0,
                               "name" => "Main" }])
    assert_equal "completed", drawn_zone.fetch("status"), drawn_zone.inspect
    zone_ref = zone_refs.first
    l_shape = [[0, 4], [6, 4], [6, 6], [2, 6], [2, 8], [0, 8]]
    before_ops = @model.operations.length

    result = draw_spaces([
      { "outline_m" => rect(0, 0, 6, 4), "zone" => zone_ref, "name" => "Living" },
      { "outline_m" => rect(6, 0, 12, 4), "zone" => zone_ref, "name" => "Kitchen" },
      { "outline_m" => l_shape, "zone" => zone_ref, "base_height_m" => 3.5, "height_m" => 2.4,
        "name" => "Mezzanine", "weighting_factor" => 0.5 }
    ])

    assert_equal %w[completed committed], result.values_at("status", "effect"), result.inspect
    assert_equal [3, 4, before_ops + 1],
                 [result.dig("value", "space_ids").length, result.fetch("affected").length, @model.operations.length]
    assert_equal BV.index(@model).first.id, result.dig("value", "version_id")

    scan = S::Occurrences.scan(PhComposer::Scope.active(@model))
    assert_equal %w[1 2 3], scan.spaces.map { |sp| sp.record.fetch("number") }.sort
    assert_spaces_locked_upward_and_untagged(scan.spaces)

    mezz = scan.spaces.find { |sp| sp.record["name"] == "Mezzanine" }
    living = scan.spaces.find { |sp| sp.record["name"] == "Living" }
    assert_in_delta 3.5, space_floor_z_m(mezz), 1.0e-5
    assert_in_delta 1.0, space_floor_z_m(living), 1.0e-5
    assert_in_delta 2.4, mezz.record.fetch("default_height_m"), 1.0e-6
    assert_in_delta 2.4, S::Settings.read(@model).fetch("last_height_m"), 1.0e-6

    @model.undo
    assert_empty S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces
    @model.redo
    assert_equal 3, S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces.length
  end

  def test_draws_correctly_under_transformed_version_and_closes_active_context
    draw_zones([{ "outline_m" => rect(0, 0, 10, 8), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    version = BV.index(@model).first
    rot90 = Geom::Transformation.new([0.0, 1.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0,
                                      0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0])
    translate = Geom::Transformation.translation([15.0 / FG::INCH_TO_M, 8.0 / FG::INCH_TO_M, 2.0 / FG::INCH_TO_M])
    mirror = Geom::Transformation.scaling(-1.0, 1.0, 1.0)
    version.entity.transformation = translate * rot90 * mirror
    wrapper = Sketchup::Group.new(961, Sketchup::Entities.new)
    @model.entities << wrapper
    @model.active_path = [wrapper]

    result = draw_spaces([{ "outline_m" => rect(1, 2, 5, 6), "base_height_m" => 1.5, "zone" => zone_refs.first }])
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_nil @model.active_path

    sp = S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces.first
    volume = sp.volumes.first
    face = volume.entity.entities.grep(Sketchup::Face).first
    points = face.vertices.map { |vertex| vertex.position.transform(volume.transform) }
    assert_in_delta 1.0, points.map(&:x).min * FG::INCH_TO_M, 1.0e-5
    assert_in_delta 5.0, points.map(&:x).max * FG::INCH_TO_M, 1.0e-5
    assert_in_delta 2.0, points.map(&:y).min * FG::INCH_TO_M, 1.0e-5
    assert_in_delta 6.0, points.map(&:y).max * FG::INCH_TO_M, 1.0e-5
    assert_in_delta 1.5, points.map(&:z).min * FG::INCH_TO_M, 1.0e-5
    world = FG.world_normal([face.normal.x, face.normal.y, face.normal.z], volume.transform.to_a)
    assert_operator world[2], :>, 0.99
  end

  def test_unversioned_model_draws_at_root_and_reserves_explicit_numbers
    unhosted = draw_spaces([
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "name" => "Auto" },
      { "outline_m" => rect(4, 0, 8, 4), "base_height_m" => 0.0, "name" => "First", "number" => "1" }
    ])
    assert_equal "completed", unhosted.fetch("status"), unhosted.inspect
    refute unhosted.fetch("value").key?("version_id")
    refute unhosted.fetch("value").key?("version_name")
    assert_nil BV.state(@model)

    spaces = S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces
    auto = spaces.find { |sp| sp.record["name"] == "Auto" }
    first = spaces.find { |sp| sp.record["name"] == "First" }
    assert_equal "2", auto.record.fetch("number")
    assert_equal "1", first.record.fetch("number")
    assert_equal 1, auto.path.length
  end

  def test_base_height_defaults_from_unclassified_zone_and_refuses_when_missing
    settings = Z::Faces::Settings.read(@model)
    API.invoke(:context => @context, :name => "ph_composer.zones.settings.update",
               :params => { "values" => settings.merge("suggest_on_make" => false), "expected_values" => settings },
               :request => { "sequence" => next_seq, "expected_revision" => @session.revision })
    draw_zones([{ "outline_m" => rect(0, 0, 6, 4), "base_height_m" => 2.25, "top_height_m" => 5.25 }])
    zone_ref = zone_refs.first

    ok = draw_spaces([{ "outline_m" => rect(0, 0, 3, 4), "zone" => zone_ref }])
    assert_equal "completed", ok.fetch("status"), ok.inspect
    sp = S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces.first
    z_m = sp.volumes.first.entity.entities.grep(Sketchup::Face).first.vertices.first
            .position.transform(sp.volumes.first.transform).z * FG::INCH_TO_M
    assert_in_delta 2.25, z_m, 1.0e-5

    no_zone = draw_spaces([{ "outline_m" => rect(0, 0, 3, 4) }])
    assert_equal %w[refused none geometry.invalid], no_zone.values_at("status", "effect", "code")
    assert_equal 1, no_zone.fetch("message").scan("Nothing was written.").length

    # Clear faces in the Zone to verify refusal when Zone has no envelope Faces.
    zone_occ = Z::Occurrences.zones(PhComposer::Scope.active(@model)).first
    zone_occ.entity.entities.erase_entities(*zone_occ.entity.entities.grep(Sketchup::Face))
    empty_zone = draw_spaces([{ "outline_m" => rect(0, 0, 3, 4), "zone" => zone_ref }])
    assert_equal %w[refused none geometry.invalid], empty_zone.values_at("status", "effect", "code")
  end

  def test_batch_refusal_version_guards_open_context_and_rollback
    wrapper = Sketchup::Group.new(951, Sketchup::Entities.new)
    @model.entities << wrapper
    @model.active_path = [wrapper]
    other = Sketchup::Model.new
    Sketchup.active_model = other
    assert_equal "session.inactive",
                 draw_spaces([{ "outline_m" => rect(0, 0, 3, 3), "base_height_m" => 0.0 }]).fetch("code")

    Sketchup.active_model = @model
    draw_zones([{ "outline_m" => rect(0, 0, 10, 8), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    assert_nil @model.active_path
    zone_ref = zone_refs.first

    bad_batch = draw_spaces([
      { "outline_m" => rect(0, 0, 4, 4), "zone" => zone_ref },
      { "outline_m" => [[0, 0], [4, 4], [4, 0], [0, 4]], "zone" => zone_ref },
      { "outline_m" => rect(4, 0, 8, 4) }
    ])
    assert_equal %w[refused none], bad_batch.values_at("status", "effect")
    assert_includes bad_batch.fetch("message"), "2 of 3 Spaces were refused"
    assert_equal [[1, "geometry.invalid"], [2, "geometry.invalid"]],
                 bad_batch.dig("detail", "refused").map { |row| row.values_at("index", "code") }

    version = BV.index(@model).first
    version.entity.locked = true
    assert_equal "target.locked",
                 draw_spaces([{ "outline_m" => rect(0, 0, 4, 4), "zone" => zone_ref }]).fetch("code")
    version.entity.locked = false

    shared_copy = @model.entities.add_instance(version.entity.definition, Geom::Transformation.new)
    assert_equal "target.shared_definition",
                 draw_spaces([{ "outline_m" => rect(0, 0, 4, 4), "zone" => zone_ref }]).fetch("code")
    @model.entities.erase_entities(shared_copy)

    version.entity.transformation = Geom::Transformation.scaling(0.0, 1.0, 1.0)
    row = [{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0 }]
    assert_equal "geometry.invalid", draw_spaces(row, :preview => true).fetch("code")
    assert_equal "geometry.invalid", draw_spaces(row).fetch("code")
  end

  def test_preview_digest_parity_rollback_and_end_to_end_preflight
    draw_zones([
      { "outline_m" => rect(0, 0, 5, 4), "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "West" },
      { "outline_m" => rect(5, 0, 10, 4), "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "East" }
    ])
    refs = zone_refs
    API.invoke(:context => @context, :name => "ph_composer.zones.solve_adjacency",
               :params => { "zones" => refs },
               :request => { "sequence" => next_seq, "expected_revision" => @session.revision })

    rows = [
      { "outline_m" => rect(0, 0, 5, 4), "zone" => refs[0], "name" => "W", "height_m" => 2.7 },
      { "outline_m" => rect(5, 0, 10, 4), "zone" => refs[1], "name" => "E", "height_m" => 2.9 }
    ]
    preview = draw_spaces(rows, :preview => true)
    digest = preview.fetch("proposal_digest")
    invoked = draw_spaces(rows, :digest => digest)
    assert_equal "completed", invoked.fetch("status"), invoked.inspect
    assert_equal preview.dig("value", "space_ids"), invoked.dig("value", "space_ids")
    assert_equal digest, invoked.fetch("proposal_digest")
    assert_in_delta 2.9, S::Settings.read(@model).fetch("last_height_m"), 1.0e-6

    zones_pf = API.query(:context => @context, :name => "ph_composer.zones.faces.export_preflight", :params => {})
    spaces_pf = API.query(:context => @context, :name => "ph_composer.spaces.export_preflight", :params => {})
    assert_equal "completed", zones_pf.fetch("status"), zones_pf.inspect
    assert_equal "completed", spaces_pf.fetch("status"), spaces_pf.inspect
    assert_empty spaces_pf.dig("value", "findings")

    @model.undo
    calls = 0
    original = Sketchup::Entities.instance_method(:add_face)
    Sketchup::Entities.define_method(:add_face) do |points|
      calls += 1
      return nil if calls == 2

      original.bind_call(self, points)
    end
    begin
      failed = draw_spaces(rows)
      assert_equal %w[failed rolled_back], failed.values_at("status", "effect"), failed.inspect
      assert_empty S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces
    ensure
      Sketchup::Entities.define_method(:add_face, original)
    end
  end

  def test_hundred_drawn_and_refused_spaces_fit_reply_budget
    limit = S::Draw::LIMIT
    rows = limit.times.map do |i|
      x = (i % 10) * 5.0
      y = (i / 10) * 5.0
      { "outline_m" => rect(x, y, x + 4.0, y + 4.0), "base_height_m" => 0.0 }
    end
    result = draw_spaces(rows)
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal limit, result.dig("value", "space_ids").length
    longer = limit * ((2 * 8) - result.dig("affected", 0, "reference", "entity_path").join(",").length)
    assert_operator JSON.generate(result).bytesize + longer, :<, PhComposer::Pages::REPLY_BYTES

    bad_rows = limit.times.map do |i|
      { "outline_m" => rect(i * 5.0, 0, i * 5.0 + 4.0, 4.0) }
    end
    refused = draw_spaces(bad_rows)
    assert_equal "refused", refused.fetch("status")
    assert_equal limit, refused.dig("detail", "refused").length
    assert_operator JSON.generate(refused).bytesize, :<, PhComposer::Pages::REPLY_BYTES

    overflow = [{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 10**400 }]
    assert_equal "geometry.invalid", draw_spaces(overflow, :preview => true).fetch("code")
    assert_equal "geometry.invalid", draw_spaces(overflow).fetch("code")

    mixed_schema = draw_spaces([
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "height_m" => -1.0 },
      { "outline_m" => rect(4, 0, 8, 4) }
    ])
    assert_equal %w[refused none params.invalid], mixed_schema.values_at("status", "effect", "code")
    assert_nil mixed_schema.dig("detail", "refused")
    refute_empty mixed_schema.dig("detail", "findings")
  end

  def test_refuses_overflowing_height_and_invertible_transform_overflow
    last_before = S::Settings.read(@model).fetch("last_height_m")
    tall = [{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "height_m" => 1.0e308 }]
    [draw_spaces(tall, :preview => true), draw_spaces(tall)].each do |outcome|
      assert_equal %w[refused none geometry.invalid], outcome.values_at("status", "effect", "code"), outcome.inspect
    end
    assert_equal last_before, S::Settings.read(@model).fetch("last_height_m")
    %w[ph_composer.spaces.all ph_composer.spaces.list].each do |query|
      assert_equal "completed", API.query(:context => @context, :name => query, :params => {}).fetch("status")
    end

    draw_zones([{ "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0, "top_height_m" => 3.0 }])
    version = BV.index(@model).first
    version.entity.transformation = Geom::Transformation.scaling(1.0e-300, 1.0e150, 1.0e150)
    ops_before = @model.operations.length
    batch = [
      { "outline_m" => rect(0, 0, 4, 4), "base_height_m" => 0.0 },
      { "outline_m" => rect(1.0e7, 0, 1.0e7 + 4.0, 4), "base_height_m" => 0.0 }
    ]
    [draw_spaces(batch, :preview => true), draw_spaces(batch)].each do |outcome|
      assert_equal %w[refused none geometry.invalid], outcome.values_at("status", "effect", "code"), outcome.inspect
      refused_rows = outcome.dig("detail", "refused")
      assert_equal [[1, "geometry.invalid"]], refused_rows.map { |row| row.values_at("index", "code") }
      assert_includes refused_rows.dig(0, "message"), "Transformed outline coordinates"
    end
    assert_equal ops_before, @model.operations.length
    assert_empty S::Occurrences.scan(PhComposer::Scope.active(@model)).spaces
  end
end
