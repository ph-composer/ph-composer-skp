# frozen_string_literal: true

require_relative "batch"
require_relative "identity_step"
require_relative "move_step"
require_relative "mutation_scope"
require_relative "read_context"
require_relative "../placement/offsets"
require_relative "../placement/plane"
require_relative "../placement/polygons"

module PhComposer
  module Windows
    module Units
      # Moves placed Windows on the Faces that host them, by their own anchors. Each keeps its instance, so its
      # id, record, name and definition stay, and it keeps its direction: it only slides in its Face's plane.
      module Move
        ACTION = "#{FEATURE_ID}.units.move"
        # A shorter slide than this is the place the Window already has.
        AT_REST_M = 1e-6

        module_function

        # `moves` are `{ "unit" => reference, "offsets" => { "x_m", "y_m" } }`, all or none.
        def run(request, proposal, moves:)
          Mutation.prepare(request, proposal)
          reads = ReadContext.new(request)
          paths = moves.map { |move| move.dig("unit", "entity_path") }
          repeated = paths.tally.select { |_path, count| count > 1 }
          index = reads.occurrences.group_by(&:path)
          batch = Batch.new(moves)
          batch.plan do |move|
            if repeated.key?(move.dig("unit", "entity_path"))
              raise CodedError.new("params.invalid", "Choose each Window occurrence once.")
            end

            item = Occurrences.resolve(request.scope, move.fetch("unit"), :mutable => true, :index => index)
            slide(item, Mutation.record(proposal, item), reads, move.fetch("offsets"))
          end
          batch.check_fit(reads.outsider_outlines(:except => paths))
          planned = batch.planned!
          moving = planned.reject { |move| move.matrix == move.item.transform.to_a }
          unless moving.empty?
            proposal.add_step(MoveStep.new(:moves => moving, :change => "moved"), :scopes => [MutationScope.new])
          end
          { "unit_ids" => planned.map { |move| move.record.fetch("id") } }
        end

        # The Window with its anchor at `offsets` on its own Face; an offset left out keeps its present value.
        def slide(item, record, reads, offsets)
          raise CodedError.new("params.invalid", "Give x_m, y_m or both.") if offsets.empty?

          plan = MoveStep.movable_plan!(item, reads.type(item))
          host = reads.host(item)
          raise CodedError.new("window.unhosted", "Re-host the Window on a Zone Face first.") unless host

          matrix = item.transform.to_a
          on_host!(host.geometry, WorldGeometry.map(plan, matrix).outer_polygon_m)
          anchor = WorldGeometry.anchor(plan, record.fetch("anchor"), matrix)
          present = Placement::Offsets.from_point(host.geometry, anchor)
          target = Placement::Offsets.point(host.geometry, **present.merge(offsets).transform_keys(&:to_sym))
          delta = Vector3.subtract(target, anchor)
          matrix = translated(matrix, delta) if Vector3.length(delta) > AT_REST_M
          MoveStep::Move.new(:item => item, :record => record, :host => host, :matrix => matrix,
                             :outline_m => WorldGeometry.map(plan, matrix).outer_polygon_m)
        end

        # SketchUp leaves a Window glued to the Face it had when that Face is cut, even when the Window now lies
        # on the other piece (context/SKETCHUP_HOST_BEHAVIOR.md). Offsets would then measure from the wrong Face.
        def on_host!(geometry, outline_m)
          plane = Placement::Plane.new(geometry)
          if outline_m.any? { |point| plane.signed_distance_m(point).abs > FaceGeometry::QUANTUM_M }
            raise CodedError.new("window.off_host", "The Window is off its host Face's plane; re-host it first.")
          end

          projected = outline_m.map { |point| plane.project(point) }
          holes = geometry.holes.map { |loop| loop.map { |point| plane.project(point) } }
          if Placement::Polygons.overlap?(projected, geometry.outer_loop.map { |point| plane.project(point) }) &&
             holes.none? { |hole| Placement::Polygons.contained?(projected, hole) }
            return
          end

          raise CodedError.new("window.overhang", "The Window lies outside the Face it is glued to, which may have " \
                                                  "been cut since; re-host it first.")
        end

        def translated(matrix, delta_m)
          matrix.each_with_index.map do |value, position|
            position.between?(12, 14) ? value + (delta_m[position - 12] / FaceGeometry::INCH_TO_M) : value
          end
        end
        private_class_method :slide, :on_host!, :translated
      end
    end
  end
end
