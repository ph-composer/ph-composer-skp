# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # Split walls at grade's write: every wall Split planned, in one step, so the cuts, the records and the glue
      # are one Undo entry and a failure anywhere aborts them all.
      #
      # Every wall is resolved and checked against the preview before the first cut: its record, its outline by
      # corners, and each glued component's place. A cut that ends on an edge adds a vertex to the Faces beside
      # it (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into regions that touch"), so a later wall is
      # compared by its corners and its pieces are matched the same way.
      class SplitStep
        attr_reader :affected

        # A wall resolved for the write, with its plan.
        Target = Struct.new(:plan, :occurrence, keyword_init: true)
        # One piece the host made, the side and shape it was matched to, and the record it is given.
        Written = Struct.new(:piece, :side, :shape, :record, keyword_init: true)

        # `catalog` is the one the request planned against: a cut that removes a Face id checks that nothing it
        # knows of still names it. It is not part of the descriptor.
        def initialize(walls:, catalog:)
          @walls = DeepCopy.call(walls).freeze
          @catalog = catalog
          @affected = []
        end

        def descriptor
          { "name" => "split_walls_at_grade", "walls" => @walls }
        end

        def temporary_ids
          @walls.flat_map { |wall| wall.fetch("fresh_ids", []) }
        end

        def apply(model, _slots)
          scope = Scope.active(model)
          index = Zones::Index.new(scope)
          targets = @walls.map { |wall| resolve!(scope, index, wall) }
          @affected = targets.flat_map do |target|
            target.plan.fetch("result") == "cut" ? cut(model, target) : [whole(target)]
          end
        end

        private

        def resolve!(scope, index, wall)
          occurrence = Occurrences.resolve_face(scope, wall.fetch("reference"), :mutable => true, :index => index)
          entity = occurrence.entity
          geometry = FaceCapture.call(entity, occurrence.transform)
          unless Faces::FACE_STORE.read(entity) == wall.fetch("before") &&
                 FaceGeometry.outline_digest(geometry) == wall.fetch("outline_digest") &&
                 wall.fetch("glued", []).all? { |glued| glued_in_place?(occurrence, glued) }
            raise CodedError.new("target.changed", "A wall changed after Split walls at grade was previewed.")
          end

          Target.new(:plan => wall, :occurrence => occurrence)
        end

        def glued_in_place?(occurrence, glued)
          instance = glued_instance(occurrence, glued)
          instance&.glued_to && instance.transformation.to_a == glued.fetch("matrix")
        end

        def glued_instance(occurrence, glued)
          occurrence.entities.to_a.find { |entity| entity.persistent_id == glued.fetch("persistent_id") }
        end

        def whole(target)
          after = target.plan.fetch("after")
          Faces::FACE_STORE.write(target.occurrence.entity, after)
          { "kind" => "face", "id" => after.fetch("id"), "change" => "updated",
            "reference" => target.plan.fetch("reference") }
        end

        # Cut along the outlines below the line, match what the host made to the planned pieces, then write a
        # record and the Zone stamp on each and glue each component to its piece.
        def cut(model, target)
          plan = target.plan
          outlines = plan.fetch("below_m").flatten(1)
          pieces = stopping_on(plan) { FaceSplit.apply_many(target.occurrence, outlines, :allow_glued => true) }
          written = records(plan, matched(plan, pieces))
          stamp = Zones::Schema.stamp(target.occurrence.zone.record)
          written.each do |item|
            Faces::FACE_STORE.write(item.piece.entity, item.record)
            STAMP_STORE.write(item.piece.entity, stamp)
          end
          glue(target, written)
          removed_identity!(model, target, written)
          written.map { |item| affected_piece(target, item) }
        end

        # Each piece the host made, matched to exactly one planned shape by its corners, every shape used once,
        # and the pieces' area the wall's.
        def matched(plan, pieces)
          shapes = %w[below above].flat_map do |side|
            plan.fetch("#{side}_m").each_with_index.map { |loops, shape| [side, shape, loops] }
          end
          found = shapes.map do |side, shape, loops|
            candidates = FaceSplit.tracing(pieces, loops)
            unless candidates.length == 1
              raise split_failed("#{candidates.length} Faces match one planned piece, not one.", plan)
            end

            Written.new(:piece => candidates.first, :side => side, :shape => shape)
          end
          unless found.map(&:piece).uniq.length == pieces.length && pieces.length == shapes.length
            raise split_failed("The host made #{pieces.length} Faces where #{shapes.length} were planned.", plan)
          end

          area_m2 = pieces.sum { |piece| piece.geometry.area_m2 }
          return found if (area_m2 - plan.fetch("area_m2")).abs <= Overlap.area_tolerance(plan.fetch("area_m2"))

          raise split_failed("The cut did not keep the wall's area.", plan)
        end

        # The piece left on the original Face keeps the Face id (context/CONTRACTS.md, "Splits and copies"); every
        # other takes the next id allocated at preview, with that id's copy of the extension data. Each is Ground
        # below and Outdoors above, with the wall's one `cut_id`.
        def records(plan, found)
          before = plan.fetch("before")
          fresh = plan.fetch("fresh_ids").dup
          found.each do |item|
            survivor = item.piece.persistent_id == plan.fetch("persistent_id")
            id = survivor ? before.fetch("id") : fresh.shift
            record = DeepCopy.call(before).merge("id" => id)
            record["extension_data"] = DeepCopy.call(plan.fetch("extension_copies").fetch(id)) unless survivor
            record.delete("extension_data") if record["extension_data"] == {}
            record["boundary_condition"] = item.side == "below" ? "Ground" : "Outdoors"
            record["grade"] = { "cut_id" => plan.fetch("cut_id"), "side" => item.side }
            item.record = Faces::Schema.validate!(record)
          end
        end

        # The host leaves every glued component on the original Face, whichever piece that is now. Each goes to
        # the piece above it was planned on, and must not move.
        def glue(target, written)
          target.plan.fetch("glued", []).each do |glued|
            item = written.find { |candidate| candidate.side == "above" && candidate.shape == glued.fetch("above") }
            instance = glued_instance(target.occurrence, glued)
            instance.glued_to = item.piece.entity
            next if instance.glued_to == item.piece.entity && instance.transformation.to_a == glued.fetch("matrix")

            raise split_failed("A glued component could not be glued to its piece of the wall in place.", target.plan)
          end
        end

        # A Face id no piece kept is checked as Solve checks it: nothing the catalog knows may still name it.
        def removed_identity!(model, target, written)
          plan = target.plan
          return if written.any? { |item| item.piece.persistent_id == plan.fetch("persistent_id") }

          scope = Scope.for_path(model, target.occurrence.zone.path)
          Records::Engine.new(scope, @catalog).check_identity_removal!(Faces::REFERENCE_KIND,
                                                                       plan.fetch("before").fetch("id"))
        end

        def affected_piece(target, item)
          occurrence = target.occurrence
          id = item.record.fetch("id")
          { "kind" => "face", "id" => id,
            "change" => id == target.plan.fetch("before").fetch("id") ? "split" : "created",
            "reference" => { "zone_id" => occurrence.zone.record.fetch("id"), "zone_path" => occurrence.zone.path.dup,
                             "entity_path" => occurrence.path[0...-1] + [item.piece.persistent_id],
                             "entity_id" => id } }
        end

        # A cut the host did not make as planned undoes the whole split, and says which wall it stopped on.
        def stopping_on(plan)
          yield
        rescue CodedError => error
          raise unless error.code == "geometry.split_failed"

          raise split_failed(error.message, plan)
        end

        def split_failed(reason, plan)
          reference = plan.fetch("reference")
          CodedError.new("geometry.split_failed",
                         "#{reason} Split walls at grade stopped on the wall of #{plan.fetch('zone_name')} " \
                         "(#{reference.fetch('entity_id')}).",
                         "zones" => [reference.slice("zone_id", "zone_path")], "faces" => [reference])
        end
      end
    end
  end
end
