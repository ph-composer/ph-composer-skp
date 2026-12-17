# frozen_string_literal: true

require_relative "managed_zone_fixtures"

# Models for Split walls at grade: box-shaped Zones with classified Faces, Windows glued to their walls, grade
# surfaces in Groups and Building Version Groups. Every point is in metres; Face ids follow their Zone's letter.
module GradeFixtures
  include ManagedZoneFixtures

  INCHES = 1.0 / 0.0254

  def metres(point)
    Geom::Point3d.new(*point.map { |value| value * INCHES })
  end

  def face(persistent_id, loop_m, letter, number, face_type, boundary, holes: [])
    face = Sketchup::Face.new(persistent_id, {}, :points => loop_m.map { |point| metres(point) },
                                                 :holes => holes.map { |hole| hole.map { |point| metres(point) } })
    id = format("fac_%<letter>s%<number>011d", :letter => letter, :number => number)
    PhComposer::Zones::Faces::FACE_STORE.write(face, "id" => id, "schema_version" => 1, "face_type" => face_type,
                                                     "boundary_condition" => boundary)
    face
  end

  # A Zone that is a box between two heights: Floor (Ground), roof, then the walls south, east, north and west,
  # each facing out. Face persistent ids follow the Zone's, from 1.
  def box(letter, persistent_id, (x0, y0, x1, y1), bottom: 0.0, top: 3.0, into: @model.entities, locked: false)
    corners = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
    faces = [face(persistent_id + 1, corners.reverse.map { |x, y| [x, y, bottom] }, letter, 1, "Floor", "Ground"),
             face(persistent_id + 2, corners.map { |x, y| [x, y, top] }, letter, 2, "RoofCeiling", "Outdoors")]
    corners.zip(corners.rotate).each_with_index do |((ax, ay), (bx, by)), index|
      loop = [[ax, ay, bottom], [bx, by, bottom], [bx, by, top], [ax, ay, top]]
      faces << face(persistent_id + 3 + index, loop, letter, 3 + index, "Wall", "Outdoors")
    end
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new(faces), :name => "Zone #{letter}",
                                                                              :locked => locked)
    write_managed_zone(group, :id => "zon_#{letter * 12}", :name => "Zone #{letter}", :faces => faces)
    into << group
    group
  end

  def rewrite(face, values)
    record = PhComposer::Zones::Faces::FACE_STORE.read(face)
    PhComposer::Zones::Faces::FACE_STORE.write(face, record.merge(values))
  end

  # A window glued to `host`: a component whose one Face spans the two world corners given, in metres.
  def glue_window(group, host, low, high)
    outline = [low, [high[0], low[1], low[2]], high, [low[0], low[1], high[2]]]
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([
      Sketchup::Face.new(group.persistent_id + 90, {}, :points => outline.map { |point| metres(point) })
    ]))
    instance = group.entities.add_instance(definition, Geom::Transformation.new)
    instance.glued_to = host
    instance
  end

  # A Group holding one level square Face at `height_m`, as a drawn grade surface.
  def surface_group(persistent_id, (x0, y0, x1, y1), height_m, into: @model.entities)
    points = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |x, y| metres([x, y, height_m]) }
    square = Sketchup::Face.new(persistent_id + 1, {}, :points => points)
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new([square]))
    into << group
    group
  end

  # A Group holding level rectangles [x0, y0, x1, y1, z], as a stepped grade surface.
  def terrain_group(persistent_id, rectangles)
    faces = rectangles.each_with_index.map do |(x0, y0, x1, y1, z), index|
      points = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |x, y| metres([x, y, z]) }
      Sketchup::Face.new(persistent_id + 1 + index, {}, :points => points)
    end
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new(faces))
    @model.entities << group
    group
  end

  def version_group(persistent_id, id, name, locked: false)
    record = JSON.generate("id" => id, "schema_version" => 1, "name" => name, "existing" => false, "locked" => locked,
                           "copied_from_id" => nil)
    dictionaries = { PhComposer::BuildingVersions::VERSION_DICTIONARY => { "record" => record } }
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new, dictionaries, :name => name)
    @model.entities << group
    group
  end
end
