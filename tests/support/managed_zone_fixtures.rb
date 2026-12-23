# frozen_string_literal: true

# Deterministic schema-3 Zone seeding for tests: Building Segments, Levels, option settings, Zone records,
# and matching membership stamps without going through UI or API setup.
module ManagedZoneFixtures
  module_function

  def option_holder(model)
    return model unless model.is_a?(Sketchup::Model)

    PhComposer::Scope.active(model).group || model
  end

  def ensure_zone_option(model, kind, name, export_identifier: nil)
    return nil if name.nil?

    holder = option_holder(model)
    store = kind.store
    key = PhComposer::Zones::Options.name_key(name)
    existing = store.ids(holder).filter_map { |id| store.read(holder, id) }
                    .find { |row| PhComposer::Zones::Options.name_key(row.fetch("name")) == key }
    return existing if existing

    id = PhComposer::Records::Identity.derived(kind.id_prefix, "name" => name)
    occupied = store.read(holder, id)
    if occupied
      raise ArgumentError,
            "#{kind.id_prefix} #{id.inspect} derived for #{name.inspect} is already occupied by " \
            "#{occupied.fetch('name').inspect}"
    end

    record = { "id" => id, "schema_version" => 1, "name" => name, "colour" => "#1F7478" }
    record["export_identifier"] = export_identifier if export_identifier
    store.write(holder, record)
    record
  end

  def ensure_zone_settings(model, segment)
    holder = option_holder(model)
    settings_kind = PhComposer::Zones::Options::SETTINGS
    settings_id = PhComposer::Zones::Options::SETTINGS_ID
    existing = settings_kind.store.read(holder, settings_id)
    return existing if existing

    default_name = PhComposer::Zones::Occurrences::DEFAULT_SEGMENT
    default_segment = segment || ensure_zone_option(
      model, PhComposer::Zones::Options::SEGMENTS, default_name,
      :export_identifier => PhComposer::Zones::Options.export_identifier(default_name)
    )
    record = {
      "id" => settings_id,
      "schema_version" => 1,
      "default_segment_id" => default_segment.fetch("id"),
      "source_model_id" => PhComposer::Records::Identity.derived("zmo", "model" => model.guid)
    }
    settings_kind.store.write(holder, record)
    record
  end

  def ensure_zone_options(model, building_segment: nil, level: nil)
    export_id = building_segment && PhComposer::Zones::Options.export_identifier(building_segment)
    segment = ensure_zone_option(model, PhComposer::Zones::Options::SEGMENTS, building_segment,
                                 :export_identifier => export_id)
    level_record = ensure_zone_option(model, PhComposer::Zones::Options::LEVELS, level)
    settings = ensure_zone_settings(model, segment)
    [settings, segment, level_record]
  end

  def managed_zone_record(model: Sketchup.active_model, id: "zon_AAAAAAAAAAAA", name: "Zone",
                          building_segment: "Building", level: nil, ground_depth_mm: 0.0,
                          user_data: {}, extension_data: {})
    settings, segment, level_record = ensure_zone_options(model, :building_segment => building_segment, :level => level)
    evidence = {
      "source_model_id" => settings.fetch("source_model_id"),
      "building_segment" => segment&.slice(*PhComposer::Zones::Options::SEGMENT_EVIDENCE),
      "level" => level_record
    }
    record = {
      "id" => id,
      "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION,
      "name" => name,
      "building_segment_id" => segment&.fetch("id"),
      "level_id" => level_record&.fetch("id"),
      "ground_depth_mm" => ground_depth_mm,
      "choice_evidence" => evidence,
      "user_data" => user_data,
      "extension_data" => extension_data
    }
    PhComposer::Zones::Schema.validate!(record)
    record
  end

  def managed_zone_stamp(zone_id:, model: Sketchup.active_model, building_segment: "Building", level: nil)
    record = managed_zone_record(:model => model, :id => zone_id, :name => "Zone",
                                 :building_segment => building_segment, :level => level)
    PhComposer::Zones::Schema.stamp(record)
  end

  def write_managed_zone(group, model: Sketchup.active_model, faces: [], **attrs)
    record = managed_zone_record(:model => model, **attrs)
    PhComposer::Zones::ZONE_STORE.write(group, record)
    stamp = PhComposer::Zones::Schema.stamp(record)
    faces.each { |face| PhComposer::Zones::STAMP_STORE.write(face, stamp) }
    record
  end

  # The least a Model needs to export: one Zone in a Building Segment. Every preflight passes it, with warnings
  # about what a bare Zone lacks.
  def exportable_zone(model: Sketchup.active_model)
    group = Sketchup::Group.new(100, Sketchup::Entities.new([]))
    group.name = "Fixture"
    model.entities << group
    write_managed_zone(group, :model => model, :name => group.name, :building_segment => "Main")
  end
end
