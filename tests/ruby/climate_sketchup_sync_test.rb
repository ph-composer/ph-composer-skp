# frozen_string_literal: true

require_relative "../test_helper"

# Apply Site to SketchUp: pure angle conversion, preview/apply contract, self-restoring Undo/Redo for
# ShadowInfo alongside GeoReference, no-op handling, unrelated Undo isolation, and rollback on failure.
class ClimateSketchupSyncTest < PhComposerTestCase
  TEMPLATE_SHADOW = {
    "Latitude" => 40.018309,
    "Longitude" => -105.242139,
    "NorthAngle" => 0.0,
    "TZOffset" => -7.0,
    "City" => "Boulder (CO)",
    "Country" => "USA"
  }.freeze

  TEMPLATE_GEOREF = {
    "Latitude" => 40.018309,
    "Longitude" => -105.242139,
    "UsesGeoReferencing" => false,
    "LocationSource" => "Manual",
    "GeoReferenceNorthAngle" => 0.1557307335588798,
    "ModelTranslationX" => -18_871_519.616960514,
    "ModelTranslationY" => -174_402_260.58333763
  }.freeze

  NYC_SITE = {
    "latitude_deg" => 40.7128,
    "longitude_deg" => -74.006,
    "elevation_m" => 10.0,
    "climate_zone" => 14,
    "hours_from_utc" => -5
  }.freeze

  BOSTON_SITE = {
    "latitude_deg" => 42.3601,
    "longitude_deg" => -71.0589,
    "elevation_m" => 6.0,
    "climate_zone" => 15,
    "hours_from_utc" => -5
  }.freeze

  def setup
    super
    PhComposer.compose unless PhComposer::Registry.installed?("ph_composer.climate")
    @model = Sketchup.active_model
    seed_template
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_angle_conversion_matches_measured_sketchup_clockwise_convention
    pure = PhComposer::Climate::SketchupSyncPure

    assert_equal 0.0, pure.true_north_to_shadow_north(0)
    assert_equal 330.0, pure.true_north_to_shadow_north(30)
    assert_equal 30.0, pure.true_north_to_shadow_north(-30)
    assert_equal 180.0, pure.true_north_to_shadow_north(180)
    assert_equal 180.0, pure.true_north_to_shadow_north(-180)

    assert_equal 0.0, pure.shadow_north_to_true_north(0.0)
    assert_equal 30.0, pure.shadow_north_to_true_north(330.00000000000006)
    assert_equal(-30.0, pure.shadow_north_to_true_north(30.000000000000004))
    assert_equal 180.0, pure.shadow_north_to_true_north(180.0)
    assert_nil pure.shadow_north_to_true_north(nil)
    assert_nil pure.shadow_north_to_true_north(Float::NAN)
  end

  def test_preview_and_apply_refuse_when_site_is_not_set
    preview = query_preview
    assert_equal "refused", preview.fetch("status")
    assert_equal "climate.site_not_set", preview.fetch("code")

    applied = invoke_apply
    assert_equal "refused", applied.fetch("status")
    assert_equal "climate.site_not_set", applied.fetch("code")
    assert_equal "none", applied.fetch("effect")
    assert_equal TEMPLATE_SHADOW["Latitude"], @model.shadow_info["Latitude"]
    assert_equal false, @model.georeferenced?
  end

  def test_preview_reports_current_and_proposed_without_writing
    set_site(NYC_SITE)
    set_true_north(30)
    revision = @session.revision

    outcome = query_preview
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    value = outcome.fetch("value")
    assert_equal true, value.fetch("changed")
    assert_equal false, value.fetch("current").fetch("geolocated")
    assert_equal 40.018309, value.fetch("current").fetch("latitude_deg")
    assert_equal 0.0, value.fetch("current").fetch("true_north_deg")
    assert_equal 30.0, value.fetch("proposed").fetch("true_north_deg")
    assert_equal 330.0, value.fetch("proposed").fetch("shadow_north_angle_deg")
    assert_equal(-5.0, value.fetch("proposed").fetch("hours_from_utc"))
    assert_equal true, value.fetch("proposed").fetch("tz_offset_written")
    assert_equal revision, @session.revision
    assert_equal TEMPLATE_SHADOW["Latitude"], @model.shadow_info["Latitude"]
  end

  def test_preview_and_apply_leave_tz_offset_unchanged_when_hours_from_utc_is_null
    set_site(NYC_SITE.merge("hours_from_utc" => nil))
    preview = query_preview.fetch("value")
    assert_equal false, preview.fetch("proposed").fetch("tz_offset_written")
    assert_equal(-7.0, preview.fetch("proposed").fetch("hours_from_utc"))

    outcome = invoke_apply
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal(-7.0, @model.shadow_info["TZOffset"])
    assert_equal 40.7128, @model.shadow_info["Latitude"]
  end

  def test_apply_writes_shadow_and_georeference_preserving_untouched_keys_and_noop_second_apply
    set_site(NYC_SITE)
    set_true_north(30)
    ops_before = @model.operations.length

    outcome = invoke_apply
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal "committed", outcome.fetch("effect")
    assert_equal ops_before + 1, @model.operations.length
    assert_equal "Apply Site to SketchUp", @model.operations.last.first

    assert_equal 40.7128, @model.shadow_info["Latitude"]
    assert_equal(-74.006, @model.shadow_info["Longitude"])
    assert_equal 330.0, @model.shadow_info["NorthAngle"]
    assert_equal(-5.0, @model.shadow_info["TZOffset"])
    assert_equal "Boulder (CO)", @model.shadow_info["City"]
    assert_equal "USA", @model.shadow_info["Country"]

    georef = @model.attribute_dictionary("GeoReference", false)
    assert_equal 40.7128, georef["Latitude"]
    assert_equal(-74.006, georef["Longitude"])
    assert_equal true, georef["UsesGeoReferencing"]
    assert_equal "Manual", georef["LocationSource"]
    assert_equal TEMPLATE_GEOREF["GeoReferenceNorthAngle"], georef["GeoReferenceNorthAngle"]
    assert_equal TEMPLATE_GEOREF["ModelTranslationX"], georef["ModelTranslationX"]
    assert_equal TEMPLATE_GEOREF["ModelTranslationY"], georef["ModelTranslationY"]
    assert_equal true, @model.georeferenced?

    again = invoke_apply
    assert_equal "completed", again.fetch("status"), again.inspect
    assert_equal "none", again.fetch("effect")
    assert_equal "Nothing to change.", again.fetch("message")
    assert_equal false, again.fetch("value").fetch("changed")
    assert_equal ops_before + 1, @model.operations.length
  end

  def test_undo_and_redo_restore_shadow_info_across_multiple_applies
    set_site(NYC_SITE)
    set_true_north(30)
    assert_equal "committed", invoke_apply.fetch("effect")

    set_site(BOSTON_SITE, :expected => NYC_SITE)
    set_true_north(-15, :expected => 30)
    assert_equal "committed", invoke_apply.fetch("effect")
    assert_shadow(42.3601, -71.0589, 15.0, -5.0)
    assert_equal true, @model.georeferenced?

    # Undo Apply 2 -> back to NYC / 330.0
    Sketchup.undo
    assert_shadow(40.7128, -74.006, 330.0, -5.0)
    assert_equal 40.7128, @model.get_attribute("GeoReference", "Latitude")
    assert_equal true, @model.georeferenced?

    # Undo True North (-15 -> 30) and Boston Site update (unrelated to SketchUp sync)
    Sketchup.undo
    Sketchup.undo
    assert_shadow(40.7128, -74.006, 330.0, -5.0)

    # Undo Apply 1 -> back to Boulder template / 0.0 / -7.0
    Sketchup.undo
    assert_shadow(40.018309, -105.242139, 0.0, -7.0)
    assert_equal false, @model.georeferenced?

    # Redo Apply 1 -> NYC / 330.0 / -5.0
    Sketchup.redo
    assert_shadow(40.7128, -74.006, 330.0, -5.0)
    assert_equal true, @model.georeferenced?

    # Redo Boston Site + True North (unrelated)
    Sketchup.redo
    Sketchup.redo
    assert_shadow(40.7128, -74.006, 330.0, -5.0)

    # Redo Apply 2 -> Boston / 15.0 / -5.0
    Sketchup.redo
    assert_shadow(42.3601, -71.0589, 15.0, -5.0)
    assert_equal 42.3601, @model.get_attribute("GeoReference", "Latitude")
    assert_equal true, @model.georeferenced?
  end

  def test_unrelated_undo_and_fresh_session_do_not_overwrite_shadow_info
    set_site(NYC_SITE)
    assert_equal "committed", invoke_apply.fetch("effect")

    # Simulate user changing ShadowInfo directly afterwards, then undoing an unrelated attribute write.
    @model.shadow_info["NorthAngle"] = 45.0
    @model.start_operation("Unrelated Edit", true)
    @model.set_attribute("ph_composer.other", "x", 1)
    @model.commit_operation
    Sketchup.undo
    assert_equal 45.0, @model.shadow_info["NorthAngle"]

    # Simulate a fresh session over the saved Model: history_changed with unchanged token is a no-op.
    fresh = PhComposer::Climate::SketchupSyncHost::SessionState.new(@session)
    fresh.history_changed(:undo)
    assert_equal 45.0, @model.shadow_info["NorthAngle"]
  end

  def test_mid_write_shadow_error_rolls_back_shadow_and_georeference
    set_site(NYC_SITE)
    set_true_north(30)
    original_shadow = @model.shadow_info
    faulty = FaultingShadowInfo.new(original_shadow, :fail_on => "NorthAngle")
    @model.shadow_info = faulty

    outcome = invoke_apply
    assert_equal "failed", outcome.fetch("status"), outcome.inspect
    assert_equal "rolled_back", outcome.fetch("effect")

    assert_shadow(40.018309, -105.242139, 0.0, -7.0)
    assert_equal false, @model.georeferenced?
    assert_equal TEMPLATE_GEOREF["Latitude"], @model.get_attribute("GeoReference", "Latitude")
    assert_nil @model.get_attribute(PhComposer::Climate::SketchupSyncHost::SYNC_DICT,
                                    PhComposer::Climate::SketchupSyncHost::SYNC_KEY)
  ensure
    @model.shadow_info = original_shadow if original_shadow
  end

  def test_failed_repeat_apply_preserves_manual_shadow_info_edit
    set_site(NYC_SITE)
    set_true_north(30)
    assert_equal "committed", invoke_apply.fetch("effect")

    # Manual ShadowInfo edit after a successful Apply, followed by a failing repeat Apply.
    @model.shadow_info["NorthAngle"] = 45.0
    set_site(BOSTON_SITE, :expected => NYC_SITE)
    original_shadow = @model.shadow_info
    @model.shadow_info = FaultingShadowInfo.new(original_shadow, :fail_on => "NorthAngle")

    outcome = invoke_apply
    assert_equal "failed", outcome.fetch("status"), outcome.inspect
    assert_equal "rolled_back", outcome.fetch("effect")
    assert_shadow(40.7128, -74.006, 45.0, -5.0)
    assert_equal 40.7128, @model.get_attribute("GeoReference", "Latitude")
  ensure
    @model.shadow_info = original_shadow if original_shadow
  end

  def test_commit_operation_returning_false_rolls_back_shadow_and_georeference
    set_site(NYC_SITE)
    set_true_north(30)
    @model.define_singleton_method(:commit_operation) { false }

    outcome = invoke_apply
    assert_equal "failed", outcome.fetch("status"), outcome.inspect
    assert_equal "rolled_back", outcome.fetch("effect")

    assert_shadow(40.018309, -105.242139, 0.0, -7.0)
    assert_equal false, @model.georeferenced?
    assert_equal TEMPLATE_GEOREF["Latitude"], @model.get_attribute("GeoReference", "Latitude")
    assert_nil @model.get_attribute(PhComposer::Climate::SketchupSyncHost::SYNC_DICT,
                                    PhComposer::Climate::SketchupSyncHost::SYNC_KEY)
  end

  def test_both_operations_are_registered_and_discoverable
    registry = PhComposer::Registry.current
    assert registry.queries.key?("ph_composer.climate.site.apply_to_sketchup_preview")
    assert registry.actions.key?("ph_composer.climate.site.apply_to_sketchup")

    described_preview = PhComposer::API.describe(:name => "ph_composer.climate.site.apply_to_sketchup_preview")
    described_apply = PhComposer::API.describe(:name => "ph_composer.climate.site.apply_to_sketchup")
    assert_equal "query", described_preview.fetch("kind")
    assert_equal "action", described_apply.fetch("kind")
  end

  private

  # Raises once on the first write to a given key so mid-write rollback can be verified.
  class FaultingShadowInfo < Hash
    def initialize(base, fail_on:)
      super()
      replace(base)
      @fail_on = fail_on
      @failed = false
    end

    def []=(key, value)
      if key == @fail_on && !@failed
        @failed = true
        raise RuntimeError, "Simulated ShadowInfo failure on #{key}"
      end
      super
    end
  end

  def seed_template
    @model.shadow_info = TEMPLATE_SHADOW.dup
    TEMPLATE_GEOREF.each { |key, value| @model.set_attribute("GeoReference", key, value) }
    @model.define_singleton_method(:georeferenced?) do
      get_attribute("GeoReference", "UsesGeoReferencing", false) == true
    end
  end

  def set_site(values, expected: PhComposer::Climate::Settings::SITE_DEFAULTS)
    @sequence += 1
    outcome = PhComposer::API.invoke(
      :context => @context,
      :name => "ph_composer.climate.site.update",
      :params => { "values" => values, "expected_values" => expected },
      :request => { "sequence" => @sequence, "expected_revision" => @session.revision }
    )
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
  end

  def set_true_north(angle, expected: 0)
    @sequence += 1
    outcome = PhComposer::API.invoke(
      :context => @context,
      :name => "ph_composer.climate.site.true_north.update",
      :params => { "true_north_deg" => angle, "expected_true_north_deg" => expected },
      :request => { "sequence" => @sequence, "expected_revision" => @session.revision }
    )
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
  end

  def query_preview
    PhComposer::API.query(:context => @context, :name => "ph_composer.climate.site.apply_to_sketchup_preview")
  end

  def invoke_apply
    @sequence += 1
    PhComposer::API.invoke(
      :context => @context,
      :name => "ph_composer.climate.site.apply_to_sketchup",
      :params => {},
      :request => { "sequence" => @sequence, "expected_revision" => @session.revision }
    )
  end

  def assert_shadow(lat, lon, north, tz)
    assert_in_delta lat, @model.shadow_info["Latitude"], 1e-6
    assert_in_delta lon, @model.shadow_info["Longitude"], 1e-6
    assert_in_delta north, @model.shadow_info["NorthAngle"], 1e-6
    assert_in_delta tz, @model.shadow_info["TZOffset"], 1e-6
  end
end
