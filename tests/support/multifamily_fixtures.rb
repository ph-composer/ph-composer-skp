# frozen_string_literal: true

require_relative "space_fixtures"
require_relative "zone_options"

# A synthetic apartment block for the multifamily lighting and plug loads: Apartments holds Apt 1 (5 × 8 m, one
# bedroom) and Apt 2 (6 × 8 m, two bedrooms), each its own Dwelling of one unit, a Corridor (2 × 20 m) and a Laundry
# (3 × 4 m) in no Dwelling. Every Zone has one Space on its floor. The including test sets `@model`, `@session`,
# `@context` and `@sequence`, and calls `apartment_block`.
module MultifamilyFixtures
  include SpaceFixtures
  include ZoneOptionsSupport

  P = PhComposer::Programs
  M = P::Multifamily
  SEGMENT_NAMESPACE = P::Occupancy::SEGMENT_NAMESPACE
  LOADS = M::Settings::NAMESPACE

  def apartment_block
    @model.entities << zone(1000, "A", "Apt 1", [0, 0, 5, 8]) << zone(2000, "B", "Apt 2", [5, 0, 6, 8]) <<
      zone(3000, "C", "Corridor", [0, 8, 2, 20]) << zone(4000, "L", "Laundry", [2, 8, 3, 4])
    adopt_zone_options
    completed(save(SEGMENT_NAMESPACE => P::Occupancy::SEGMENT_DEFAULTS.merge("single_dwelling" => false)))
    completed(invoke("#{P::FEATURE_ID}.assign_dwelling", "zones" => [reference("Corridor"), reference("Laundry")],
                                                         "choice" => "none"))
    completed(invoke("#{P::FEATURE_ID}.assign_dwelling", "zones" => [reference("Apt 1"), reference("Apt 2")],
                                                         "choice" => "each"))
    { "Apt 1" => 1, "Apt 2" => 2 }.each do |name, bedrooms|
      completed(invoke("#{P::FEATURE_ID}.set_counts", "zone" => reference(name), "bedrooms" => bedrooms,
                                                      "occupants" => nil))
    end
  end

  # A managed Zone of one Space on its floor, a 3 m box in `segment`.
  def zone(base, letter, name, (x0, y0, width, depth), segment: "Apartments")
    space = space_group(base + 10, space_record(letter, :number => "1", :name => name),
                        [volume_group(base + 20, volume_record(letter),
                                      [floor_face(base + 30, rectangle(x0, y0, width, depth),
                                                  segment_record(letter))])])
    faces = zone_box_faces(base + 40, letter, [x0, y0, width, depth])
    group = Sketchup::Group.new(base, Sketchup::Entities.new([space, *faces]), :name => name)
    write_managed_zone(group, :faces => faces, :id => "zon_#{letter * 12}", :name => name,
                              :building_segment => segment, :level => "L1")
    host_children([space], "zon_#{letter * 12}")
    group
  end

  def settings(values = {})
    PhComposer::DeepCopy.call(M::Settings::DEFAULTS).merge(values)
  end

  def typed(values)
    M::Settings::RESULTS.to_h { |key| [key, nil] }.merge(values)
  end

  def assign(names, values)
    completed(invoke("#{P::FEATURE_ID}.common_areas.assign",
                     "spaces" => names.map { |name| space_reference(name) }, "values" => values))
  end

  # Zones' Save of one Building Segment's extension payloads.
  def save(payloads, segment = "Apartments")
    all = query("#{PhComposer::Zones::Options::PREFIX}.all")
    row = all.fetch("building_segments").find { |candidate| candidate.dig("values", "name") == segment }
    default_id = all.fetch("default_segment_id")
    values = row.fetch("values").slice("name", "colour")
    invoke(PhComposer::Zones::Options::SegmentSettings::SAVE,
           "id" => row.fetch("id"), "values" => values, "expected_values" => values,
           "default" => default_id == row.fetch("id"), "expected_default_segment_id" => default_id,
           "extension_payloads" => payloads, "expected_extension_data" => row.fetch("extension_data", {}))
  end

  def segment_id(name = "Apartments")
    query("#{PhComposer::Zones::Options::PREFIX}.all").fetch("building_segments")
                                                      .find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  def get(name = "Apartments")
    query("#{P::FEATURE_ID}.multifamily_loads.get", "id" => segment_id(name))
  end

  def spaces
    query("#{P::FEATURE_ID}.common_areas.list").fetch("spaces").to_h { |row| [row.fetch("name"), row] }
  end

  def space_reference(name)
    spaces.fetch(name).fetch("reference")
  end

  def reference(name)
    query("#{P::FEATURE_ID}.zones").fetch("zones").find { |row| row.fetch("name") == name }.fetch("reference")
  end

  def query(name, params = {})
    completed(PhComposer::API.query(:context => @context, :name => name, :params => params))
  end

  def completed(outcome)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def refused(outcome, code)
    refute_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal code, outcome.dig("error", "code") || outcome["code"], outcome.inspect
  end

  def invoke(name, params)
    PhComposer::API.invoke(:context => @context, :name => name, :params => params,
                           :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
