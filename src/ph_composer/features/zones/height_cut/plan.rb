# frozen_string_literal: true

module PhComposer
  module Zones
    module HeightCut
      # Reads chosen walls from the Model and plans cutting, moving or removing horizontal construction cuts
      # while preserving each wall's boundary condition, Assembly and data.
      module Plan
        WALL_BOUNDARIES = Faces::ASSIGNABLE_BOUNDARIES
        REASONS = {
          "face.cut_component_crossed" => "A window or other glued component crosses the cut height. Move the " \
                                          "cut height above or below it.",
          "face.cut_touches_zone" => "This wall touches another Zone. Run Solve first.",
          "face.cut_wall_hole" => "The cut height crosses a hole in this wall. Draw the line by hand.",
          "face.cut_wall_level" => "This wall is too near level to cut at a height.",
          "face.cut_line_assigned" => "An Edge of the old cut line carries a record. Clear it from the old cut " \
                                      "line first."
        }.freeze
        TRACE_TOLERANCE_M = Adjacency::POINT_TOLERANCE_M
        REMOVAL_REFUSALS = Grade::Plan::REMOVAL_REFUSALS

        # What a run would do to one chosen wall (or joined earlier height cut).
        Outcome = Struct.new(:wall, :result, :changes, :reason, :piece_count, :line_m, :cut, :sources,
                             :keyword_init => true) do
          def left(code, message)
            Outcome.new(**to_h, :result => "left", :changes => false, :piece_count => wall.faces.length,
                                :reason => { "code" => code, "message" => message })
          end

          def row
            { "reference" => wall.reference, "zone_name" => wall.occurrence.zone.record.fetch("name"),
              "result" => result, "changes" => changes, "reason" => reason, "piece_count" => piece_count,
              "line_m" => line_m, "joins" => wall.joined? ? wall.faces.map(&:reference) : nil }
          end
        end

        module_function

        def read(request, params)
          heights_m = parse_heights!(params)
          scope = request.scope
          index = Zones::Index.new(scope)
          walls = resolve_walls(scope, params.fetch("faces"), index)
          lookups = Grade::Plan::Lookups.new(:neighbours => Grade::Plan::Neighbours.new(index),
                                             :children => ChildLookup.new,
                                             :catalog => request.registry.catalog,
                                             :engine => request.engine)
          planned = walls.map { |wall| [wall, plan_wall(wall, heights_m, lookups)] }
          check_healed_edges(planned)
        end

        # Validates `height_m` vs `heights_m` and returns a sorted array of distinct cut heights in metres.
        def parse_heights!(params)
          has_one = params.key?("height_m")
          has_many = params.key?("heights_m")
          unless has_one ^ has_many
            raise CodedError.new("validation.failed", "Give either height_m or heights_m.")
          end

          raw = if has_one
                  value = params.fetch("height_m")
                  value.nil? ? [] : [value]
                else
                  params.fetch("heights_m")
                end
          heights = raw.map do |item|
            unless item.is_a?(Numeric) && item.to_f.finite?
              raise CodedError.new("validation.failed", "Cut height must be a finite number.")
            end

            item.to_f
          end.sort
          heights.each_cons(2) do |low, high|
            if high - low < Overlap::MINIMUM_WIDTH_M - Grade::ROUNDOFF_M
              raise CodedError.new("validation.failed", "Cut heights must be at least 10 mm apart.")
            end
          end
          heights
        end

        # Resolves chosen Face references, checks each is an eligible Wall, expands any piece of an earlier
        # height cut to its joinable siblings, and returns one Plan::Wall per wall in path order.
        def resolve_walls(scope, references, index)
          chosen = {}
          references.each do |reference|
            occurrence = Occurrences.resolve_face(scope, reference, :index => index)
            record = Occurrences.face_record(occurrence.entity)
            validate_wall!(record)
            key = occurrence.zone.path + occurrence.path
            chosen[key] ||= build_wall(occurrence, record)
          end
          group_joined(chosen.values.sort_by(&:key), index)
        end

        def validate_wall!(record)
          if record.nil? || record["face_type"] != "Wall" || !WALL_BOUNDARIES.include?(record["boundary_condition"])
            raise CodedError.new("validation.failed",
                                 "Only classified Wall Faces with boundary Outdoors, Ground, Adiabatic or " \
                                 "AttachedZone can be cut at a height.")
          end
        end

        def build_wall(occurrence, record)
          Grade::Plan::Wall.new(:occurrence => occurrence, :record => record,
                                :geometry => FaceCapture.call(occurrence.entity, occurrence.transform))
        end

        # Groups chosen pieces that belong to an earlier height cut with all eligible siblings sharing the same
        # `height_cut.cut_id` in the same Zone and parent, replacing each joinable group with one joined Wall.
        def group_joined(walls, index)
          seen_cuts = {}
          result = []
          walls.each do |wall|
            cut_key = cut_key_for(wall)
            unless cut_key
              result << wall
              next
            end
            next if seen_cuts.key?(cut_key)

            siblings = sibling_walls(wall, cut_key, index)
            joined = siblings.length >= 2 ? join_pieces(siblings) : nil
            if joined
              seen_cuts[cut_key] = true
              result << joined
            else
              result << wall
            end
          end
          result.sort_by(&:key)
        end

        def cut_key_for(wall)
          cut_id = wall.record.dig("height_cut", "cut_id")
          return nil unless cut_id

          [wall.occurrence.zone.path, wall.occurrence.path[0...-1], cut_id,
           wall.boundary, wall.record["attached_zone_id"]]
        end

        def sibling_walls(wall, cut_key, index)
          zone = wall.occurrence.zone
          parent_path, cut_id, boundary, attached_zone_id = cut_key[1..4]
          Occurrences.faces(zone, :index => index).filter_map do |occurrence|
            next unless occurrence.path[0...-1] == parent_path

            record = Occurrences.face_record(occurrence.entity)
            next unless record && record["face_type"] == "Wall" &&
                        record["boundary_condition"] == boundary &&
                        record["attached_zone_id"] == attached_zone_id &&
                        record.dig("height_cut", "cut_id") == cut_id

            build_wall(occurrence, record)
          end.sort_by(&:key)
        end

        # Joins siblings only when every shared edge bounds exactly two of them from different bands: a seam
        # shared by two pieces in the same band came from a later native cut and must not be erased.
        def join_pieces(pieces)
          first = pieces.first
          band_by_entity = pieces.each_with_object({}) do |piece, map|
            map[piece.occurrence.entity] = piece.record.dig("height_cut", "band")
          end.compare_by_identity
          edges = FaceSplit.edges_between(pieces.map { |piece| piece.occurrence.entity })
          return nil if edges.empty? || edges.any? do |edge|
            edge.faces.length != 2 || edge.faces.map { |face| band_by_entity[face] }.uniq.length != 2
          end

          loops_m = Grade::Rejoin.outline(pieces.map(&:geometry), Adjacency::POINT_TOLERANCE_M)
          return nil unless loops_m

          Grade::Plan::Wall.new(:occurrence => first.occurrence, :record => first.record,
                                :geometry => FaceGeometry.build(:loops_m => loops_m, :normal => first.geometry.normal),
                                :members => pieces, :line_edges => edges)
        end

        def plan_wall(wall, heights_m, lookups)
          cut = GeometryPure.cut(:loops_m => wall.geometry.loops_m, :normal => wall.geometry.normal,
                                 :heights_m => heights_m)
          if cut.status == :wall_level
            return Outcome.new(:wall => wall, :result => "left", :changes => false,
                               :piece_count => wall.faces.length, :line_m => nil,
                               :reason => reason("face.cut_wall_level"))
          end
          if cut.status == :hole_crossed
            return Outcome.new(:wall => wall, :result => "left", :changes => false,
                               :piece_count => wall.faces.length, :line_m => nil,
                               :reason => reason("face.cut_wall_hole"))
          end

          planned = initial_outcome(wall, cut)
          return planned unless planned.changes

          refusal = blocker(wall, planned, lookups)
          refusal ? planned.left(*refusal) : planned
        end

        # Checks perimeter-edge healing only against the seams still scheduled for erasure after independent
        # blockers have kept refused walls' seams in place.
        def check_healed_edges(planned)
          erased_edges = planned.flat_map { |wall, outcome| wall.joined? && outcome.changes ? wall.line_edges : [] }
          planned.map do |wall, outcome|
            if wall.joined? && outcome.changes &&
               Grade::JoinedWalls.healed_edge_conflict?(wall, :erased_edges => erased_edges)
              outcome.left("face.cut_line_assigned", Grade::JoinedWalls::HEALED_CONFLICT_MESSAGE)
            else
              outcome
            end
          end
        end

        def initial_outcome(wall, cut)
          if wall.joined?
            band_map = normalized_bands(wall)
            if cut.status == :cut && stands?(wall, cut, band_map)
              return Outcome.new(:wall => wall, :result => "unchanged", :changes => false,
                                 :piece_count => wall.faces.length, :line_m => cut.line_m, :cut => cut)
            end
            result = cut.status == :cut ? "cut" : "joined"
            members = wall.faces.map do |piece|
              GeometryPure::Member.new(:band => band_map.fetch(piece.record.dig("height_cut", "band")),
                                       :loops_uw => Grade::Plan.projected(piece.geometry, cut.basis))
            end
            return Outcome.new(:wall => wall, :result => result, :changes => true,
                               :piece_count => cut.shapes.length, :line_m => cut.line_m, :cut => cut,
                               :sources => GeometryPure.sources(cut.shapes, members))
          end

          if cut.status == :whole
            return Outcome.new(:wall => wall, :result => "unchanged", :changes => false,
                               :piece_count => 1, :line_m => 0.0, :cut => cut)
          end

          Outcome.new(:wall => wall, :result => "cut", :changes => true,
                      :piece_count => cut.shapes.length, :line_m => cut.line_m, :cut => cut)
        end

        # Maps the retained siblings' stored band numbers to 0, 1, ... in order, so a subset left behind after
        # another band changed boundary (for example, band 0 becoming Ground leaving bands 1 and 2) compares
        # cleanly against newly numbered bands 0 and 1.
        def normalized_bands(wall)
          wall.faces.map { |piece| piece.record.dig("height_cut", "band") }.uniq.sort
              .each_with_index.to_h
        end

        # Whether the joined wall's existing pieces already trace the planned cut shapes by corners with
        # matching normalized band indices, so repeating the same height(s) changes nothing.
        def stands?(wall, cut, band_map)
          return false unless wall.faces.length == cut.shapes.length

          basis = cut.basis
          cut.shapes.group_by(&:band).all? do |band, shapes|
            pieces = wall.faces.select { |piece| band_map.fetch(piece.record.dig("height_cut", "band")) == band }
            pieces.length == shapes.length && shapes.all? do |shape|
              loops_m = shape.loops_uw.map { |loop| loop.map { |point| basis.unproject(point) } }
              pieces.count { |piece| FaceGeometry.traces_loops?(piece.geometry, loops_m, TRACE_TOLERANCE_M) } == 1
            end
          end
        end

        def blocker(wall, planned, lookups)
          refusal = Occurrences.write_refusal(wall.occurrence, :children => lookups.children)
          return [refusal.fetch("code"), refusal.fetch("message")] if refusal
          if component_blocked?(wall, planned)
            return ["face.cut_component_crossed", REASONS.fetch("face.cut_component_crossed")]
          end
          return ["face.cut_touches_zone", REASONS.fetch("face.cut_touches_zone")] if lookups.neighbours.touch?(wall)

          if wall.joined? && Grade::JoinedWalls.seam_assigned?(wall)
            return ["face.cut_line_assigned", REASONS.fetch("face.cut_line_assigned")]
          end

          if planned.result == "cut"
            copy_err = wall.faces.lazy.filter_map { |piece| Grade::Plan.copy_refusal(piece, lookups) }.first
            return copy_err if copy_err
          end
          wall.joined? ? removal_refusal(wall, planned, lookups) : nil
        end

        # A glued component on the wall blocks the cut if it crosses any cut line, or if it is glued to one of
        # the wall's Faces and its box middle lies on no planned piece.
        def component_blocked?(wall, planned)
          cut = planned.cut
          faces = wall.faces.map { |piece| piece.occurrence.entity }
          shapes_uw = cut.shapes.map(&:loops_uw)
          Grade::Plan.components_on(wall, cut.basis).any? do |component|
            GeometryPure.crosses_heights?(component.corners_uw, cut.cut_lines_w) ||
              (faces.include?(component.instance.glued_to) && Grade::Plan.holding_shape(shapes_uw, component).nil?)
          end
        end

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

        def summary(outcomes)
          counts = Schema::RESULTS.to_h { |result| [result, outcomes.count { |outcome| outcome.result == result }] }
          counts.merge("changes" => outcomes.count(&:changes))
        end

        def reason(code)
          { "code" => code, "message" => REASONS.fetch(code) }
        end
      end
    end
  end
end
