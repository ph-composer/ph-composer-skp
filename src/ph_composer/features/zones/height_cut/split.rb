# frozen_string_literal: true

module PhComposer
  module Zones
    module HeightCut
      # `ph_composer.zones.faces.split_at_height`: cuts chosen walls at one or more heights (or moves/removes
      # earlier height cuts) in one step and one Undo entry while preserving each wall's boundary condition,
      # Assembly and data.
      module Split
        ACTION = "#{Faces::PREFIX}.split_at_height"

        module_function

        def call(request, proposal, params)
          request.scope.require_writable!
          outcomes = Plan.read(request, params)
          walls = outcomes.select(&:changes).map { |outcome| wall_plan(request, outcome) }
          unless walls.empty?
            scopes = walls.map { |wall| wall.fetch("reference").fetch("zone_path") }.uniq
                          .map { |path| Operations::EntityScope.new(path) }
            proposal.add_step(SplitStep.new(:walls => walls, :catalog => request.registry.catalog),
                              :scopes => scopes)
          end
          left = outcomes.select { |outcome| outcome.result == "left" }
          { "summary" => Plan.summary(outcomes),
            "walls" => outcomes.first(Schema::WALLS_LISTED).map(&:row),
            "walls_total" => outcomes.length,
            "left" => left.first(Schema::LEFT_LISTED).map(&:row),
            "left_total" => left.length }
        end

        def wall_plan(request, outcome)
          wall = outcome.wall
          return joined_plan(request, outcome) if wall.joined?

          record = wall.record
          cut = outcome.cut
          shapes = world_shapes(cut)
          fresh = shapes.length.times.map { |index| derived_id(request, wall, "fac", index) }
          { "reference" => wall.reference, "zone_name" => wall.occurrence.zone.record.fetch("name"),
            "before" => record, "persistent_id" => wall.occurrence.entity.persistent_id,
            "outline_digest" => FaceGeometry.outline_digest(wall.geometry),
            "result" => outcome.result, "shapes" => shapes, "area_m2" => wall.geometry.area_m2,
            "cut_id" => derived_id(request, wall, "hct", nil), "fresh_ids" => fresh,
            "extension_copies" => fresh.to_h { |id| [id, Grade::Split.extension_copy(request, wall, id)] },
            "glued" => glued_components(wall, cut) }
        end

        def joined_plan(request, outcome)
          wall = outcome.wall
          pieces = wall.faces
          cut = outcome.cut
          shapes = world_shapes(cut)
          fresh = []
          planned = outcome.sources.map do |source|
            member = pieces.fetch(source.member)
            id = if source.keeps_id
                   member.record.fetch("id")
                 else
                   derived_id(request, wall, "fac", fresh.length).tap { |new_id| fresh << [new_id, member] }
                 end
            { "shape_index" => source.shape_index, "id" => id, "source" => source.member }
          end
          { "reference" => wall.reference, "zone_name" => wall.occurrence.zone.record.fetch("name"),
            "result" => outcome.result,
            "members" => pieces.map do |piece|
              { "reference" => piece.reference, "before" => piece.record,
                "outline_digest" => FaceGeometry.outline_digest(piece.geometry) }
            end,
            "joined_m" => wall.geometry.loops_m, "shapes" => shapes, "area_m2" => wall.geometry.area_m2,
            "cut_id" => outcome.result == "cut" ? derived_id(request, wall, "hct", nil) : nil,
            "pieces" => planned, "fresh_ids" => fresh.map(&:first),
            "extension_copies" => fresh.to_h { |id, member| [id, Grade::Split.extension_copy(request, member, id)] },
            "glued" => glued_components(wall, cut),
            "removed_ids" => pieces.map { |piece| piece.record.fetch("id") } - planned.map { |new| new.fetch("id") } }
        end

        def world_shapes(cut)
          basis = cut.basis
          cut.shapes.map do |shape|
            { "band" => shape.band,
              "loops_m" => shape.loops_uw.map { |loop| loop.map { |point| basis.unproject(point) } } }
          end
        end

        def derived_id(request, wall, prefix, piece)
          occurrence = wall.occurrence
          seed = { "model" => request.model.guid, "revision" => request.revision,
                   "zone_path" => occurrence.zone.path, "entity_path" => occurrence.path }
          seed[piece.nil? ? "height_cut" : "height_cut_piece"] = piece.nil? ? true : piece
          Records::Identity.derived(prefix, seed)
        end

        def glued_components(wall, cut)
          shapes_uw = cut.shapes.map(&:loops_uw)
          Grade::Plan.components_on(wall, cut.basis).filter_map do |component|
            index = Grade::Plan.holding_shape(shapes_uw, component)
            next unless index

            instance = component.instance
            { "persistent_id" => instance.persistent_id, "matrix" => instance.transformation.to_a,
              "shape_index" => index }
          end
        end
      end
    end
  end
end
