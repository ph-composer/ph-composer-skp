# frozen_string_literal: true

require_relative "../test_helper"

# A stored record that is valid JSON but not an object is as unreadable as text that is not JSON: the store
# refuses it, so no read meets an Array, a number or a `null` where it expects a record.
class EntityRecordNotObjectTest < PhComposerTestCase
  API = PhComposer::API
  ZONES = PhComposer::Zones
  NOT_OBJECTS = ["[]", "[1]", "123", "\"text\"", "true", "false", "null"].freeze
  # The Zone and Face the Zones queries' declared examples name.
  ZONE_ID = "zon_Ab12Cd34Ef56"
  ZONE_PID = 1201
  FACE_PID = 1202

  def setup
    super
    @model = Sketchup.active_model
    session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => session.id, :capabilities => ["read"])
    @zone = Sketchup::Group.new(ZONE_PID, Sketchup::Entities.new([Sketchup::Face.new(FACE_PID)]))
    @model.entities << @zone
    write_managed_zone(@zone, :id => ZONE_ID, :name => "Fixture", :building_segment => "Main")
  end

  def test_the_store_refuses_every_stored_value_that_is_not_an_object
    store = PhComposer::Records::EntityStore.new("ph_composer.test_not_object")
    assert_nil store.read(@zone)
    NOT_OBJECTS.each do |text|
      @zone.set_attribute(store.dictionary, store.key, text)
      error = assert_raises(PhComposer::CodedError, text) { store.read(@zone) }
      assert_equal ["record.unreadable", "The ph_composer.test_not_object record is not a JSON object."],
                   [error.code, error.message]
    end
  end

  def test_every_read_answers_a_zone_record_that_is_not_an_object_as_one_that_is_not_json
    assert_reads_as_not_json(@zone, ZONES::ZONE_STORE)
  end

  def test_every_read_answers_a_face_record_that_is_not_an_object_as_one_that_is_not_json
    assert_reads_as_not_json(@zone.entities.to_a.first, ZONES::Faces::FACE_STORE)
  end

  def test_zone_and_face_validation_refuse_a_value_that_is_not_an_object
    [[], [1], 123, "text", true, false, nil].each do |value|
      [ZONES::Schema, ZONES::Faces::Schema].each do |schema|
        error = assert_raises(PhComposer::CodedError, value.inspect) { schema.validate!(value) }
        assert_equal "validation.failed", error.code
        assert_match(/must be a JSON object/, error.message)
      end
    end
  end

  private

  def assert_reads_as_not_json(entity, store)
    entity.set_attribute(store.dictionary, store.key, "{")
    expected = codes
    assert_includes expected.values, "record.unreadable"
    refute_includes expected.values, "operation.failed"
    NOT_OBJECTS.each do |text|
      entity.set_attribute(store.dictionary, store.key, text)
      assert_equal expected, codes, text
    end
  end

  # Every query's code by name: the Zones queries with their declared example, any other that needs no parameters.
  def codes
    PhComposer::Registry.current.queries.filter_map { |name, query|
      zones = name.start_with?("#{ZONES::FEATURE_ID}.")
      next unless zones || Array((query.params || {})["required"]).empty?

      params = zones ? query.examples.first : {}
      [name, API.query(:context => @context, :name => name, :params => params).fetch("code")]
    }.to_h
  end
end
