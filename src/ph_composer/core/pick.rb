# frozen_string_literal: true

require_relative "vector3"

module PhComposer
  # What is under the pointer, as a root-to-leaf instance path.
  #
  # A path is what an occurrence reference is built from, so a tool that picks one per pointer move
  # never walks the Model to find out where the pointer is. That distinction is the whole reason this
  # exists: a whole-Model walk costs tens to hundreds of milliseconds on a Model of a few thousand
  # Faces (the measurement is in features/zones/zone/index.rb), far too much per move.
  #
  # It names no feature; the Classify tool and Spaces' Mark floor pick Faces with it, and an edge tool picks
  # Edges.
  module Pick
    module_function

    # The topmost picked Face and every container reaching it, root first, or nil when the pointer
    # is over no Face. `PickHelper` reports the best pick first, so the first path ending in a Face
    # is the Face the user means; an Edge or a Group's own pick is skipped rather than followed.
    #
    # Nil means one thing here, and it is not "the pointer is over something this feature refuses".
    # A caller that must tell those apart asks this first and decides the second for itself.
    #
    # `path_at` answers relative to the open edit context, not from the Model root: inside a Group,
    # a Face's path is the Face alone. The active path is prepended, which is always right, because
    # inside a context SketchUp picks nothing outside it: a pick over another Group's Face while a
    # Group is open returns no hits at all. Measured on 26.1.188, 2026-09-20.
    #
    # A host with no pick helper, which is every offline view that does not supply one, picks
    # nothing.
    def face_path(view, x, y)
      first_path(view, x, y, Sketchup::Face)
    end

    # The pick square's side, in pixels (physical before SketchUp 2025, logical from it), that a tool picking
    # lines passes so a line a few pixels off the pointer still picks. The API documents no value for its
    # default aperture of 0. PROVISIONAL: the native Select tool's reach is owed to a host measurement, and
    # this value is set to match it then.
    LINE_APERTURE = 10

    # The same for an Edge: the first picked path ending in an Edge, with the active path prepended, or
    # nil when the pointer is over no Edge. A Face under the pointer is skipped, as `face_path` skips an
    # Edge, so the two never answer for each other. `aperture` is the pick square's side (0, the host's
    # default, unless the tool asks for more).
    def edge_path(view, x, y, aperture: 0)
      first_path(view, x, y, Sketchup::Edge, aperture)
    end

    # Every picked path ending in an Edge, best first, each with the active path prepended; empty when the
    # pointer is over none. With an aperture the host reports several Edges in one pick, and its order is not
    # nearness: a pick at a drawing's origin listed first an Edge starting 3 in away (context/SKETCHUP_HOST_BEHAVIOR.md,
    # the CAD import notes). A tool that wants the end under the pointer measures each candidate itself.
    def edge_paths(view, x, y, aperture: 0)
      kind_paths(view, x, y, Sketchup::Edge, aperture)
    end

    # The same single native pick, plus the camera ray's intersection with that Face's world
    # plane. This answers which Face the pointer is over; an InputPoint does a second pick that can
    # choose a nearby edge or another occurrence, so a tool that wants inference takes only the point
    # from one (Windows' Place). The point remains in native inches, like every SDK Point3d.
    def face_point(view, x, y)
      path = face_path(view, x, y)
      return nil unless path && view.respond_to?(:pickray)

      transform = path[0...-1].reduce(Geom::Transformation.new) do |carried, entity|
        carried * entity.transformation
      end
      face = path.last
      origin = face.outer_loop.vertices.first.position.transform(transform)
      inverse = transform.inverse.to_a
      normal = [0, 4, 8].map do |offset|
        inverse[offset] * face.normal.x + inverse[offset + 1] * face.normal.y + inverse[offset + 2] * face.normal.z
      end
      ray_origin, direction = view.pickray(x, y)
      denominator = Vector3.dot(normal, coordinates(direction))
      return nil if denominator.abs < 1.0e-12

      distance = Vector3.dot(normal, Vector3.subtract(coordinates(origin), coordinates(ray_origin))) / denominator
      return nil if distance.negative?

      point = coordinates(ray_origin).zip(coordinates(direction)).map { |a, b| a + b * distance }
      { :path => path, :point => Geom::Point3d.new(*point) }
    end

    def coordinates(vector)
      [vector.x.to_f, vector.y.to_f, vector.z.to_f]
    end

    def first_path(view, x, y, kind, aperture = 0)
      kind_paths(view, x, y, kind, aperture, :first => true).first
    end

    # Picked paths whose leaf is a `kind`, best first, each with the active path prepended.
    def kind_paths(view, x, y, kind, aperture, first: false)
      helper = view.respond_to?(:pick_helper) ? view.pick_helper : nil
      return [] unless helper

      count = (aperture.positive? ? helper.do_pick(x, y, aperture) : helper.do_pick(x, y)).to_i
      context = view.respond_to?(:model) ? Array(view.model.active_path) : []
      found = []
      (0...count).each do |index|
        path = Array(helper.path_at(index))
        next unless path.last.is_a?(kind)

        found << (context + path)
        break if first
      end
      found
    end
    private_class_method :coordinates, :first_path, :kind_paths
  end
end
