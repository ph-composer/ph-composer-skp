# frozen_string_literal: true

require_relative "../test_helper"

class ExportPreflightTest < PhComposerTestCase
  API = PhComposer::API

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id, :capabilities => ["read"])
  end

  # The findings other than the non-blocking defaults on a bare seeded Zone (no Spaces, Ventilator, Hot Water System,
  # Climate or dwelling counts), which never block the HBJSON.
  def beside_spaces(outcome)
    findings = outcome.dig("value", "findings")
    lacking = %w[space.zone_without_spaces mechanical.zone_unventilated mechanical.zone_no_hot_water
                 climate.missing programs.counts_missing programs.no_floor_area certification.limits_not_entered]
    spaces, others = findings.partition { |finding| lacking.include?(finding["code"]) }
    assert(spaces.none? { |finding| finding.fetch("blocks_export") })
    others
  end

  # blocks_export is the HBJSON's, so a row about an exporter's file alone that sets it is a contributor's
  # defect: the aggregate preflight fails rather than report the HBJSON blocked.
  def test_a_finding_about_an_exporters_file_alone_cannot_block_the_hbjson
    scoped = { "code" => "climate.missing", "section" => PhComposer::Climate::SiteExport::SECTION,
               "object_id" => "Site", "message" => "No climate.", "blocks_export" => true, "exporters" => ["metr"] }
    assert_raises(PhComposer::InternalError) { PhComposer::Export.check_finding!(scoped) }
    allowed = scoped.merge("blocks_export" => false, "blocks" => ["metr"])
    assert_same allowed, PhComposer::Export.check_finding!(allowed)
    outcome = PhComposer::Climate::SiteExport.stub(:preflight, { "findings" => [scoped], "repairs" => [] }) do
      API.export_preflight(:context => @context)
    end
    refute_equal "completed", outcome.fetch("status")
  end

  def test_read_only_preflight_reports_empty_model_without_a_task_or_destination
    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    assert_equal %w[climate.missing zone.none], outcome.dig("value", "findings").map { |finding| finding.fetch("code") }
    assert_empty outcome.dig("value", "repairs")
    assert_empty @model.operations
    assert_nil UI.last_savepanel
  end

  def test_unclassified_faces_have_public_locate_and_all_zone_solve_is_explicit_and_checked
    group = seed_zone
    outcome = API.export_preflight(:context => @context)
    assert_equal "completed", outcome.fetch("status")
    finding = beside_spaces(outcome).first
    assert_equal "face.unclassified", finding.fetch("code")
    assert_equal "ph_composer.zones.faces.locate", finding.dig("locate", "name")
    reference = finding.dig("locate", "params", "faces", 0)
    assert_equal [100], reference.fetch("zone_path")
    assert_equal [101], reference.fetch("entity_path")
    repair = outcome.dig("value", "repairs").first
    assert_equal "Re-solve adjacencies before export", repair.fetch("label")
    assert_equal true, repair.fetch("checked")
    assert_equal "ph_composer.zones.solve_adjacency", repair.fetch("action")
    assert_equal [{ "zone_id" => "zon_#{'A' * 12}", "zone_path" => [100] }], repair.dig("params", "zones")
    assert_nil PhComposer::Zones::Faces::FACE_STORE.read(group.entities.to_a.first)
    assert_empty @model.operations
  end

  def test_normal_preflight_never_activates_a_synthetic_or_unavailable_construction
    group = seed_zone
    face = group.entities.to_a.first
    record = { "id" => "fac_#{'A' * 12}", "schema_version" => 1, "face_type" => "Wall",
               "boundary_condition" => "Outdoors", "user_data" => {}, "extension_data" => {} }
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    first = API.export_preflight(:context => @context)
    assert_equal "construction.missing", beside_spaces(first).first.fetch("code")
    PhComposer::Zones::Faces::FACE_STORE.write(face, record.merge("assembly_id" => "asm_#{'A' * 12}"))
    second = API.export_preflight(:context => @context)
    assert_equal "construction.dangling", beside_spaces(second).first.fetch("code")
    assert beside_spaces(second).all? { |finding| finding.fetch("blocks_export") }
    assert_empty @model.operations
  end

  def test_preflight_values_are_detached_and_copied_zone_identities_are_blocking
    group = seed_zone
    duplicate = Sketchup::Group.new(200, Sketchup::Entities.new([]))
    @model.entities << duplicate
    PhComposer::Zones::ZONE_STORE.write(duplicate, PhComposer::Zones::ZONE_STORE.read(group))
    first = API.export_preflight(:context => @context)
    ambiguous = first.dig("value", "findings").select { |finding| finding["code"] == "target.ambiguous" }
    assert_equal 2, ambiguous.length
    first.dig("value", "repairs", 0, "params", "zones", 0)["zone_path"] << 999
    second = API.export_preflight(:context => @context)
    assert_equal [100], second.dig("value", "repairs", 0, "params", "zones", 0, "zone_path")
  end

  def test_missing_type_and_attached_zone_states_remain_distinct
    face = seed_zone.entities.to_a.first
    record = { "id" => "fac_#{'A' * 12}", "schema_version" => 1,
               "boundary_condition" => "AttachedZone", "user_data" => {}, "extension_data" => {} }
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    codes = preflight_codes
    assert_includes codes, "face.type_missing"
    assert_includes codes, "attached_zone.absent"
    record["attached_zone_id"] = "atz_#{'A' * 12}"
    PhComposer::Zones::Faces::FACE_STORE.write(face, record)
    assert_includes preflight_codes, "attached_zone.dangling"
    kind = PhComposer::Zones::Faces::AttachedZone::RECORD_KIND
    attached = { "id" => record.fetch("attached_zone_id"), "schema_version" => 1, "name" => "Garage",
                 "kind" => "garage", "temperature_reduction_factor" => 2.0 }
    kind.store.write(@model, attached)
    assert_includes preflight_codes, "attached_zone.invalid"
    kind.store.write(@model, attached.merge("schema_version" => 2))
    assert_includes preflight_codes, "attached_zone.unavailable"
    kind.store.write(@model, attached.merge("temperature_reduction_factor" => 0.95))
    refute preflight_codes.any? { |code| code.start_with?("attached_zone.") }
    assert_empty @model.operations
  end

  def test_unassigned_boundary_is_an_omission_without_a_construction_requirement
    face = seed_zone.entities.to_a.first
    PhComposer::Zones::Faces::FACE_STORE.write(face, {
      "id" => "fac_#{'A' * 12}", "schema_version" => 1, "face_type" => "Wall",
      "user_data" => {}, "extension_data" => {}
    })
    findings = beside_spaces(API.export_preflight(:context => @context))
    assert_equal ["face.boundary_unassigned"], findings.map { |finding| finding.fetch("code") }
    refute findings.first.fetch("blocks_export")
    assert_empty @model.operations
  end

  def test_aggregate_export_preflight_shares_snapshot_reads_across_contributors
    seed_zone
    spaces_calls = 0
    zones_calls = 0
    original_spaces = PhComposer::Spaces::Reads.method(:all)
    original_zones = PhComposer::Zones.method(:all)
    api_outcome = nil
    task_findings = nil
    PhComposer::Spaces::Reads.stub(:all, lambda { |request|
      spaces_calls += 1
      original_spaces.call(request)
    }) do
      PhComposer::Zones.stub(:all, lambda { |request|
        zones_calls += 1
        original_zones.call(request)
      }) do
        api_outcome = API.export_preflight(:context => @context)
        assert_equal 1, spaces_calls
        assert_equal 1, zones_calls
        task_findings = PhComposer::Export.preflight_findings(@session)
        assert_equal 2, spaces_calls
        assert_equal 2, zones_calls
      end
    end
    assert_equal "completed", api_outcome.fetch("status")
    assert_equal api_outcome.dig("value", "findings").map { |row| row.except("owner") }, task_findings
  end

  # A Zone record that is not valid JSON, and one that parses and fails its schema.
  BAD_ZONES = { "record.unreadable" => "{", "validation.failed" => '{"id":1}' }.freeze
  # The sections whose preflight reads the Zones, each of which the export would stop in or leave wrong.
  ZONE_READERS = %w[ph_composer.certification.export.segments ph_composer.foundation_interface.export.interfaces
                    ph_composer.mechanical.export.ventilation ph_composer.programs.export.rooms
                    ph_composer.shading.export.shades ph_composer.spaces.export.spaces
                    ph_composer.thermal_bridges.export.thermal_bridges ph_composer.windows.export.apertures
                    ph_composer.zones.export.zones ph_composer.zones.faces.export.faces].freeze

  def test_a_zone_that_cannot_be_read_blocks_in_every_section_that_reads_it_and_hides_no_other_finding
    zone = seed_zone
    BAD_ZONES.each do |code, text|
      zone.set_attribute("ph_composer.zone", "record", text)
      outcome = API.export_preflight(:context => @context)
      assert_equal "completed", outcome.fetch("status"), code
      blocking, others = outcome.dig("value", "findings").partition { |row| row.fetch("blocks_export") }
      assert_equal ZONE_READERS, blocking.map { |row| row.fetch("section") }.sort
      assert_equal [code], blocking.map { |row| row.fetch("code") }.uniq
      assert_equal 1, blocking.map { |row| row.fetch("message") }.uniq.length
      assert_equal ["climate.missing"], others.map { |row| row.fetch("code") }
      assert_empty PhComposer::JsonSchema.validate(outcome.fetch("value"), PhComposer::Export::PREFLIGHT_RESULT)
      compact = API.export_preflight(:context => @context, :compact => true)
      assert_equal ["completed", false], [compact.fetch("status"), compact.dig("value", "ready")]
      assert_equal ZONE_READERS.length, compact.dig("value", "totals", "blocking")
    end
    assert_empty @model.operations
  end

  # Asked alone, a contributor may refuse, but only with a code its declaration names: the audit in the test
  # helper fails this test on any other.
  def test_each_contributor_alone_answers_a_bad_zone_as_a_finding_or_a_declared_refusal
    zone = seed_zone
    BAD_ZONES.each do |code, text|
      zone.set_attribute("ph_composer.zone", "record", text)
      contributors.each do |name|
        outcome = API.query(:context => @context, :name => name)
        assert_includes ["ok", code], outcome.fetch("code"), name
      end
    end
  end

  def test_a_refusal_a_contributor_does_not_declare_still_ends_the_preflight
    refusal = ->(_request) { raise PhComposer::CodedError.new("geometry.invalid", "A Face is invalid.") }
    outcome = PhComposer::Certification::Preflight.stub(:call, refusal) do
      API.export_preflight(:context => @context)
    end
    assert_equal %w[refused geometry.invalid], outcome.values_at("status", "code")
    assert_equal ["ph_composer.certification.export_preflight refused with geometry.invalid"], @undeclared_refusals
    @undeclared_refusals.clear
  end

  # An outside contributor's session refusal is about the Model session, not its section, so declaring it does not
  # make it a finding; its other declared refusals are rows as the built-in ones are.
  def test_an_outside_contributors_declared_refusal_is_a_finding_unless_it_is_about_the_session
    codes = %w[geometry.invalid session.closed session.changed session.inactive]
    code = nil
    outside_contributor(:refuses => codes) { raise PhComposer::CodedError.new(code, "The probe refuses.") }
    outcomes = codes.map do |name|
      code = name
      API.export_preflight(:context => @context)
    end
    listed, *ended = outcomes
    assert_equal "completed", listed.fetch("status")
    assert_includes listed.dig("value", "findings"),
                    { "code" => "geometry.invalid", "section" => "outside.probe.export", "object_id" => nil,
                      "message" => "The probe refuses.", "blocks_export" => true }
    assert_equal(codes.drop(1).map { |name| ["refused", name] }, ended.map { |row| row.values_at("status", "code") })
  end

  def test_a_contributor_answering_outside_the_preflight_shape_fails_the_preflight
    answer = nil
    outside_contributor(:result => { "type" => %w[boolean null] }) { answer }
    [false, nil].each do |value|
      answer = value
      assert_equal %w[failed operation.failed],
                   API.export_preflight(:context => @context).values_at("status", "code"), value.inspect
    end
  end

  private

  # Registers a feature outside PH-Composer whose section's preflight answers what the block does.
  def outside_contributor(refuses: [], result: PhComposer::Export::PREFLIGHT_RESULT, &handler)
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        scope = registry.feature("outside.probe", :contract_version => 1)
        scope.query("outside.probe.preflight", :description => "Probe checks.", :refuses => refuses,
                                               :params => { "type" => "object" }, :result => result,
                                               :examples => [{}]) { |_request| handler.call }
        scope.export_contributor("outside.probe.export", :section_version => 1,
                                                         :preflight => "outside.probe.preflight") { [] }
      end
    end
    PhComposer::Registry.install([feature])
  end

  def contributors
    PhComposer::Registry.current.export_contributors.values.filter_map(&:preflight)
  end

  def preflight_codes
    API.export_preflight(:context => @context).dig("value", "findings").map { |finding| finding.fetch("code") }
  end

  def seed_zone
    group = Sketchup::Group.new(100, Sketchup::Entities.new([Sketchup::Face.new(101)]))
    @model.entities << group
    write_managed_zone(group, :id => "zon_#{'A' * 12}", :name => "Fixture", :building_segment => "Main")
    group
  end
end
