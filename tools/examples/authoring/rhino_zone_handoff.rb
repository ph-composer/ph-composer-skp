# frozen_string_literal: true

require "json"

# Development-only JSON import into ordinary SketchUp Groups. Make Zone and Solve adjacencies
# are separate authoring steps. The source identity is stored on the raw Group and Face geometry.
module PhComposerRhinoZoneHandoff
  DICTIONARY = "ph_composer.rhino_handoff"
  SOURCE_KEY = "source_id"
  INCHES_PER_METER = 1.0 / 0.0254
  Face = Struct.new(:source_id, :vertices_m, :area_vector, keyword_init: true)
  Zone = Struct.new(:source_id, :name, :faces, keyword_init: true)

  module_function

  def import(model, path)
    zones = parse(File.read(path))
    raise ArgumentError, "Open a SketchUp model at its root before importing." unless
      model && Array(model.active_path).empty?

    existing = model.entities.grep(Sketchup::Group).map { |group| group.get_attribute(DICTIONARY, SOURCE_KEY) }
    duplicate = zones.find { |zone| existing.include?(zone.source_id) }
    raise ArgumentError, "This model already has Rhino shell #{duplicate.source_id}." if duplicate

    started = model.start_operation("Import Rhino Zone shells", true)
    raise "SketchUp could not start the Rhino Zone handoff." unless started

    groups = zones.map { |zone| build_group(model.entities, zone) }
    committed = model.commit_operation
    raise "SketchUp could not commit the Rhino Zone handoff." unless committed

    groups
  ensure
    model.abort_operation if started && !committed
  end

  def parse(json)
    data = JSON.parse(json)
    unless data.is_a?(Hash) && data["version"] == 1 && data["units"] == "m"
      raise ArgumentError, "Expected Rhino Zone handoff version 1 with coordinates in metres."
    end

    ids = {}
    nonempty_array(data["zones"], "Zone shells").map do |zone|
      id = source_id(zone, ids, "Zone shell")
      name = zone["name"]
      raise ArgumentError, "Zone shell #{id} needs a name." unless name.is_a?(String) && !name.strip.empty?

      faces = nonempty_array(zone["faces"], "Faces of Zone shell #{id}").map { |face| parse_face(face, ids) }
      validate_shell(id, faces)
      Zone.new(:source_id => id, :name => name, :faces => faces)
    end
  end

  def nonempty_array(value, label)
    raise ArgumentError, "#{label} must be a nonempty array." unless value.is_a?(Array) && !value.empty?

    value
  end

  def source_id(record, ids, label)
    id = record["source_id"] if record.is_a?(Hash)
    raise ArgumentError, "#{label} needs a source_id." unless id.is_a?(String) && !id.strip.empty?
    raise ArgumentError, "Repeated Rhino source ID #{id}." if ids[id]

    ids[id] = true
    id
  end

  def parse_face(face, ids)
    id = source_id(face, ids, "Face")
    points = face["vertices"]
    valid = points.is_a?(Array) && points.length >= 3 &&
            points.all? { |point| point.is_a?(Array) && point.length == 3 && point.all? { |n| numeric?(n) } }
    raise ArgumentError, "Face #{id} needs at least three finite XYZ points." unless valid

    vertices = points.map { |point| point.map(&:to_f) }
    raise ArgumentError, "Face #{id} repeats a vertex." unless vertices.uniq.length == vertices.length

    vectors = vertices.drop(1).map { |point| difference(point, vertices.first) }
    area = vectors.each_cons(2).map { |a, b| cross(a, b) }.reduce([0, 0, 0]) do |sum, item|
      sum.zip(item).map { |x, y| x + y }
    end
    raise ArgumentError, "Face #{id} has no usable area." unless area.all?(&:finite?) && area.any?(&:nonzero?)

    Face.new(:source_id => id, :vertices_m => vertices, :area_vector => area)
  end

  def numeric?(value)
    value.is_a?(Numeric) && value.to_f.finite?
  end

  def validate_shell(id, faces)
    edges = Hash.new { |hash, edge| hash[edge] = [] }
    faces.each_with_index do |face, index|
      points = face.vertices_m
      points.zip(points.rotate).each do |first, last|
        edges[[first, last].sort] << [index, first, last]
      end
    end

    neighbors = Array.new(faces.length) { [] }
    edges.each_value do |uses|
      first, second = uses
      unless uses.length == 2 && first[0] != second[0] && first[1] == second[2] && first[2] == second[1]
        raise ArgumentError, "Rhino shell #{id} needs two oppositely wound Faces on every Edge."
      end

      neighbors[first[0]] << second[0]
      neighbors[second[0]] << first[0]
    end
    raise ArgumentError, "Rhino shell #{id} must be connected." unless connected?(neighbors)

    origin = faces.first.vertices_m.first
    volume6 = faces.sum { |face| dot(face.area_vector, difference(face.vertices_m.first, origin)) }
    unless volume6.finite? && volume6.positive?
      raise ArgumentError, "Rhino shell #{id} needs a positive outward volume."
    end
  end

  def connected?(neighbors)
    checked = {}
    pending = [0]
    until pending.empty?
      index = pending.pop
      next if checked[index]

      checked[index] = true
      pending.concat(neighbors[index])
    end
    checked.length == neighbors.length
  end

  def difference(left, right)
    left.zip(right).map { |a, b| a - b }
  end

  def cross(a, b)
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
  end

  def dot(a, b)
    a.zip(b).sum { |x, y| x * y }
  end

  def build_group(entities, zone)
    group = entities.add_group
    group.name = zone.name
    group.set_attribute(DICTIONARY, SOURCE_KEY, zone.source_id)
    built = []
    group.entities.build do |builder|
      zone.faces.each { |source| built << add_face(builder, source) }
    end
    verify_group(group, zone, built)
    group
  end

  def add_face(builder, source)
    points = source.vertices_m.map { |point| Geom::Point3d.new(point.map { |metres| metres * INCHES_PER_METER }) }
    face = builder.add_face(points)
    raise "SketchUp could not make Face #{source.source_id}." unless face&.valid?

    face
  rescue ArgumentError => e
    raise ArgumentError, "SketchUp could not make Face #{source.source_id}: #{e.message}"
  end

  def verify_group(group, zone, built)
    edges = group.entities.grep(Sketchup::Edge)
    if group.entities.grep(Sketchup::Face).length != zone.faces.length ||
       !group.manifold? || edges.any? { |edge| edge.faces.length != 2 }
      raise "SketchUp did not keep a closed Face shell for #{zone.source_id}."
    end

    zone.faces.zip(built).each do |source, face|
      unless face.valid? && face.outer_loop.vertices.length == source.vertices_m.length
        raise "SketchUp did not keep the boundary of Face #{source.source_id}."
      end

      face.reverse! if dot(face.normal.to_a, source.area_vector).negative?
      unless dot(face.normal.to_a, source.area_vector).positive?
        raise "SketchUp could not orient Face #{source.source_id}."
      end

      face.set_attribute(DICTIONARY, SOURCE_KEY, source.source_id)
    end
  end
end
