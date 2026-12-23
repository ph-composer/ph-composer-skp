# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/assembly_assignment_fixtures"
require "minitest/mock"

class AssemblyAssignmentRegistrationTest < PhComposerTestCase
  include AssemblyAssignmentFixtures

  def test_zones_requires_and_composes_real_assemblies
    PhComposer::Registry.reset
    error = assert_raises(PhComposer::RegistrationError) { PhComposer::Registry.install([PhComposer::Zones]) }
    assert_includes error.diagnostics.map(&:code), "registration.missing_dependency"
    PhComposer::Registry.install(PhComposer::FOUNDATION_FEATURES +
                                 [PhComposer::Assemblies, PhComposer::BuildingVersions, PhComposer::Zones])
    registry = PhComposer::Registry.current
    assert_equal ["ph_composer.assemblies", PhComposer::BuildingVersions::FEATURE_ID],
                 registry.features.fetch("ph_composer.zones").requires
    target = registry.reference_targets.fetch(PhComposer::Zones::Faces::REFERENCE_KIND)
    assert_includes target.descriptor.references.map { |row| row.target_kind },
                    "ph_composer.assemblies.assembly"
    names = ["#{FACE_PREFIX}.assign_assembly", "#{FACE_PREFIX}.assembly_usage", "#{FACE_PREFIX}.assembly_choices"]
    names.each do |name|
      description = API.describe(:name => name)
      assert_equal false, description.fetch("params").fetch("additionalProperties")
      assert_equal false, description.fetch("result").fetch("additionalProperties")
      refute_empty description.fetch("examples")
      description.fetch("examples").each do |example|
        assert_empty PhComposer::JsonSchema.validate(example, description.fetch("params"))
      end
    end
  end

  def test_full_read_queries_catalog_once_and_reuses_one_zone_face_walk
    assignment_setup
    assignment_zone(100, 3)
    id = assignment_assembly("One read")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, id))
    # Counted where a feature asks for another's query, below the registry, whose published
    # declarations cannot be swapped.
    original = PhComposer::HandlerRequest.instance_method(:query)
    queries = 0
    PhComposer::HandlerRequest.define_method(:query) do |name, params = {}|
      queries += 1 if name == "#{ASSEMBLY_PREFIX}.all"
      original.bind(self).call(name, params)
    end
    occurrence = PhComposer::Zones::Occurrences
    old_zones = occurrence.method(:scan_zones)
    old_faces = occurrence.method(:scan_faces)
    scans = { :zones => 0, :faces => 0 }
    occurrence.define_singleton_method(:scan_zones) do |model|
      scans[:zones] += 1
      old_zones.call(model)
    end
    occurrence.define_singleton_method(:scan_faces) do |zone|
      scans[:faces] += 1
      old_faces.call(zone)
    end
    read = assignment_query("#{FACE_PREFIX}.all")
    assert_equal 1, queries
    assert_equal({ :zones => 1, :faces => 1 }, scans)
    assert_equal 3, read.fetch("assembly_usage").first.fetch("face_count")
  ensure
    PhComposer::HandlerRequest.define_method(:query, original) if original
    occurrence.define_singleton_method(:scan_zones, old_zones) if old_zones
    occurrence.define_singleton_method(:scan_faces, old_faces) if old_faces
  end

  def test_panel_selection_and_choices_are_separate_snapshot_reads
    assignment_setup
    id = assignment_assembly("Panel choice")
    sections = PhComposer::Snapshot.build(@context).fetch("sections")
    assert_equal "selection.invalid", sections.fetch("#{FACE_PREFIX}.selected").fetch("code")
    choices = sections.fetch("#{FACE_PREFIX}.assemblies")
    assert_equal "ok", choices.fetch("code")
    assert_equal id, choices.fetch("value").fetch("assemblies").first.fetch("id")
    assert_equal "ok", sections.fetch("#{FACE_PREFIX}.faces").fetch("code")
  end

  def test_assigned_faces_share_the_panel_inventory_and_keep_the_public_rows
    assignment_setup
    assignment_zone(100, 3)
    id = assignment_assembly("Floor assembly", "type" => "Floor")
    rows = assignment_faces
    assignment_classify(rows, "face_type" => { "mode" => "set", "value" => "Wall" })
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, id))
    expected = assignment_query("#{FACE_PREFIX}.all")
    assert_equal %w[resolved resolved resolved], expected.fetch("faces").map { |row| row.fetch("assembly_state") }
    assert_equal ["face.assembly_type_mismatch"], expected.fetch("faces").first.fetch("findings").map { |row|
      row.fetch("code")
    }
    assert_equal expected.fetch("faces"), assignment_query("#{FACE_PREFIX}.list").fetch("faces")

    areas = PhComposer::Windows::Units::Areas
    expected_areas = assignment_query(areas::QUERY)
    faces = PhComposer::Zones::Faces
    read = faces.method(:all)
    runs = 0
    counted = lambda do |request|
      runs += 1
      read.call(request)
    end
    sections = faces.stub(:all, counted) { PhComposer::Snapshot.build(@context).fetch("sections") }
    assert_equal expected, sections.dig("#{FACE_PREFIX}.faces", "value")
    assert_equal expected, sections.dig("#{FACE_PREFIX}.usage", "value")
    assert_includes PhComposer::API.discover.fetch("snapshot_sections"), "#{FACE_PREFIX}.usage"
    presentation = PhComposer::PanelPresentation.new(@session, 1)
    assert_equal "#{FACE_PREFIX}.faces", presentation.header.dig("section_aliases", "#{FACE_PREFIX}.usage")
    refute_includes presentation.sections.map(&:name), "#{FACE_PREFIX}.usage"
    assert_equal expected_areas, sections.dig(areas::SECTION, "value")
    assert_equal 1, runs
  end

  def test_paint_preset_can_clear_other_palette_fields_without_a_model_write
    assignment_setup
    id = assignment_assembly("Paint preset")
    name = "#{FACE_PREFIX}.choose"
    API.view(:context => @context, :name => name, :params => { "field" => "face_type", "value" => "RoofCeiling" })
    API.view(:context => @context, :name => name, :params => { "field" => "boundary_condition", "value" => "Ground" })
    result = API.view(:context => @context, :name => name,
                      :params => { "field" => "assembly_id", "value" => id, "reset" => true })
    assert_equal "ok", result.fetch("code")
    assert_equal({ "assembly_id" => id }, result.fetch("value").fetch("palette"))
    assert_equal true, result.fetch("value").fetch("active")
    # Only creating the fixture definition above opened a native Model operation.
    assert_equal 1, Sketchup.active_model.operations.length
  end
end
