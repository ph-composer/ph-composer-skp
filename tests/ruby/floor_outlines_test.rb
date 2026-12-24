# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/agent_reads"
require_relative "../support/space_fixtures"

# The two reads a check measures up from: every Space's Floor Segments, and every Zone Face classified as Floor,
# each with its world outline.
class FloorOutlinesTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  SEGMENTS = "ph_composer.spaces.floor_segments"
  FLOORS = "ph_composer.zones.faces.floors"
  # A quarter turn about z, mirrored, 10 m along x and 1 m up: [x, y, z] lands at [y + 10, x, z + 1].
  TURNED = Geom::Transformation.new([0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 10 * INCHES, 0, INCHES, 1])

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def ask(name, params = {})
    result = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def invoke(name, params)
    @sequence += 1
    result = API.invoke(:context => @context, :name => name, :params => params,
                        :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def pages(name, key, params = {})
    rows = []
    cursor = nil
    loop do
      page = ask(name, params.merge("limit" => 1).merge(cursor ? { "cursor" => cursor } : {}))
      rows.concat(page.fetch(key))
      return rows unless (cursor = page.fetch("next_cursor"))
    end
  end

  def assert_points(expected, actual)
    assert_equal expected.length, actual.length
    expected.flatten.zip(actual.flatten).each { |left, right| assert_in_delta left, right, 1e-9 }
  end

  # A 3 m high Zone 4 m wide and 5 m deep, its floor at `level`, holding one Space whose floor is 0.2 m above it.
  def storey(base, letter, level, transformation: nil)
    space = space_group(base + 10, space_record(letter, :number => "1", :name => "Room #{letter}"),
                        [volume_group(base + 20, volume_record(letter),
                                      [floor_face(base + 30, rectangle(0, 0, 4, 5, level + 0.2),
                                                  segment_record(letter))])])
    zone_group(base, letter, [space, *zone_faces(base + 40, letter, level)], :transformation => transformation)
  end

  def zone_faces(base, letter, level)
    [["Floor", level], ["RoofCeiling", level + 3]].each_with_index.map do |(type, height), index|
      face = floor_face(base + index, rectangle(0, 0, 4, 5, height))
      ZONES::Faces::FACE_STORE.write(face, "id" => "fac_#{letter * 11}#{index}", "schema_version" => 1,
                                           "face_type" => type, "boundary_condition" => "Outdoors",
                                           "user_data" => {}, "extension_data" => {})
      face
    end
  end

  def test_each_floor_segment_names_its_space_and_zone_and_equals_the_paged_reads
    @model.entities << storey(1000, "A", 0) << storey(2000, "B", 3)
    rows = ask("#{SEGMENTS}.all").fetch("floor_segments")
    assert_equal ["Room A", "Room B"], rows.map { |row| row.fetch("space_name") }
    assert_equal [{ "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [1000] },
                  { "zone_id" => "zon_BBBBBBBBBBBB", "zone_path" => [2000] }], rows.map { |row| row.fetch("zone") }
    assert_points rectangle(0, 0, 4, 5, 3.2), rows.last.fetch("loops_m").first
    paged = rows.flat_map do |row|
      pages("#{SEGMENTS}.list", "floor_segments", "space" => row.fetch("space"), "fields" => ["loops_m"])
    end
    assert_equal paged, rows.map { |row| row.except("space", "space_name", "zone") }
  end

  def test_a_space_in_no_zone_has_none_and_a_volume_outside_every_space_is_left_out
    loose = space_group(3000, space_record("C", :number => "1", :name => "Loose"),
                        [volume_group(3010, volume_record("C"), [floor_face(3020, rectangle(0, 0, 1, 1),
                                                                            segment_record("C"))])])
    orphan = volume_group(3100, volume_record("D"), [floor_face(3110, rectangle(5, 0, 1, 1), segment_record("D"))])
    @model.entities << loose << orphan
    rows = ask("#{SEGMENTS}.all").fetch("floor_segments")
    assert_equal [["Loose", nil]], rows.map { |row| row.values_at("space_name", "zone") }
  end

  def test_only_faces_classified_as_floor_are_read_and_the_pages_joined_are_the_whole_read
    @model.entities << storey(1000, "A", 0) << storey(2000, "B", 3)
    unclassified = floor_face(4001, rectangle(9, 0, 1, 1))
    @model.entities << zone_group(4000, "E", [unclassified])
    rows = ask("#{FLOORS}.all").fetch("floors")
    assert_equal %w[fac_AAAAAAAAAAA0 fac_BBBBBBBBBBB0], rows.map { |row| row.dig("reference", "entity_id") }
    assert_points rectangle(0, 0, 4, 5, 3), rows.last.fetch("loops_m").first
    assert_equal rows, pages("#{FLOORS}.list", "floors")
  end

  def test_a_bad_limit_or_cursor_refuses_before_any_face_is_read
    @model.entities << storey(1000, "A", 0) << storey(2000, "B", 3)
    cursor = ask("#{FLOORS}.list", "limit" => 1).fetch("next_cursor")
    other = ask("ph_composer.zones.faces.list", "limit" => 1).fetch("next_cursor")
    invoke("ph_composer.zones.faces.attached_zone.save", "values" => { "name" => "Garage", "kind" => "garage" })
    # An unreadable record makes any walk refuse with its own code.
    face = @model.entities.to_a.first.entities.grep(Sketchup::Face).first
    face.set_attribute(ZONES::Faces::FACE_STORE.dictionary, ZONES::Faces::FACE_STORE.key, "{")
    codes = [{ "limit" => 0 }, { "cursor" => "x" }, { "cursor" => other }, { "cursor" => cursor }, {}].map do |params|
      API.query(:context => @context, :name => "#{FLOORS}.list", :params => params).fetch("code")
    end
    assert_equal %w[query.limit_invalid params.invalid params.invalid query.cursor_expired record.unreadable], codes
  end

  # A round Floor of 720 corners outgrows an agent's reply: its summary row and its fragments fit, and the Floor
  # after it is still reached.
  def test_an_agent_reads_a_floor_too_detailed_for_one_reply_and_the_one_after_it
    ring = Array.new(720) { |at| Math::PI * at / 360 }.map { |turn| [20 + Math.cos(turn), Math.sin(turn), 0.0] }
    round = floor_face(6001, ring)
    ZONES::Faces::FACE_STORE.write(round, "id" => "fac_RRRRRRRRRRR0", "schema_version" => 1, "face_type" => "Floor",
                                          "boundary_condition" => "Ground", "user_data" => {}, "extension_data" => {})
    @model.entities << zone_group(900, "R", [round]) << storey(1000, "A", 0)
    agent = agent_reader
    rows = agent.rows_of("#{FLOORS}.list", { "geometry" => "summary", "limit" => 1 }, "floors", :pages => 2)
    assert_equal [[1, 720], [1, 4]], rows.map { |row| row.values_at("loop_count", "point_count") }
    whole = ask("#{FLOORS}.all").fetch("floors").first
    detail = { "face" => rows.first.fetch("reference"), "path" => ["loops_m"] }
    assert_equal whole.fetch("loops_m"), agent.fragments_of("#{FLOORS}.detail", detail)
    { "target.not_found" => { "entity_path" => [9] },
      "target.changed" => { "entity_id" => "fac_AAAAAAAAAAA9" } }.each do |code, change|
      refused = agent.query("#{FLOORS}.detail", detail.merge("face" => detail.fetch("face").merge(change)))
      assert_equal code, refused.fetch("code")
    end
    started = agent.query("#{FLOORS}.detail", detail).fetch("value")
    invoke("ph_composer.zones.faces.clear_classification", "faces" => [detail.fetch("face")])
    resumed = agent.query("#{FLOORS}.detail", detail.merge("cursor" => started.fetch("next_cursor")))
    assert_equal "query.cursor_expired", resumed.fetch("code"), "the Face is no longer a Floor"
  end

  # The AgentReads helpers over a real executor, apart from this test's own API reads.
  def agent_reader
    access = PhComposer::AgentAccess
    issued = access::Tokens.issue(:capabilities => %w[read])
    token = access::Tokens.snapshot.fetch(access::Tokens.digest(issued.fetch("token")))
    executor = access::Executor.new(:tools => access::Tools::TABLE)
    test = self
    session = @session
    Object.new.extend(AgentReads).tap do |reader|
      reader.instance_exec { @executor, @token, @session = executor, token, session }
      %i[assert assert_equal assert_operator].each do |name|
        reader.define_singleton_method(name) { |*args| test.public_send(name, *args) }
      end
    end
  end

  def test_a_copied_rotated_and_mirrored_zone_gives_each_occurrence_its_own_outline
    first = storey(1000, "A", 0, :transformation => TURNED)
    copy = Sketchup::Group.new(5000, first.entities,
                               :transformation => Geom::Transformation.translation([0, 0, 3 * INCHES]) * TURNED)
    ZONES::ZONE_STORE.write(copy, ZONES::ZONE_STORE.read(first))
    @model.entities << first << copy
    UI.run_timers # the copy watch gives the copy its own identity, as in SketchUp
    [["#{SEGMENTS}.all", "floor_segments", "entity_path", 0.2],
     ["#{FLOORS}.all", "floors", "zone_path", 0]].each do |name, key, path, height|
      rows = ask(name).fetch(key)
      assert_equal [1000, 5000], rows.map { |row| row.dig("reference", path, 0) }
      expected = rectangle(0, 0, 4, 5, height).map { |x, y, z| [y + 10, x, z + 1] }
      assert_points expected, rows.first.fetch("loops_m").first
      assert_points expected.map { |x, y, z| [x, y, z + 3] }, rows.last.fetch("loops_m").first
    end
  end

  def test_only_the_active_building_versions_floors_are_read_and_a_locked_one_reads_the_same
    versions = PhComposer::BuildingVersions
    first = "bvr_111111111111"
    dictionary = { versions::VERSION_DICTIONARY => { "record" => JSON.generate(
      "id" => first, "schema_version" => 1, "name" => "Option A", "existing" => false, "locked" => false,
      "copied_from_id" => nil
    ) } }
    @model.entities << Sketchup::Group.new(900, Sketchup::Entities.new([storey(1000, "A", 0)]), dictionary,
                                           :name => "Option A")
    versions.write_state(@model, :active_id => first, :order => [first])
    version = invoke("ph_composer.building_versions.duplicate", "name" => "Option B").fetch("id")
    active = PhComposer::Scope.active(@model).group
    read = -> { [ask("#{SEGMENTS}.all").fetch("floor_segments"), ask("#{FLOORS}.all").fetch("floors")] }
    before = read.call
    assert_equal [1, 1], before.map(&:length)
    assert_equal [active.persistent_id], [before[0][0].dig("reference", "entity_path", 0),
                                          before[1][0].dig("reference", "zone_path", 0)].uniq
    invoke("ph_composer.building_versions.set_locked", "version_id" => version, "locked" => true)
    assert_equal before, read.call
  end
end
