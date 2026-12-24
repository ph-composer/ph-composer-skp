# frozen_string_literal: true

require "securerandom"
require_relative "../test_helper"
require_relative "../../tools/hostkit/mixed_use_fixture"

# Synthetic two-Segment overhanging mixed-use Model (Apartments cantilevered 2 m south over Retail)
# built through PhComposerMixedUseFixture. Writes and compares tests/fixtures/segments/mixed_use_extraction.json,
# feeding tests/python/test_mixed_use_phx_round_trip.py.
class MixedUseExportTest < PhComposerTestCase
  include FixtureFiles

  FIXTURE = File.join(TESTS_ROOT, "fixtures", "segments", "mixed_use_extraction.json")
  ZONES = "ph_composer.zones.export.zones"
  CERTIFICATION = "ph_composer.certification.export.segments"
  FOUNDATION = "ph_composer.foundation_interface.export.interfaces"
  PROGRAMS_ROOMS = "ph_composer.programs.export.rooms"
  PROGRAMS_SET_POINTS = "ph_composer.programs.export.set_points"
  AIRTIGHTNESS = "ph_composer.programs.export.airtightness"
  VENTILATION = "ph_composer.mechanical.export.ventilation"
  HEAT_PUMPS = "ph_composer.mechanical.export.heat_pumps"
  HOT_WATER = "ph_composer.mechanical.export.hot_water"
  ID_PREFIXES = %w[adj asm bsg dev dwl eqs fac flr frm fsg glz hwh hws lyr mat pgm psi sch seg spc vnt vol wel wnt wun
                   zon].freeze
  MINTED_ID = /(?<![A-Za-z0-9])(#{ID_PREFIXES.join('|')})_([0-9a-f]{12})(?![A-Za-z0-9])/.freeze
  HEAT_PUMP_ID = /ph_composer_heat_pump_([0-9a-f]{12})/.freeze
  SEGMENT_EXPORT_ID = /(?<![A-Za-z0-9])bseg_([0-9a-f]{16})(?![0-9a-f])/.freeze

  def setup
    super
    @model = Sketchup.active_model
  end

  def test_mixed_use_model_exports_both_segments_with_no_finding_about_the_hbjson_and_owns_the_golden
    summary = with_deterministic_ids { PhComposerMixedUseFixture.build! }
    # Both Segments are on Phius 2024 CORE, which the WUFI-Passive file alone cannot name.
    assert_equal [0, { "certification.program_not_in_wufi" => 2 }],
                 summary.values_at("blocking_count", "finding_codes"), summary.inspect

    extraction = PhComposer::Export::Collection.build(@model, :run_id => "mixed-use-export")
    assert_empty extraction.findings.select { |row| row["blocks_export"] }, extraction.findings.inspect
    sections = extraction.document.fetch("sections")

    certs = sections.dig(CERTIFICATION, "records").to_h { |row| [row.fetch("name"), row] }
    assert_equal %w[Apartments Retail], certs.keys.sort
    assert_equal [true, "residential", "phius_2024_core"],
                 certs.fetch("Apartments").values_at("certified", "category", "program")
    assert_equal [true, "non_residential", "phius_2024_core"],
                 certs.fetch("Retail").values_at("certified", "category", "program")

    foundations = sections.dig(FOUNDATION, "records")
    assert_equal ["slab_on_grade"], foundations.map { |row| row.fetch("type") }
    retail_zone_id = sections.dig(ZONES, "records").find { |row| row.fetch("name") == "Retail Shop" }.fetch("id")
    assert_equal retail_zone_id, foundations.first.fetch("zone_id")

    rooms = sections.dig(PROGRAMS_ROOMS, "records").to_h do |row|
      zone_name = sections.dig(ZONES, "records").find { |z| z.fetch("id") == row.fetch("id") }.fetch("name")
      [zone_name, row]
    end
    assert_equal [true, true, nil], [rooms.fetch("Apt 1")["multifamily"], rooms.fetch("Apt 2")["multifamily"],
                                     rooms.fetch("Retail Shop")["multifamily"]]
    assert_nil rooms.fetch("Retail Shop").fetch("dwelling")
    assert_equal [1.0, 2.0], [rooms.fetch("Apt 1").fetch("number_bedrooms"),
                              rooms.fetch("Apt 2").fetch("number_bedrooms")]
    assert_equal [2.0, 3.0], [rooms.fetch("Apt 1").fetch("number_people"), rooms.fetch("Apt 2").fetch("number_people")]

    assert_equal 3, sections.dig(AIRTIGHTNESS, "records").length
    assert_equal 2, sections.dig(PROGRAMS_SET_POINTS, "records").length
    assert_equal 2, sections.dig(VENTILATION, "records").map { |row| row.fetch("display_name") }.uniq.length
    assert_equal 2, sections.dig(HEAT_PUMPS, "records").map { |row| row.fetch("display_name") }.uniq.length
    assert_equal 2, sections.dig(HOT_WATER, "records").map { |row| row.fetch("display_name") }.uniq.length

    write_or_compare(FIXTURE, stable(extraction.document))
  end

  def test_toggling_retail_certification_updates_exported_segment_scope
    PhComposerMixedUseFixture.build!
    certified = PhComposer::Export::Collection.build(@model, :run_id => "mixed-use-certified")
    apt_zone_id = certified.document.dig("sections", ZONES, "records")
                           .find { |row| row.fetch("name") == "Apt 1" }.fetch("id")
    apt_flow_before = certified.document.dig("sections", AIRTIGHTNESS, "records")
                               .find { |row| row.fetch("id") == apt_zone_id }
                               .fetch("flow_per_exterior_area")

    PhComposerMixedUseFixture.set_retail_certified!(false)
    extraction = PhComposer::Export::Collection.build(@model, :run_id => "mixed-use-uncertified")
    certs = extraction.document.dig("sections", CERTIFICATION, "records").to_h { |row| [row.fetch("name"), row] }
    assert_equal true, certs.fetch("Apartments").fetch("certified")
    assert_equal false, certs.fetch("Retail").fetch("certified")

    apt_flow_after = extraction.document.dig("sections", AIRTIGHTNESS, "records")
                               .find { |row| row.fetch("id") == apt_zone_id }
                               .fetch("flow_per_exterior_area")
    factor = ((4.0 / 50.0)**0.65) / 3600.0
    assert_in_delta (1.0 * 102.752 / 144.0) * factor, apt_flow_before, 1e-8
    assert_in_delta (1.0 * 102.752 / 180.0) * factor, apt_flow_after, 1e-8
  end

  private

  # Fixes session_id inside Records::Identity.sequence (and SecureRandom) while building the fixture
  # so Zone ids and Room-order-dependent outputs stay byte-identical across test seeds and processes.
  def with_deterministic_ids(&block)
    counters = Hash.new(0)
    next_id = ->(kind, length) { format("%0#{length}x", counters[kind] += 1) }
    alpha = ->(length = 16) { next_id.call(:alpha, length) }
    hex = ->(bytes = 16) { next_id.call(:hex, bytes * 2) }
    uuid = -> { format("00000000-0000-4000-8000-%012x", counters[:uuid] += 1) }
    real_sequence = PhComposer::Records::Identity.method(:sequence)
    fixed_sequence = ->(_session_id, revision, &inputs) { real_sequence.call("mixed-use-fixed", revision, &inputs) }
    PhComposer::Records::Identity.stub(:sequence, fixed_sequence) do
      SecureRandom.stub(:alphanumeric, alpha) do
        SecureRandom.stub(:hex, hex) do
          SecureRandom.stub(:uuid, uuid, &block)
        end
      end
    end
  end

  def stable(document)
    fixed = {}
    counters = Hash.new(0)
    assign = lambda do |prefix, raw|
      return fixed[raw] if fixed.key?(raw)

      counters[prefix] += 1
      fixed[raw] = format("%<prefix>s_FIXED%<index>07d", :prefix => prefix, :index => counters[prefix])
    end
    sections = document.fetch("sections")
    map_segment_ids!(sections, fixed)
    map_ordered_records!(sections, assign)
    map_window_hashes!(sections, fixed)
    sort_by_content!(sections, fixed)
    map_paths!(document, fixed)
    json = JSON.generate(document)
    json = json.gsub(SEGMENT_EXPORT_ID) { |id| fixed.fetch(id, id) }
    json = json.gsub(HEAT_PUMP_ID) { |id| assign.call("ph_composer_heat_pump", id) }
    json = json.gsub(/\b(?:wap|wwc)_[0-9a-f]{64}\b/) { |id| fixed.fetch(id, id) }
    json = json.gsub(MINTED_ID) do |match|
      prefix = Regexp.last_match(1)
      assign.call(prefix, match)
    end
    normalized = JSON.parse(json)
    sort_sections!(normalized.fetch("sections"))
    normalized
  end

  def map_paths!(value, fixed, seen = {})
    case value
    when Hash
      value.each do |key, item|
        if %w[entity_path zone_path].include?(key) && item.is_a?(Array)
          value[key] = item.map { |pid| seen[pid] ||= 100 + seen.length }
        else
          map_paths!(item, fixed, seen)
        end
      end
    when Array
      value.each { |item| map_paths!(item, fixed, seen) }
    end
  end

  def map_segment_ids!(sections, fixed)
    zones = sections.dig(ZONES, "records") || []
    pairs = zones.map { |row| [row.fetch("building_segment"), row.fetch("building_segment_export_identifier")] }.uniq
    pairs.sort.each_with_index do |(_name, export_id), index|
      fixed[export_id] = format("bseg_%016d", index + 1)
    end
  end

  def map_ordered_records!(sections, assign)
    zone_names = (sections.dig(ZONES, "records") || []).to_h { |row| [row.fetch("id"), row.fetch("name")] }
    zone_names.sort_by { |_id, name| name }.each { |id, _name| assign.call("zon", id) }

    faces = sections.dig("ph_composer.zones.faces.export.faces", "records") || []
    faces.sort_by { |row| face_sort_key(row, zone_names) }.each do |row|
      assign.call("fac", row.fetch("id"))
    end

    spaces = sections.dig("ph_composer.spaces.export.spaces", "records") || []
    spaces.sort_by { |row| row.fetch("name").to_s }.each do |row|
      assign.call("spc", row.fetch("id"))
    end

    map_named_records!(sections, assign)
  end

  def map_named_records!(sections, assign)
    named_sections = [
      ["ph_composer.assemblies.export.constructions", "name", nil],
      ["ph_composer.windows.export.window_constructions", "name", nil],
      ["ph_composer.windows.export.apertures", "name", nil],
      ["ph_composer.programs.export.program_types", "name", "pgm"],
      ["ph_composer.programs.export.schedules", "name", "sch"]
    ]
    named_sections.each do |section_id, key, prefix|
      rows = (sections.dig(section_id, "records") || []).sort_by { |row| row[key].to_s }
      rows.each do |row|
        id = row.fetch("id").to_s
        next unless prefix && id.match?(MINTED_ID) && !id.include?("PHCDEFAULT")

        assign.call(prefix, id)
      end
    end
  end

  def map_window_hashes!(sections, fixed)
    wccs = (sections.dig("ph_composer.windows.export.window_constructions", "records") || [])
           .sort_by { |row| row.fetch("name").to_s }
    wccs.each_with_index { |row, index| fixed[row.fetch("id")] = format("wwc_%064d", index + 1) }

    waps = (sections.dig("ph_composer.windows.export.apertures", "records") || [])
           .sort_by { |row| row.fetch("name").to_s }
    waps.each_with_index { |row, index| fixed[row.fetch("id")] = format("wap_%064d", index + 1) }
  end

  def sort_by_content!(sections, fixed)
    zone_names = (sections.dig(ZONES, "records") || []).to_h { |row| [row.fetch("id"), row.fetch("name")] }
    sections.each do |section_id, section|
      section.fetch("records").sort_by! do |row|
        if section_id == "ph_composer.zones.faces.export.faces"
          face_sort_key(row, zone_names)
        else
          [row["name"].to_s, row["display_name"].to_s, zone_names[row["zone_id"]].to_s,
           zone_names[row["id"]].to_s, fixed.fetch(row["id"], "").to_s]
        end
      end
    end
  end

  def face_sort_key(row, zone_names)
    pts = Array(row.dig("geometry", "loops_m")).flatten(1).map { |pt| pt.map { |v| v.to_f.round(4) } }.sort
    norm = Array(row.dig("geometry", "normal")).map { |v| v.to_f.round(4) }
    [zone_names.fetch(row["zone_id"], ""), row["face_type"].to_s, row["boundary_condition"].to_s, norm, pts]
  end

  def sort_sections!(sections)
    sections.each_value do |section|
      records = section.fetch("records")
      records.each { |row| row["face_ids"].sort! if row["face_ids"].is_a?(Array) }
      records.sort_by! { |row| [row["id"].to_s, row["zone_id"].to_s, row["name"].to_s, row["display_name"].to_s] }
    end
  end
end
