# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/test_feature"

class ExportCollectionSlicesTest < PhComposerTestCase
  def test_a_slice_bounds_entities_and_resumes_without_duplicates
    model = Sketchup.active_model
    (1..205).each { |id| model.entities << Sketchup::Face.new(id) }
    cursor = PhComposer::Export::GeometrySnapshot::Cursor.new(model)

    cursor.advance(:limit => 100, :budget_seconds => 10)
    assert_equal 100, cursor.count
    refute cursor.done?
    cursor.advance(:limit => 100, :budget_seconds => 10)
    assert_equal 200, cursor.count
    cursor.advance(:limit => 100, :budget_seconds => 10)
    assert cursor.done?
    assert_equal (1..205).map { |id| [id] }, cursor.entries.map(&:path)
  end

  # A partial snapshot holds each kept container and everything inside it as the whole one does, with the same
  # paths and transforms, and reads no Face, Edge or definition outside them: here an Edge the whole walk refuses,
  # and an outside component's definition.
  def test_a_partial_snapshot_holds_the_kept_containers_as_the_whole_one_does
    model = Sketchup.active_model
    kept = { "ph_composer.kept" => { "value" => 1 } }
    inner = Sketchup::Group.new(13, Sketchup::Entities.new([Sketchup::Face.new(14)]))
    window = Sketchup::ComponentInstance.new(15, definition("Window", Sketchup::Face.new(16)))
    zone = Sketchup::Group.new(12, Sketchup::Entities.new([Sketchup::Face.new(17), inner, window]), kept,
                               :transformation => Geom::Transformation.translation([1, 0, 0]))
    storey = Sketchup::Group.new(11, Sketchup::Entities.new([zone, Sketchup::Face.new(18)]),
                                 :transformation => Geom::Transformation.translation([0, 2, 0]))
    underlay = Sketchup::ComponentInstance.new(20, definition("CAD", Sketchup::Face.new(21)))
    model.entities << Sketchup::Face.new(10) << storey << underlay
    whole = PhComposer::Export::GeometrySnapshot.capture(model, :revision => 1)
    edge = Sketchup::Edge.new(30, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    model.entities << Sketchup::Group.new(31, Sketchup::Entities.new([edge]),
                                          :transformation => Geom::Transformation.scaling(0, 1, 1))
    read = []
    facts = PhComposer::Export::GeometrySnapshot.method(:definition_facts)
    keep = ->(dictionaries) { dictionaries.key?("ph_composer.kept") }
    partial = PhComposer::Export::GeometrySnapshot.stub(:definition_facts, lambda { |definition, &block|
      read << definition.name
      facts.call(definition, &block)
    }) { PhComposer::Export::GeometrySnapshot.capture(model, :revision => 1, :keep => keep) }

    expected = whole.entries.select { |entry| entry.path[0, 2] == [11, 12] }
    assert_equal [[11, 12], [11, 12, 17], [11, 12, 13], [11, 12, 13, 14], [11, 12, 15], [11, 12, 15, 16]],
                 partial.entries.map(&:path)
    assert_equal expected.map(&:to_h), partial.entries.map(&:to_h)
    assert_equal ["Window"], read
    assert_equal partial.entries, whole.part(keep).entries, "a whole snapshot's part is the partial snapshot"
  end

  def test_incremental_collection_matches_the_existing_shared_contract
    model = Sketchup.active_model
    PhComposer::Registry.install([TestFeature])
    expected = PhComposer::Export::Collection.build(model, :run_id => "same-run")
    builder = PhComposer::Export::Collection::Builder.new(model, :run_id => "same-run")
    40.times { break if builder.advance }

    assert_equal expected.document, builder.extraction.document
    assert_equal expected.findings, builder.extraction.findings
  end

  def test_content_generation_counts_mutations_but_not_navigation_selection_or_save
    model = Sketchup.active_model
    session = PhComposer::Sessions.for(model)
    model.active_path = []
    model.selection.add(Sketchup::Face.new(999))
    session.host_event(:pre_save)
    session.host_event(:post_save)
    assert_equal 1, session.export_generation

    session.mutate do
      PhComposer::ModelOperation.perform(model, "Change") { model.set_attribute("test", "value", 1) }
      true
    end
    assert_equal 2, session.export_generation
    model.undo
    model.redo
    assert_equal 4, session.export_generation
    model.start_operation("External")
    model.set_attribute("test", "value", 2)
    model.commit_operation
    assert_equal 5, session.export_generation
  end

  private

  def definition(name, *entities)
    Sketchup::ComponentDefinition.new(Sketchup::Entities.new(entities), :name => name)
  end
end
