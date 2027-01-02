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
      #
      # The pieces of an earlier cut are joined first: the old line between them is erased, the one Face the host
      # leaves must trace the joined outline, and every new piece takes its record from the plan, whichever piece's
      # Face the host kept.
      class SplitStep
        attr_reader :affected

        # A wall resolved for the write, with its plan. A joined wall's `members` are its pieces' occurrences and
        # `occurrence` the first of them.
        Target = Struct.new(:plan, :occurrence, :members, keyword_init: true)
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
            if target.members
              join(model, target)
            elsif target.plan.fetch("result") == "cut"
              cut(model, target)
            else
              [whole(target)]
            end
          end
        end

        private

        # The wall, or each piece of a joined one, as it was at preview, and every glued component in place.
        def resolve!(scope, index, wall)
          members = wall.fetch("members", [wall]).map do |face|
            resolve_face!(scope, index, face.fetch("reference"), face.fetch("before"), face.fetch("outline_digest"))
          end
          occurrence = members.first
          unless wall.fetch("glued", []).all? { |glued| glued_in_place?(occurrence, glued) }
            raise CodedError.new("target.changed", "A wall changed after Split walls at grade was previewed.")
          end

          Target.new(:plan => wall, :occurrence => occurrence, :members => wall.key?("members") ? members : nil)
        end

        def resolve_face!(scope, index, reference, before, outline_digest)
          occurrence = Occurrences.resolve_face(scope, reference, :mutable => true, :index => index)
          entity = occurrence.entity
          geometry = FaceCapture.call(entity, occurrence.transform)
          unless Faces::FACE_STORE.read(entity) == before && FaceGeometry.outline_digest(geometry) == outline_digest
            raise CodedError.new("target.changed", "A wall changed after Split walls at grade was previewed.")
          end

          occurrence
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
          write(target, written)
          glue(target, written)
          removed_identity!(model, target, written)
          written.map { |item| affected_piece(target, item) }
        end

        # Erase the old line, check the one Face the host leaves, cut it when the plan cuts, then write each piece
        # from the plan. An old Face id no piece keeps is checked as Solve checks one.
        def join(model, target)
          plan = target.plan
          joined = stopping_on(plan) { FaceSplit.join(target.members, plan.fetch("joined_m")) }
          first = target.occurrence
          path = first.path[0...-1] + [joined.persistent_id]
          occurrence = FaceOccurrence.new(**first.to_h, :entity => joined.entity, :path => path)
          pieces = if plan.fetch("result") == "cut"
                     stopping_on(plan) do
                       FaceSplit.apply_many(occurrence, plan.fetch("below_m").flatten(1), :allow_glued => true)
                     end
                   else
                     [joined]
                   end
          written = joined_records(plan, matched(plan, pieces))
          joined_target = Target.new(:plan => plan, :occurrence => occurrence)
          write(joined_target, written)
          glue(joined_target, written)
          removed_ids!(model, first, plan.fetch("removed_ids"))
          written.map { |item| affected_piece(joined_target, item) } +
            plan.fetch("members").filter_map do |member|
              id = member.dig("before", "id")
              next unless plan.fetch("removed_ids").include?(id)

              { "kind" => "face", "id" => id, "change" => "removed", "reference" => member.fetch("reference") }
            end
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
            item.record = piece_record(plan, before, id, item.side,
                                       { "cut_id" => plan.fetch("cut_id"), "side" => item.side })
          end
        end

        # Each piece of a joined wall takes the record of the old piece the plan names, with the Face id the plan
        # gave it. A cut gives each piece the new `cut_id` and its side; a wall left out is marked so; a whole
        # wall has no `grade`.
        def joined_records(plan, found)
          members = plan.fetch("members")
          found.each do |item|
            planned = plan.fetch("pieces").find do |piece|
              piece.fetch("side") == item.side && piece.fetch("shape") == item.shape
            end
            grade = case plan.fetch("result")
                    when "cut" then { "cut_id" => plan.fetch("cut_id"), "side" => item.side }
                    when "exempt" then { "exempt" => true }
                    end
            item.record = piece_record(plan, members.fetch(planned.fetch("source")).fetch("before"),
                                       planned.fetch("id"), item.side, grade)
          end
        end

        # `before` with Face id `id`, its side's boundary and `grade` (none when nil). A new id takes its copy of the
        # extension data from the plan.
        def piece_record(plan, before, id, side, grade)
          record = DeepCopy.call(before).merge("id" => id)
          record["extension_data"] = DeepCopy.call(plan.fetch("extension_copies").fetch(id)) if id != before.fetch("id")
          record.delete("extension_data") if record["extension_data"] == {}
          record["boundary_condition"] = side == "below" ? "Ground" : "Outdoors"
          record.delete("opaque_shading_factor") if side == "below"
          record.delete("height_cut")
          if grade
            record["grade"] = grade
          else
            record.delete("grade")
          end
          Faces::Schema.validate!(record)
        end

        # Each piece's record and the Zone stamp.
        def write(target, written)
          stamp = Zones::Schema.stamp(target.occurrence.zone.record)
          written.each do |item|
            Faces::FACE_STORE.write(item.piece.entity, item.record)
            STAMP_STORE.write(item.piece.entity, stamp)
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

        # A joined wall's old ids are checked the same way, each that no new piece keeps.
        def removed_ids!(model, occurrence, ids)
          return if ids.empty?

          engine = Records::Engine.new(Scope.for_path(model, occurrence.zone.path), @catalog)
          ids.each { |id| engine.check_identity_removal!(Faces::REFERENCE_KIND, id) }
        end

        def affected_piece(target, item)
          occurrence = target.occurrence
          id = item.record.fetch("id")
          plan = target.plan
          old_ids = plan.fetch("members", [plan]).map { |face| face.fetch("before").fetch("id") }
          change = if !old_ids.include?(id) then "created"
                   elsif plan.fetch("result") == "cut" then "split"
                   else "updated"
                   end
          { "kind" => "face", "id" => id, "change" => change,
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
