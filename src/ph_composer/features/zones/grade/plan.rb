# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # Which walls a grade cuts, which it leaves wholly Ground or Outdoors, and why any is left whole: the answer
      # of `ph_composer.zones.grade.plan`. Reads only, over the active Building Version.
      #
      # A wall is a Face of type Wall whose boundary is Outdoors or Ground, in the checked Zones or in every
      # Zone. The geometry is the pure WallLine and Pieces; this module reads the Model into them, and checks
      # what only the Model knows: a lock on the way, a glued component reaching below the line, and another
      # Zone touching the wall. Those checks apply to a wall the split would change; one that already matches
      # the grade is reported as it stands.
      module Plan
        QUERY = "#{FEATURE_ID}.grade.plan"
        # The Floors below grade a reply lists; `floors_below_total` counts them all.
        FLOORS_LISTED = 50
        WALL_BOUNDARIES = %w[Outdoors Ground].freeze
        RESULT_BOUNDARY = { "ground" => "Ground", "outdoors" => "Outdoors", "exempt" => "Outdoors" }.freeze
        # Each reason a wall is left whole, with what the user can do about it.
        REASONS = {
          "grade.component_below" => "A window or other glued component reaches below grade. Draw the window well " \
                                     "into the surface, or leave the wall out.",
          "grade.touches_zone" => "This wall touches another Zone. Run Solve first.",
          "grade.surface_missing" => "The surface does not reach this wall. Extend the surface.",
          "grade.surface_ambiguous" => "The surface has two heights at this wall. Remove the overlap.",
          "grade.wall_leans" => "This wall leans, and the grade is a drawn surface. Use a height, or draw the line " \
                                "by hand.",
          "grade.wall_hole" => "The grade crosses a hole in this wall. Draw the line by hand.",
          "grade.line_assigned" => "An Edge of the old grade line carries a record. Clear it from the old grade " \
                                   "line first."
        }.freeze
        LINE_REASONS = { :surface_missing => "grade.surface_missing", :surface_ambiguous => "grade.surface_ambiguous",
                         :wall_leans => "grade.wall_leans" }.freeze
        # What copying a wall's extension data to a new piece can refuse with (Records::Extension.copy_data).
        COPY_REFUSALS = (%w[copy.rule_missing] + Refuses::METADATA).freeze
        # What removing a Face id can refuse with (Records::Engine#check_identity_removal!): a record names it, or
        # data whose references cannot be read may.
        REMOVAL_REFUSALS = (%w[reference.in_use] + COPY_REFUSALS).freeze
        PIECE_RESULTS = { :below => "ground", :above => "outdoors", :cut => "cut" }.freeze
        # The result a piece of an earlier cut has while it is still wholly on its own side of the line.
        SIDE_RESULTS = { "below" => "ground", "above" => "outdoors" }.freeze
        # How near a piece's corner must lie to the planned one for the piece to stand: the host's coincidence
        # tolerance, so a grade that moved by any drawn amount cuts again.
        TRACE_TOLERANCE_M = Adjacency::POINT_TOLERANCE_M
        # Even a contact too shallow to report in Solve must keep a grade cut off this wall.
        TOUCH_TOLERANCES = { :ignore_shallow => false, :plane_tolerance_m => Adjacency::PLANE_TOLERANCE_M,
                             :angle_tolerance_degrees => Adjacency::NORMAL_ANGLE_TOLERANCE_DEGREES,
                             :point_tolerance_m => Adjacency::POINT_TOLERANCE_M }.freeze

        # One wall read from the Model: its occurrence, record and world geometry (FaceGeometry::Snapshot). A wall
        # joined from the pieces of an earlier cut (JoinedWalls) has the joined geometry, its first piece's
        # occurrence and record, the pieces as `members` and the Edges of the old line between them as
        # `line_edges`.
        Wall = Struct.new(:occurrence, :record, :geometry, :members, :line_edges, keyword_init: true) do
          def key
            occurrence.zone.path + occurrence.path
          end

          def boundary
            record.fetch("boundary_condition")
          end

          def joined?
            !members.nil?
          end

          # The Faces the wall is now: itself, or each piece joined into it.
          def faces
            members || [self]
          end

          def reference
            occurrence.reference(record.fetch("id"))
          end
        end

        # What every wall's checks share, read once per query: the other Zones' Faces, the Groups' children, and
        # the extension catalog and record engine a copy of extension data is checked against.
        Lookups = Struct.new(:neighbours, :children, :catalog, :engine, keyword_init: true)

        # A glued component beside a wall, with its box's eight corners in the wall's [u, w] metres.
        Component = Struct.new(:instance, :corners_uw, keyword_init: true)

        # What a split would do to one wall. `reason` is { code, message } for a wall left whole, else nil; `line`
        # the WallLine::Result it was cut by and `pieces` the Pieces::Result of the cut, when there are. A joined
        # wall that changes has `sources` too: whose record each new piece takes (Rejoin::Source).
        Outcome = Struct.new(:wall, :result, :changes, :reason, :below_area_m2, :above_area_m2, :line_m, :line,
                             :pieces, :sources, keyword_init: true) do
          def left(code, message)
            Outcome.new(**to_h, :result => "left", :changes => false,
                                :reason => { "code" => code, "message" => message })
          end

          def row
            { "reference" => wall.reference, "zone_name" => wall.occurrence.zone.record.fetch("name"),
              "result" => result, "changes" => changes, "reason" => reason, "below_area_m2" => below_area_m2,
              "above_area_m2" => above_area_m2, "line_m" => line_m,
              "joins" => wall.joined? ? wall.faces.map(&:reference) : nil }
          end
        end

        # Every wall's Outcome in path order, the Floors below grade and the count of unclassified Faces: what
        # `plan` pages and `split` writes.
        Reading = Struct.new(:outcomes, :floors_below, :unclassified, keyword_init: true)

        module_function

        def call(request, params)
          reading = read(request, params)
          outcomes = reading.outcomes
          results = params["results"]
          listed = results ? outcomes.select { |outcome| results.include?(outcome.result) } : outcomes
          page, next_cursor = Pages.slice(request, QUERY, listed, :key => ->(outcome) { outcome.wall.key })
          { "summary" => summary(outcomes, reading.floors_below, reading.unclassified),
            "walls" => page.map(&:row), "next_cursor" => next_cursor, "total" => listed.length }
        end

        def read(request, params)
          scope = request.scope
          surface = surface_for(scope, params.fetch("grade"))
          index = Zones::Index.new(scope)
          zones = selected_zones(scope, params["zones"], index)
          walls, floors, unclassified = read_faces(zones, index)
          walls = JoinedWalls.call(walls)
          exempt = face_keys(scope, params.fetch("exempt", []), index)
          included = face_keys(scope, params.fetch("include", []), index)
          check_references!(walls, exempt, included)
          lookups = Lookups.new(:neighbours => Neighbours.new(index), :children => ChildLookup.new,
                                :catalog => request.registry.catalog, :engine => request.engine)
          planned = walls.map { |wall| [wall, outcomes(wall, surface, exempt, included, lookups)] }
          outcomes = check_healed_edges(planned)
          Reading.new(:outcomes => outcomes, :floors_below => floors_below(floors, surface),
                      :unclassified => unclassified)
        end

        # The grade as a Surface: one height, or the surface at the selected paths.
        def surface_for(scope, grade)
          if grade.keys == ["height_m"]
            Surface.flat(grade.fetch("height_m").to_f)
          elsif grade.keys == ["surface"]
            SelectedSurface.read(scope, grade.fetch("surface"))
          else
            raise CodedError.new("validation.failed", "Give the grade as either height_m or surface.")
          end
        end

        # The checked Zones, each resolved by its reference, or every Zone when none is checked.
        def selected_zones(scope, references, index)
          zones = Occurrences.zones(scope, :index => index)
          return zones if references.nil? || references.empty?

          paths = references.map { |reference| Occurrences.resolve_zone(scope, reference, :index => index).path }
          zones.select { |zone| paths.include?(zone.path) }
        end

        # The selected Zones' walls in path order, their Outdoors Floors, and how many Faces are unclassified.
        def read_faces(zones, index)
          walls = []
          floors = []
          unclassified = 0
          zones.each do |zone|
            Occurrences.faces(zone, :index => index).each do |occurrence|
              record = Occurrences.face_record(occurrence.entity)
              if record.nil? || !record["face_type"] || !record["boundary_condition"]
                unclassified += 1
              elsif record["face_type"] == "Wall" && WALL_BOUNDARIES.include?(record["boundary_condition"])
                walls << Wall.new(:occurrence => occurrence, :record => record,
                                  :geometry => FaceCapture.call(occurrence.entity, occurrence.transform))
              elsif record["face_type"] == "Floor" && record["boundary_condition"] == "Outdoors"
                floors << [occurrence, record]
              end
            end
          end
          [walls.sort_by(&:key), floors, unclassified]
        end

        def face_keys(scope, references, index)
          references.map do |reference|
            occurrence = Occurrences.resolve_face(scope, reference, :index => index)
            occurrence.zone.path + occurrence.path
          end
        end

        def check_references!(walls, exempt, included)
          keys = walls.flat_map(&:faces).map(&:key)
          unless (exempt + included - keys).empty?
            raise CodedError.new("validation.failed", "A wall to leave out or take back is not an Outdoors or " \
                                                      "Ground wall of these Zones.")
          end
          return if (exempt & included).empty?

          raise CodedError.new("validation.failed", "A wall cannot be both left out and taken back.")
        end

        # The wall's Outcome(s) after independent per-wall blockers, before cross-wall healed-edge checks.
        def outcomes(wall, surface, exempt, included, lookups)
          return joined_outcomes(wall, surface, exempt, lookups) if wall.joined?

          planned = if exempt.include?(wall.key) || (wall.record.dig("grade", "exempt") && !included.include?(wall.key))
                      exempt_outcome(wall)
                    else
                      cut_outcome(wall, surface)
                    end
          return [planned] unless planned.changes

          reason = blocker(wall, planned, lookups)
          [reason ? planned.left(*reason) : planned]
        end

        def joined_outcomes(wall, surface, exempt, lookups)
          if wall.faces.any? { |piece| exempt.include?(piece.key) }
            planned = exempt_outcome(wall)
          else
            planned = cut_outcome(wall, surface)
            return wall.faces.map { |piece| standing_outcome(piece) } if stands?(wall, planned)
            return [planned] unless planned.changes
          end
          planned = with_sources(wall, planned)
          reason = blocker(wall, planned, lookups)
          [reason ? planned.left(*reason) : planned]
        end

        # Checks perimeter-edge healing only against the seams still scheduled for erasure after independent
        # blockers have kept refused walls' seams in place.
        def check_healed_edges(planned)
          erased_edges = planned.flat_map do |wall, list|
            wall.joined? && list.any?(&:changes) ? wall.line_edges : []
          end
          planned.flat_map do |wall, list|
            next list unless wall.joined?

            list.map do |outcome|
              if outcome.changes && JoinedWalls.healed_edge_conflict?(wall, :erased_edges => erased_edges)
                outcome.left("grade.line_assigned", JoinedWalls::HEALED_CONFLICT_MESSAGE)
              else
                outcome
              end
            end
          end
        end

        # The Face's loops in the wall's [u, w].
        def projected(geometry, basis)
          geometry.loops_m.map { |loop| loop.map { |point| basis.project(point) } }
        end

        # Whether the joined wall's planned cut traces its pieces as they are: on each side, every planned shape
        # is exactly one piece on that side by its corners, every piece is one shape, and each has its side's
        # boundary.
        def stands?(wall, planned)
          return false unless planned.result == "cut"

          basis = planned.line.basis
          { "below" => planned.pieces.below, "above" => planned.pieces.above }.all? do |side, shapes|
            pieces = wall.faces.select { |piece| piece.record.dig("grade", "side") == side }
            pieces.length == shapes.length &&
              pieces.all? do |piece|
                piece.boundary == RESULT_BOUNDARY.fetch(SIDE_RESULTS.fetch(side)) &&
                  (side != "below" || !piece.record.key?("opaque_shading_factor"))
              end &&
              shapes.all? do |loops_uw|
                loops_m = loops_uw.map { |loop| loop.map { |point| basis.unproject(point) } }
                pieces.count { |piece| FaceGeometry.traces_loops?(piece.geometry, loops_m, TRACE_TOLERANCE_M) } == 1
              end
          end
        end

        # A piece of an earlier cut that stands: wholly on its side, changing nothing.
        def standing_outcome(piece)
          below = piece.record.dig("grade", "side") == "below"
          area_m2 = piece.geometry.area_m2
          Outcome.new(:wall => piece, :result => below ? "ground" : "outdoors", :changes => false,
                      :below_area_m2 => below ? area_m2 : 0.0, :above_area_m2 => below ? 0.0 : area_m2,
                      :line_m => 0.0)
        end

        # A joined wall's outcome with the record each new piece takes. A wall left out is one piece above, in a
        # line with no points.
        def with_sources(wall, planned)
          if planned.result == "exempt"
            basis = WallLine.basis(wall.geometry.normal, wall.geometry.outer_loop.first)
            line = WallLine::Result.new(:status => :ok, :basis => basis, :points => [])
            whole = Pieces::Result.new(:kind => :above, :below => [], :above => [projected(wall.geometry, basis)])
            planned = Outcome.new(**planned.to_h, :line => line, :pieces => whole)
          end
          basis = planned.line.basis
          members = wall.faces.map do |piece|
            side = piece.record.dig("grade", "side")
            Rejoin::Member.new(:side => side, :loops_uw => projected(piece.geometry, basis))
          end
          Outcome.new(**planned.to_h, :sources => Rejoin.sources(planned.pieces.below, planned.pieces.above, members))
        end

        # A wall left out stays whole and Outdoors; it changes when it is not Outdoors or not yet marked.
        def exempt_outcome(wall)
          changes = wall.boundary != "Outdoors" || wall.record["grade"] != { "exempt" => true }
          Outcome.new(:wall => wall, :result => "exempt", :changes => changes, :below_area_m2 => 0.0,
                      :above_area_m2 => wall.geometry.area_m2, :line_m => 0.0)
        end

        def cut_outcome(wall, surface)
          geometry = wall.geometry
          line = WallLine.call(:loops_m => geometry.loops_m, :normal => geometry.normal, :surface => surface)
          unless line.ok?
            code = LINE_REASONS.fetch(line.status)
            return Outcome.new(:wall => wall, :result => "left", :changes => false,
                               :reason => { "code" => code, "message" => REASONS.fetch(code) })
          end

          pieces = Pieces.call(geometry.loops_m.map { |loop| loop.map { |point| line.basis.project(point) } },
                               line.points)
          areas = { :below_area_m2 => pieces.below_area_m2, :above_area_m2 => pieces.above_area_m2,
                    :line_m => pieces.line_m }
          if pieces.kind == :hole_crossed
            return Outcome.new(:wall => wall, :result => "left", :changes => false,
                               :reason => { "code" => "grade.wall_hole",
                                            "message" => REASONS.fetch("grade.wall_hole") }, **areas)
          end

          result = PIECE_RESULTS.fetch(pieces.kind)
          # A wall taken back from being left out changes too: its mark is removed. Joining pieces is a change.
          # A wholly Ground wall carrying a stale opaque_shading_factor is cleaned up too.
          stale_shading = result == "ground" && wall.record.key?("opaque_shading_factor")
          changes = wall.joined? || result == "cut" || wall.boundary != RESULT_BOUNDARY.fetch(result) ||
                    wall.record.dig("grade", "exempt") == true || stale_shading
          Outcome.new(:wall => wall, :result => result, :changes => changes, :line => line, :pieces => pieces, **areas)
        end

        # Why a wall the split would change must be left whole, as [code, message], or nil.
        def blocker(wall, planned, lookups)
          refusal = Occurrences.write_refusal(wall.occurrence, :children => lookups.children)
          return [refusal.fetch("code"), refusal.fetch("message")] if refusal
          if (%w[cut ground].include?(planned.result) && component_below?(wall, planned.line)) ||
             ((planned.result == "cut" || wall.joined?) && component_unplaced?(wall, planned))
            return ["grade.component_below", REASONS.fetch("grade.component_below")]
          end
          return ["grade.touches_zone", REASONS.fetch("grade.touches_zone")] if lookups.neighbours.touch?(wall)

          if wall.joined? && JoinedWalls.seam_assigned?(wall)
            return ["grade.line_assigned", REASONS.fetch("grade.line_assigned")]
          end

          if planned.result == "cut"
            refusal = wall.faces.lazy.filter_map { |piece| copy_refusal(piece, lookups) }.first
            return refusal if refusal
          end
          wall.joined? ? removal_refusal(wall, planned, lookups) : nil
        end

        # Joining gives each old piece's Face id to at most one new piece. An id no new piece keeps goes, as Solve
        # removes one, and a record that names it, or may, leaves the wall in its pieces, as [code, message].
        def removal_refusal(wall, planned, lookups)
          kept = planned.sources.select(&:keeps_id).map(&:member)
          wall.faces.each_with_index do |piece, index|
            next if kept.include?(index)

            lookups.engine.check_identity_removal!(Faces::REFERENCE_KIND, piece.record.fetch("id"))
          end
          nil
        rescue CodedError => error
          raise unless REMOVAL_REFUSALS.include?(error.code)

          [error.code, "#{error.message} Its pieces are kept as they are until that reference is removed."]
        end

        # A cut gives every piece but one a new Face id and a copy of the wall's extension data. Data that cannot
        # be copied safely, or names a record that cannot be found, leaves the wall whole, as [code, message]: one
        # wall's data does not stop the run. The copy is tried with the wall's own id, as the split makes it.
        def copy_refusal(wall, lookups)
          record = wall.record
          id = record.fetch("id")
          Records::Extension.copy_data(record.fetch("extension_data", {}), lookups.catalog, "Face", id, { id => id },
                                       :engine => lookups.engine)
          nil
        rescue CodedError => error
          raise unless COPY_REFUSALS.include?(error.code)

          [error.code, "#{error.message} Leave the wall out, or correct or install the extension that owns the data."]
        end

        # Whether a glued component on the wall reaches below the line, read in the wall's plane: the bottom of
        # its box against the line's highest point across the box's width, so a crest between its sides counts.
        def component_below?(wall, line)
          components_on(wall, line.basis).any? do |component|
            u_min, u_max = component.corners_uw.map(&:first).minmax
            component.corners_uw.map(&:last).min < WallLine.highest_between(line.points, u_min, u_max) -
                                                   HEIGHT_TOLERANCE_M
          end
        end

        # Whether a component glued to the wall itself, or to a piece joined into it, lies on no piece above the
        # line, so the split could not say which piece it belongs to. The host would leave it on the original Face,
        # which may become Ground.
        def component_unplaced?(wall, planned)
          faces = wall.faces.map { |piece| piece.occurrence.entity }
          components_on(wall, planned.line.basis).any? do |component|
            faces.include?(component.instance.glued_to) && holding_shape(planned.pieces.above, component).nil?
          end
        end

        # The index of the shape (its loops in [u, w], outer first) that holds the middle of the component's box, or
        # nil.
        def holding_shape(shapes, component)
          middle = component.corners_uw.transpose.map { |values| (values.min + values.max) / 2.0 }
          shapes.index do |(outer, *holes)|
            inside?(outer, middle) && holes.none? { |hole| inside?(hole, middle) }
          end
        end

        # The glued components on a wall, each with its box's corners in the wall's [u, w] (`basis`).
        #
        # Glue is not trusted to name the wall: after a native split a component stays glued to the original
        # Face even when it lies on the new one (context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue and edge
        # attributes"). So every glued component beside the wall counts whose box the wall's plane passes
        # through and whose outline meets the wall's in that plane.
        def components_on(wall, basis)
          occurrence = wall.occurrence
          outline = wall.geometry.outer_loop.map { |point| basis.project(point) }
          occurrence.entities.to_a.grep(Sketchup::ComponentInstance).filter_map do |instance|
            next unless instance.glued_to

            transform = occurrence.transform * instance.transformation
            bounds = instance.definition.bounds
            world = (0..7).map { |corner| FaceCapture.point_m(bounds.corner(corner).transform(transform)) }
            next unless on_plane?(world, wall.geometry)

            corners = world.map { |point| basis.project(point) }
            Component.new(:instance => instance, :corners_uw => corners) if overlap?(corners, outline)
          end
        end

        # Whether the wall's plane passes through the box whose world corners are given, or touches it.
        def on_plane?(corners, geometry)
          distances = corners.map { |point| Vector3.dot(geometry.normal, point) - geometry.plane_offset_m }
          distances.min <= HEIGHT_TOLERANCE_M && distances.max >= -HEIGHT_TOLERANCE_M
        end

        # Whether the box round `corners` meets the wall's `outline` in the wall's plane, by more than the
        # tolerance: a corner of one inside the other, or an edge of one across an edge of the other.
        def overlap?(corners, outline)
          u_min, u_max = corners.map(&:first).minmax
          w_min, w_max = corners.map(&:last).minmax
          # A box no wider than the tolerance in the wall's plane, such as a flat component seen edge on from a wall
          # it stands across, meets nothing.
          return false if [u_max - u_min, w_max - w_min].min <= 2 * HEIGHT_TOLERANCE_M

          box = [[u_min, w_min], [u_max, w_min], [u_max, w_max], [u_min, w_max]].map do |u_m, w_m|
            [u_m.clamp(u_min + HEIGHT_TOLERANCE_M, u_max - HEIGHT_TOLERANCE_M),
             w_m.clamp(w_min + HEIGHT_TOLERANCE_M, w_max - HEIGHT_TOLERANCE_M)]
          end
          box.any? { |point| inside?(outline, point) } || outline.any? { |point| inside?(box, point) } ||
            sides(box).any? { |side| sides(outline).any? { |other| cross?(side, other) } }
        end

        def sides(loop)
          loop.zip(loop.rotate)
        end

        # Even-odd: whether `point` lies inside the closed `loop` of [u, w] points.
        def inside?(loop, (u_m, w_m))
          sides(loop).count do |(u0, w0), (u1, w1)|
            (w0 > w_m) != (w1 > w_m) && u_m < u0 + ((w_m - w0) * (u1 - u0) / (w1 - w0))
          end.odd?
        end

        # Whether two segments cross at a point inside both.
        def cross?((a, b), (c, d))
          turn = ->(p, q, r) { ((q[0] - p[0]) * (r[1] - p[1])) - ((q[1] - p[1]) * (r[0] - p[0])) }
          turn.call(a, b, c) * turn.call(a, b, d) < 0.0 && turn.call(c, d, a) * turn.call(c, d, b) < 0.0
        end

        # Outdoors Floors wholly below grade, which the split reports and does not change. A Floor the surface
        # does not reach is not reported. Its corners and the middle of each triangle of its mesh are read, so a
        # pit or a gap in the surface under the middle of a Floor is seen as well as one at a corner.
        def floors_below(floors, surface)
          floors.filter_map do |occurrence, record|
            points = floor_points(occurrence)
            below = points.all? do |x_m, y_m, z_m|
              heights = surface.heights_at(x_m, y_m)
              !heights.empty? && z_m < heights.min - HEIGHT_TOLERANCE_M
            end
            occurrence.reference(record.fetch("id")) if below
          end
        end

        # The Floor's outer corners, the middle of each triangle the host draws it with, and the middle of its
        # corners where that lies on the Floor, not in a hole of it, in world metres.
        def floor_points(occurrence)
          transform = occurrence.transform
          mesh = occurrence.entity.mesh(0)
          middles = mesh.polygons.map do |polygon|
            middle(polygon.map { |index| FaceCapture.point_m(mesh.point_at(index.abs).transform(transform)) })
          end
          outer, *holes = FaceCapture.measure(occurrence.entity, transform).loops_m
          centre = middle(outer)
          on_floor = inside?(plan_loop(outer), centre.first(2)) &&
                     holes.none? { |hole| inside?(plan_loop(hole), centre.first(2)) }
          outer + middles + (on_floor ? [centre] : [])
        end

        def plan_loop(loop)
          loop.map { |point| point.first(2) }
        end

        def middle(points)
          points.transpose.map { |values| values.sum / values.length }
        end

        def summary(outcomes, floors, unclassified)
          counts = %w[cut ground outdoors exempt left].to_h do |result|
            [result, outcomes.count { |outcome| outcome.result == result }]
          end
          boundary_changes = outcomes.count do |outcome|
            boundary = RESULT_BOUNDARY[outcome.result]
            boundary && outcome.wall.faces.any? { |piece| piece.boundary != boundary }
          end
          counts.merge("changes" => outcomes.count(&:changes), "boundary_changes" => boundary_changes,
                       "ground_wall_area_m2" => ground_area_m2(outcomes),
                       "unclassified" => unclassified, "floors_below" => floors.first(FLOORS_LISTED),
                       "floors_below_total" => floors.length)
        end

        # The Ground wall area after the split: what is cut off below, the walls wholly Ground, and the walls left
        # whole that are Ground already.
        def ground_area_m2(outcomes)
          outcomes.sum do |outcome|
            case outcome.result
            when "cut", "ground" then outcome.below_area_m2
            when "left"
              outcome.wall.faces.select { |piece| piece.boundary == "Ground" }.sum { |piece| piece.geometry.area_m2 }
            else 0.0
            end
          end
        end

        # Every Face of every Zone, by its box, for the one question a wall asks: does another Zone touch it.
        # Read the first time a wall asks, once per query.
        class Neighbours
          def initialize(index)
            @index = index
          end

          def touch?(wall)
            box = box3(wall.geometry.loops_m.first)
            grid.near(box.first(4)).any? do |zone_path, geometry, face_box|
              next false if zone_path == wall.occurrence.zone.path || face_box[4] > box[5] || box[4] > face_box[5]

              Overlap.between(wall.geometry, geometry, **TOUCH_TOLERANCES).kind != :none
            end
          end

          private

          def grid
            @grid ||= begin
              entries = @index.zones.flat_map do |zone|
                @index.faces(zone).map do |occurrence|
                  geometry = FaceCapture.call(occurrence.entity, occurrence.transform)
                  box = box3(geometry.outer_loop)
                  [[zone.path, geometry, box], box.first(4)]
                end
              end
              PlanGrid.new(entries, :cell_m => 5.0)
            end
          end

          # [x_min, y_min, x_max, y_max, z_min, z_max], widened by the point tolerance.
          def box3(points)
            margin = Adjacency::POINT_TOLERANCE_M
            zs = points.map { |point| point[2] }
            PlanGrid.box(points, margin) + [zs.min - margin, zs.max + margin]
          end
        end
      end
    end
  end
end
