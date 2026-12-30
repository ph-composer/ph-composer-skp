# frozen_string_literal: true

require_relative "client"

# Zone and Face authoring through the public operations. Run only in a fresh synthetic Model; setup replaces earlier
# `p1b_walkthrough_*` fixtures. Geometry construction is deliberately outside the product API. All
# authoring after that point uses the same PhComposer::API contracts available with the panel closed.
module AuthoringWalkthrough
  PREFIX = "p1b_walkthrough_"

  module_function

  def setup
    model = Sketchup.active_model
    model.start_operation("Authoring walkthrough geometry", true)
    old = model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(PREFIX) }
    model.entities.erase_entities(old) unless old.empty?
    first = AuthoringExample.box(model.entities, "#{PREFIX}west", [0, 0, 0])
    second = AuthoringExample.box(model.entities, "#{PREFIX}east", [4000.mm, 0, 0])
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    { "groups" => [first.persistent_id, second.persistent_id] }
  rescue StandardError
    model.abort_operation
    raise
  end

  def run
    client = Client.new
    groups = walkthrough_groups
    raise "Run setup in a fresh Model first." unless groups.length == 2

    made = groups.map do |group|
      target = { "parent_path" => [], "entity_ids" => [group.persistent_id], "name" => group.name.sub(PREFIX, "") }
      preview = client.preview("ph_composer.zones.make", target)
      client.invoke("ph_composer.zones.make", target, preview.fetch("proposal_digest"))
    end
    zones = client.query("ph_composer.zones.all").dig("value", "zones")
    west = zones.find { |zone| zone.dig("values", "name") == "west" }
    # A Zone names its Building-Segment and Level by managed option id, created through their own action.
    segment = option(client, "building_segment", "Walkthrough")
    level = option(client, "level", "L1")
    values = west.fetch("values").merge("name" => "West Zone", "building_segment_id" => segment,
                                        "level_id" => level, "ground_depth_mm" => 150.0)
    edited = client.invoke("ph_composer.zones.update", {
      "reference" => west.fetch("reference"), "values" => values, "expected_values" => west.fetch("values")
    })

    faces = client.query("ph_composer.zones.faces.all").dig("value", "faces")
    classified = zones.map do |zone|
      face = faces.find { |row| row.dig("reference", "zone_id") == zone.fetch("id") }
      client.invoke("ph_composer.zones.faces.classify", {
        "faces" => [face.fetch("reference")],
        "intent" => {
          "face_type" => { "mode" => "set", "value" => face.dig("suggested", "face_type") },
          "boundary_condition" => { "mode" => "set", "value" => face.dig("suggested", "boundary_condition") }
        },
        "expected_values" => face.fetch("values")
      })
    end

    result = verify
    read_back = result.fetch("zone_values").find { |row| row["name"] == "West Zone" }
    applied = edited["code"] == "ok" && !read_back.nil? && values.all? { |key, value| read_back[key] == value }
    result.merge("previewed" => made.all? { |row| row["effect"] == "committed" },
                 "zone_edit" => edited.values_at("status", "effect"), "zone_edit_applied" => applied,
                 "classification" => classified.map { |row| row.values_at("status", "effect") },
                 "passed" => result.fetch("passed") && applied)
  end

  # A managed Building-Segment or Level option's id, created through the public action.
  def option(client, collection, name)
    created = client.invoke("ph_composer.zones.options.create", {
      "collection" => collection, "values" => { "name" => name, "colour" => "#268589" }
    })
    raise "Creating the #{collection} option was refused: #{created['message']}" unless created["code"] == "ok"

    created.dig("value", "id")
  end

  def undo
    AuthoringExample.undo
    :undo_requested
  end

  def redo
    AuthoringExample.redo
    :redo_requested
  end

  def verify
    client = Client.new
    zones = client.query("ph_composer.zones.all").dig("value", "zones")
    faces = client.query("ph_composer.zones.faces.all").dig("value", "faces")
    classified = faces.select { |face| face.dig("reference", "entity_id") }
    # With Suggest on Make on, Make Zone classifies every Face; without it, only the one Face per Zone `run`
    # classifies has a record.
    suggested = client.query("ph_composer.zones.settings.get").dig("value", "suggest_on_make")
    expected = suggested ? faces.length : zones.length
    {
      "zones" => zones.length,
      "zone_values" => zones.map { |zone| zone.fetch("values") },
      "zone_paths" => zones.map { |zone| zone.dig("reference", "zone_path") },
      "faces" => faces.length,
      "classified_faces" => classified.length,
      "stamps_agree" => stamps_agree?,
      "expected_classified_faces" => expected,
      "passed" => zones.length == 2 && classified.length == expected && stamps_agree?
    }
  end

  def walkthrough_groups
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(PREFIX) }
  end

  # Make Zone renames each Group and puts it in the Building Group, so the Zones are found as PH-Composer finds
  # them, not by PREFIX or at the Model's root. No Zone at all is not agreement.
  def stamps_agree?
    occurrences = PhComposer::Zones::Occurrences
    zones = occurrences.zones(Sketchup.active_model)
    !zones.empty? && zones.all? do |zone|
      occurrences.faces(zone).all? do |face|
        next true unless PhComposer::Zones::Faces::FACE_STORE.read(face.entity)

        PhComposer::Zones::STAMP_STORE.read(face.entity)&.fetch("zone_id", nil) == zone.record.fetch("id")
      end
    end
  end

  class Client < AuthoringExample::Client; end
end
