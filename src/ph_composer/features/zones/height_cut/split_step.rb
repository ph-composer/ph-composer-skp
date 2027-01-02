# frozen_string_literal: true

module PhComposer
  module Zones
    module HeightCut
      # The write step for `ph_composer.zones.faces.split_at_height`: resolves and verifies every wall and glued
      # component before the first cut or join, then applies every cut/join in one Undo entry so any failure
      # aborts the whole operation cleanly.
      class SplitStep
        attr_reader :affected

        Target = Struct.new(:plan, :occurrence, :members, :keyword_init => true)
        Written = Struct.new(:piece, :shape_index, :band, :record, :keyword_init => true)

        def initialize(walls:, catalog:)
          @walls = DeepCopy.call(walls).freeze
          @catalog = catalog
          @affected = []
        end

        def descriptor
          { "name" => "split_walls_at_height", "walls" => @walls }
        end

        def temporary_ids
          @walls.flat_map { |wall| wall.fetch("fresh_ids", []) }
        end

        def apply(model, _slots)
          scope = Scope.active(model)
          index = Zones::Index.new(scope)
          targets = @walls.map { |wall| resolve!(scope, index, wall) }
          @affected = targets.flat_map do |target|
            target.members ? join(model, target) : cut(model, target)
          end
        end

        private

        def resolve!(scope, index, wall)
          members = wall.fetch("members", [wall]).map do |face|
            resolve_face!(scope, index, face.fetch("reference"), face.fetch("before"), face.fetch("outline_digest"))
          end
          occurrence = members.first
          unless wall.fetch("glued", []).all? { |glued| glued_in_place?(occurrence, glued) }
            raise CodedError.new("target.changed", "A wall changed after Split walls at height was previewed.")
          end

          Target.new(:plan => wall, :occurrence => occurrence, :members => wall.key?("members") ? members : nil)
        end

        def resolve_face!(scope, index, reference, before, outline_digest)
          occurrence = Occurrences.resolve_face(scope, reference, :mutable => true, :index => index)
          entity = occurrence.entity
          geometry = FaceCapture.call(entity, occurrence.transform)
          unless Faces::FACE_STORE.read(entity) == before && FaceGeometry.outline_digest(geometry) == outline_digest
            raise CodedError.new("target.changed", "A wall changed after Split walls at height was previewed.")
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

        def cut(model, target)
          plan = target.plan
          outlines = plan.fetch("shapes").flat_map { |shape| shape.fetch("loops_m") }
          pieces = stopping_on(plan) { FaceSplit.apply_many(target.occurrence, outlines, :allow_glued => true) }
          written = records(plan, matched(plan, pieces))
          write(target, written)
          glue(target, written)
          removed_identity!(model, target, written)
          written.map { |item| affected_piece(target, item) }
        end

        def join(model, target)
          plan = target.plan
          joined = stopping_on(plan) { FaceSplit.join(target.members, plan.fetch("joined_m")) }
          first = target.occurrence
          path = first.path[0...-1] + [joined.persistent_id]
          occurrence = FaceOccurrence.new(**first.to_h, :entity => joined.entity, :path => path)
          pieces = if plan.fetch("result") == "cut"
                     outlines = plan.fetch("shapes").flat_map { |shape| shape.fetch("loops_m") }
                     stopping_on(plan) { FaceSplit.apply_many(occurrence, outlines, :allow_glued => true) }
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

        def matched(plan, pieces)
          shapes = plan.fetch("shapes")
          found = shapes.each_with_index.map do |shape, shape_index|
            candidates = FaceSplit.tracing(pieces, shape.fetch("loops_m"))
            unless candidates.length == 1
              raise split_failed("#{candidates.length} Faces match one planned piece, not one.", plan)
            end

            Written.new(:piece => candidates.first, :shape_index => shape_index, :band => shape.fetch("band"))
          end
          unless found.map(&:piece).uniq.length == pieces.length && pieces.length == shapes.length
            raise split_failed("The host made #{pieces.length} Faces where #{shapes.length} were planned.", plan)
          end

          area_m2 = pieces.sum { |piece| piece.geometry.area_m2 }
          return found if (area_m2 - plan.fetch("area_m2")).abs <= Overlap.area_tolerance(plan.fetch("area_m2"))

          raise split_failed("The cut did not keep the wall's area.", plan)
        end

        def records(plan, found)
          before = plan.fetch("before")
          fresh = plan.fetch("fresh_ids").dup
          found.each do |item|
            survivor = item.piece.persistent_id == plan.fetch("persistent_id")
            id = survivor ? before.fetch("id") : fresh.shift
            item.record = piece_record(plan, before, id,
                                       { "cut_id" => plan.fetch("cut_id"), "band" => item.band })
          end
        end

        def joined_records(plan, found)
          members = plan.fetch("members")
          found.each do |item|
            planned = plan.fetch("pieces").find { |piece| piece.fetch("shape_index") == item.shape_index }
            height_cut = if plan.fetch("result") == "cut"
                           { "cut_id" => plan.fetch("cut_id"), "band" => item.band }
                         end
            item.record = piece_record(plan, members.fetch(planned.fetch("source")).fetch("before"),
                                       planned.fetch("id"), height_cut)
          end
        end

        # Preserves boundary_condition, Assembly, Attached zone, opaque_shading_factor, user_data, copied
        # extension_data and grade exemption (`{ "exempt" => true }`). Clears an earlier grade `cut_id` so a
        # later grade split at the same grade does not rejoin and erase this height cut.
        def piece_record(plan, before, id, height_cut)
          record = DeepCopy.call(before).merge("id" => id)
          record["extension_data"] = DeepCopy.call(plan.fetch("extension_copies").fetch(id)) if id != before.fetch("id")
          record.delete("extension_data") if record["extension_data"] == {}
          record.delete("grade") if record.dig("grade", "cut_id")
          if height_cut
            record["height_cut"] = height_cut
          else
            record.delete("height_cut")
          end
          Faces::Schema.validate!(record)
        end

        def write(target, written)
          stamp = Zones::Schema.stamp(target.occurrence.zone.record)
          written.each do |item|
            Faces::FACE_STORE.write(item.piece.entity, item.record)
            STAMP_STORE.write(item.piece.entity, stamp)
          end
        end

        def glue(target, written)
          target.plan.fetch("glued", []).each do |glued|
            item = written.find { |candidate| candidate.shape_index == glued.fetch("shape_index") }
            instance = glued_instance(target.occurrence, glued)
            instance.glued_to = item.piece.entity
            next if instance.glued_to == item.piece.entity && instance.transformation.to_a == glued.fetch("matrix")

            raise split_failed("A glued component could not be glued to its piece of the wall in place.", target.plan)
          end
        end

        def removed_identity!(model, target, written)
          plan = target.plan
          return if written.any? { |item| item.piece.persistent_id == plan.fetch("persistent_id") }

          scope = Scope.for_path(model, target.occurrence.zone.path)
          Records::Engine.new(scope, @catalog).check_identity_removal!(Faces::REFERENCE_KIND,
                                                                       plan.fetch("before").fetch("id"))
        end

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

        def stopping_on(plan)
          yield
        rescue CodedError => error
          raise unless error.code == "geometry.split_failed"

          raise split_failed(error.message, plan)
        end

        def split_failed(reason, plan)
          reference = plan.fetch("reference")
          CodedError.new("geometry.split_failed",
                         "#{reason} Split walls at height stopped on the wall of #{plan.fetch('zone_name')} " \
                         "(#{reference.fetch('entity_id')}).",
                         "zones" => [reference.slice("zone_id", "zone_path")], "faces" => [reference])
        end
      end
    end
  end
end
