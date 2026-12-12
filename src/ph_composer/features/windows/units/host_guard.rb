# frozen_string_literal: true

require_relative "../../../core/face_capture"
require_relative "../../../core/vector3"
require_relative "../placement/fit"
require_relative "../placement/outline_index"

module PhComposer
  module Windows
    module Units
      # The host checks a step makes on a Unit it moves or re-defines in place. A step captures its
      # glued host's geometry at plan time, verifies the live Face still has it at apply, and checks
      # the Unit's new outline against it. The captured value is a detached geometry hash, so it can
      # sit in a step's descriptor.
      module HostGuard
        module_function

        # The detached geometry of `host`, the public host read for the Face `item` is glued to. The
        # host must not be a paired Surface Face, and must be the Face this occurrence is glued to, in
        # the occurrence's own parent storage. A writable host is in one found Zone by construction; a
        # caller holding a read-only host checks its Zone state first.
        def capture(item, host)
          unless host
            raise CodedError.new("window.host_required",
                                 "Supply the public host read for each glued Window. Nothing was written.")
          end
          if host.values["boundary_condition"] == "Surface"
            raise CodedError.new("window.surface_host", "A paired Surface Face cannot host a Window unit.")
          end

          glued_face_id = item.entity.glued_to&.persistent_id
          unless host.parent_path == item.path[0...-1] && host.entity.persistent_id == glued_face_id
            raise CodedError.new("target.changed",
                                 "The supplied Window host does not match its occurrence. Nothing was written.")
          end
          geometry = DeepCopy.call(host.geometry.to_h)
          verify!(item, geometry)
          geometry
        end

        # Refuses when the Face `item` is glued to no longer has the captured `geometry`. Nil means the
        # Unit was unglued at plan time and there is nothing to verify.
        def verify!(item, geometry)
          return unless geometry

          current = FaceCapture.call(item.entity.glued_to, item.parent_transform)
          return if current.to_h == geometry

          raise CodedError.new("target.changed", "The Window host geometry changed after preview. Nothing was written.")
        end

        # Refuses unless `polygon_m` fits on the captured host `geometry` clear of `others_m`. An unglued
        # Unit has no host, so its own outline's plane stands in: only the overlap check then applies.
        def fit!(geometry, polygon_m, others_m)
          host = if geometry
                   FaceGeometry::Snapshot.new(:loops_m => geometry.fetch("loops_m"),
                                              :normal => geometry.fetch("normal"))
                 else
                   origin, right, up = polygon_m.take(3)
                   normal = Vector3.cross(Vector3.subtract(right, origin), Vector3.subtract(up, origin))
                   FaceGeometry::Snapshot.new(:loops_m => [polygon_m], :normal => normal)
                 end
          Placement::Fit.check!(host, polygon_m, :existing_polygons_m => others_m)
        end

        # The outlines of the Units outside a batch, keyed by occurrence path, leaving out the batch's own
        # `paths` (a Set). Each must be known: an outsider whose native geometry is unknown could overlap any
        # row, so the batch refuses rather than skip it.
        def outsiders!(outlines_m, paths)
          unless outlines_m.is_a?(Hash)
            raise CodedError.new("window.outlines_required",
                                 "Supply the outlines of the Windows outside the batch, keyed by occurrence path.")
          end

          outsiders = outlines_m.reject { |path, _outline| paths.include?(path) }
          if outsiders.value?(nil)
            raise CodedError.new("window.type_geometry_unknown",
                                 "Recover the untouched Window geometry before changing a neighboring Unit.")
          end

          outsiders.to_h { |path, outline| [path.dup, DeepCopy.call(outline)] }
        end

        # One index over the outsiders' outlines and a batch's planned outlines, both keyed by occurrence path.
        # A row tests its planned outline against `near(outline, :except => path)`: an outline `near` leaves
        # out cannot overlap it (Placement::OutlineIndex), so one index serves every row of the batch.
        def batch_index(outsiders_m, planned_m)
          index = Placement::OutlineIndex.new
          outsiders_m.each { |path, outline| index.add(path, outline) unless planned_m.key?(path) }
          planned_m.each { |path, outline| index.add(path, outline) }
          index
        end

        # The outsiders' outlines as a step descriptor holds them: once per step, in path order.
        def outline_rows(outsiders_m)
          outsiders_m.sort_by(&:first).map { |path, outline| { "entity_path" => path, "outline_m" => outline } }
        end
      end
    end
  end
end
