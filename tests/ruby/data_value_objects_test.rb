# frozen_string_literal: true

require_relative "../test_helper"

# Pilot boundary value objects use Ruby 3.2 Data.define: frozen by default, strict keyword arguments,
# derived copies via #with, and explicit optional defaults where callers omit them.
class DataValueObjectsTest < PhComposerTestCase
  R = PhComposer::Records

  def test_pilot_classes_are_data_subclasses_and_frozen
    model = Sketchup::Model.new
    samples = [
      R::Field.new(:key => "name", :schema => { "type" => "string" }),
      R::Reference.new(:key => "zone_id", :target_kind => "ph_composer.zones.zone", :cardinality => "one"),
      R::Part.new(:label => "Layer", :path => "layers[]"),
      R::ChangeSet::Write.new(:kind => "k", :id => "id_1", :before => nil, :after => { "id" => "id_1" }),
      R::ReferenceEntry.new(:kind => "k", :key => [1], :record => { "id" => "id_1" }),
      R::ReferenceRemoval.new(:kind => "k", :key => [1], :before => { "id" => "id_1" }),
      R::LocatedEntity.new(:kind => "k", :reference => [1], :entity => model, :entities => model.entities,
                           :transform => Geom::Transformation.new, :parent_path => []),
      PhComposer::Operations::Contributions::Snapshot.new(:writes => [], :steps => [], :descriptors => [],
                                                          :findings => []),
      PhComposer::OccurrencePath::Resolved.new(:path => [], :instances => [], :entities => model.entities,
                                               :transform => Geom::Transformation.new, :locked => false,
                                               :hidden => false, :shared => false),
      PhComposer::Registry::Snapshot.new(:hashes => {}, :arrays => {}, :toolbar_items => []),
      PhComposer::Registry::Prepared.new(:dictionaries => [], :owners => {})
    ]

    samples.each do |value|
      assert_kind_of Data, value, value.class.name
      assert_predicate value, :frozen?, value.class.name
    end
  end

  def test_data_value_objects_reject_missing_and_unknown_keywords
    assert_raises(ArgumentError) { R::Field.new(:key => "name") }
    assert_raises(ArgumentError) { R::Field.new(:key => "name", :schema => {}, :typo => true) }
    assert_raises(ArgumentError) { R::Reference.new(:key => "zone_id", :target_kind => "k") }
    assert_raises(ArgumentError) { R::Part.new(:label => "Layer") }
    assert_raises(ArgumentError) { R::ChangeSet::Write.new(:kind => "k", :id => "1", :before => nil) }
    assert_raises(ArgumentError) { R::ReferenceEntry.new(:kind => "k", :key => [1]) }
    assert_raises(ArgumentError) { R::ReferenceRemoval.new(:kind => "k", :key => [1]) }
    assert_raises(ArgumentError) { R::LocatedEntity.new(:kind => "k", :reference => [1]) }
    assert_raises(ArgumentError) { PhComposer::Operations::Contributions::Snapshot.new(:writes => []) }
    assert_raises(ArgumentError) { PhComposer::OccurrencePath::Resolved.new(:path => []) }
    assert_raises(ArgumentError) { PhComposer::Registry::Snapshot.new(:hashes => {}) }
    assert_raises(ArgumentError) { PhComposer::Registry::Prepared.new(:dictionaries => []) }
  end

  def test_data_value_objects_are_immutable_and_support_with_and_value_equality
    field = R::Field.new(:key => "name", :schema => { "type" => "string" })
    assert_equal false, field.required
    assert_raises(NoMethodError) { field.required = true }

    required_field = field.with(:required => true)
    assert_equal true, required_field.required
    assert_equal false, field.required
    assert_equal required_field, R::Field.new(:key => "name", :schema => { "type" => "string" }, :required => true)

    reference = R::Reference.new(:key => "zone_id", :target_kind => "k", :cardinality => "one")
    assert_equal false, reference.required

    entry = R::ReferenceEntry.new(:kind => "k", :key => [1], :record => { "id" => "r1" })
    assert_nil entry.version_id
    assert_nil entry.version_name
    assert_nil entry.opaque
  end

  def test_change_set_restage_replaces_write_via_with_without_mutating_prior_write
    changes = R::ChangeSet.new
    changes.put("k", :before => nil, :after => { "id" => "id_1", "name" => "First" })
    original = changes.find("k", "id_1")
    changes.restage("k", "id_1", :after => { "id" => "id_1", "name" => "Second" })
    updated = changes.find("k", "id_1")

    assert_equal "First", original.after.fetch("name")
    assert_equal "Second", updated.after.fetch("name")
    assert_nil updated.before
  end
end
