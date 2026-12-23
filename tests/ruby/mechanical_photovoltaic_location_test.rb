# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/zone_options"

# A photovoltaic Array's location, on-site method and off-site kind (context/CONTRACTS.md, "Mechanical equipment"),
# and the program checks that read its Building Segment's Phius program and category. Zone A is in Building Segment
# Main and Zone B in Annex; each Segment starts residential on Phius 2021 CORE, the default. Every write goes through
# the public actions but one, which stores an Array as PV-01 wrote it.
class MechanicalPhotovoltaicLocationTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  M = PhComposer::Mechanical
  X = M::PhotovoltaicExport
  ARRAYS = "ph_composer.mechanical.photovoltaics"
  CERTIFICATION = PhComposer::Certification::Segment::NAMESPACE
  METHOD = "mechanical.pv_utilization_method"
  OFFSITE_CORE = "mechanical.pv_offsite_core"

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    seed_export_construction
    @model.entities << box(1000, "A", "Zone A", "Main", [0, 5, 0, 4]) <<
      box(2000, "B", "Zone B", "Annex", [6, 10, 0, 4])
    adopt_zone_options
  end

  def test_an_array_stored_before_these_choices_reads_and_exports_as_on_site_with_its_entered_factor
    id = create("Roof", "utilization_factor" => 0.75)
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    store = engine.kind(M::PHOTOVOLTAIC_KIND).store
    stored = engine.find(M::PHOTOVOLTAIC_KIND, id)
    store.write(@model, stored.reject { |key, _| %w[location onsite_method].include?(key) })
    refute(values(id).key?("location"), "stored as PV-01 wrote it")
    assert_equal ["on_site", "entered", nil, 0.75],
                 record(extract, id).values_at("location", "onsite_method", "offsite_kind", "utilization_factor")
    assert_equal 7500.0, row(id).fetch("credited_kwh")
  end

  def test_the_calculator_and_an_off_site_array_export_a_factor_of_one_and_switching_back_keeps_the_typed_factor
    id = create("Roof", "utilization_factor" => 0.75)
    update(id, "onsite_method" => "calculator", "utilization_factor" => nil)
    assert_equal [true, nil], row(id).values_at("export_ready", "credited_kwh"), "the calculator needs no factor"
    assert_equal ["on_site", "calculator", nil, 1.0],
                 record(extract, id).values_at("location", "onsite_method", "offsite_kind", "utilization_factor")

    update(id, "onsite_method" => "entered", "utilization_factor" => 0.75)
    update(id, "location" => "off_site")
    assert_equal [false, ["mechanical.pv_incomplete"]], row(id).values_at("export_ready", "export_blockers")
    assert_match(/Array “Roof” needs its off-site kind, so the export leaves it out/,
                 finding_message(id, "mechanical.pv_incomplete"))
    update(id, "offsite_kind" => "virtual_ppa")
    assert_equal [true, nil], row(id).values_at("export_ready", "credited_kwh")
    assert_equal ["off_site", nil, "virtual_ppa", 1.0],
                 record(extract, id).values_at("location", "onsite_method", "offsite_kind", "utilization_factor")

    update(id, "location" => "on_site")
    assert_equal [0.75, "virtual_ppa"], values(id).values_at("utilization_factor", "offsite_kind")
    assert_equal ["on_site", "entered", nil, 0.75],
                 record(extract, id).values_at("location", "onsite_method", "offsite_kind", "utilization_factor")
    assert_equal 7500.0, row(id).fetch("credited_kwh")
  end

  def test_a_choice_outside_its_list_refuses
    id = create("Roof", "utilization_factor" => 0.75)
    [{ "location" => "roof" }, { "onsite_method" => "typed" }, { "offsite_kind" => "lease" }].each do |bad|
      assert_equal %w[refused params.invalid],
                   invoke("#{ARRAYS}.update", "id" => id, "values" => bad, "expected_values" => {})
                     .values_at("status", "code"), bad.inspect
    end
  end

  # CORE residential asks for the calculator, CORE non-residential and ZERO for an entered factor, and CORE credits
  # on-site renewables only (Phius Certification Guidebook v25.1.0, 1.4.4.14 and N-4.2).
  def test_each_program_check_follows_the_segments_program_and_category
    entered = create("Entered", "utilization_factor" => 0.75)
    calculator = create("Calculator", "onsite_method" => "calculator")
    offsite = create("Farm", "location" => "off_site", "offsite_kind" => "community")
    assert_equal [[METHOD, entered], [OFFSITE_CORE, offsite]].sort, checks, "Main: residential on Phius 2021 CORE"
    assert_match(/Array “Entered” is set to Enter a factor. Building Segment “Main” is residential on Phius /,
                 finding_message(entered, METHOD))
    assert_match(/on Phius 2021 CORE, for which Phius asks for METr's PV utilization calculator/,
                 finding_message(entered, METHOD))
    assert_match(/Array “Farm” is off site, and Building Segment “Main” is on Phius 2021 CORE, which credits on-site/,
                 finding_message(offsite, OFFSITE_CORE))

    certify("Main", "category" => "non_residential", "use" => "office_administrative")
    assert_equal [[METHOD, calculator], [OFFSITE_CORE, offsite]].sort, checks, "non-residential on CORE"
    assert_match(/non-residential on Phius 2021 CORE, for which Phius asks for an entered factor, 75%/,
                 finding_message(calculator, METHOD))

    certify("Main", "program" => "phius_2024_zero")
    assert_equal [[METHOD, calculator]], checks, "ZERO takes off-site renewables"
    assert_match(/on Phius 2024 ZERO, for which Phius asks for an entered factor, 100% on site/,
                 finding_message(calculator, METHOD))

    certify("Main", "program" => "phius_2018")
    assert_empty checks, "a program of neither level asks for nothing"

    certify("Main", "program" => "phius_2024_core", "category" => "residential", "use" => "residential")
    assign(entered, "Annex")
    assert_equal [[METHOD, entered], [OFFSITE_CORE, offsite]].sort, checks, "the check reads the Array's own Segment"
    exported = extract
    assert_equal [entered, calculator, offsite].sort, records(exported).map { |item| item.fetch("id") }.sort,
                 "no program check leaves an Array out"
    assert_equal checks, notes(exported)
  end

  private

  def create(name, values = {})
    params = { "values" => { "name" => name, "annual_production_kwh" => 10_000.0 }.merge(values) }
    completed(invoke("#{ARRAYS}.create", params)).fetch("id")
  end

  def update(id, values)
    stored = values(id)
    completed(invoke("#{ARRAYS}.update", "id" => id, "values" => values,
                                         "expected_values" => values.keys.to_h { |key| [key, stored[key]] }))
  end

  def assign(id, name)
    completed(invoke("#{ARRAYS}.assign", "id" => id, "building_segment_id" => segment(name).fetch("id")))
  end

  def values(id)
    row(id).fetch("values")
  end

  def row(id)
    query("#{ARRAYS}.all").fetch("records").find { |item| item.fetch("id") == id }
  end

  def finding_message(id, code)
    row(id).fetch("findings").find { |found| found.fetch("code") == code }.fetch("message")
  end

  # The program checks the preflight gives, as `[code, object_id]`.
  def checks
    rows = completed(API.query(:context => @context, :name => M::Preflight::NAME, :params => {})).fetch("findings")
    program_checks(rows.select { |item| item.fetch("section") == X::SECTION })
  end

  def program_checks(rows)
    rows.map { |item| item.values_at("code", "object_id") }.select { |code, _| [METHOD, OFFSITE_CORE].include?(code) }
        .sort
  end

  def notes(extraction)
    program_checks(extraction.findings.select { |item| item.fetch("section") == X::SECTION })
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "mechanical-photovoltaic-location")
  end

  def records(extraction)
    extraction.document.dig("sections", X::SECTION, "records")
  end

  def record(extraction, id)
    records(extraction).find { |item| item.fetch("id") == id }
  end

  def segment(name)
    query("ph_composer.zones.options.all").fetch("building_segments").find { |item| item.dig("values", "name") == name }
  end

  # Saves the named Building Segment's certification settings, `values` over what it stores.
  def certify(name, values)
    all = query("ph_composer.zones.options.all")
    found = segment(name)
    kept = found.fetch("values").slice("name", "colour")
    default = all.fetch("default_segment_id")
    stored = found.dig("extension_data", CERTIFICATION, "payload") || PhComposer::Certification::Segment::DEFAULTS
    completed(invoke("ph_composer.zones.save_segment_settings",
                     "id" => found.fetch("id"), "values" => kept, "expected_values" => kept,
                     "default" => default == found.fetch("id"), "expected_default_segment_id" => default,
                     "extension_payloads" => { CERTIFICATION => stored.merge(values) },
                     "expected_extension_data" => found.fetch("extension_data", {})))
  end

  def query(name, params = {})
    completed(API.query(:context => @context, :name => name, :params => params))
  end

  def completed(outcome)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def invoke(name, params)
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
