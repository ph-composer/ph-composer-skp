# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # `ph_composer.zones.grade.split`: what Plan reads, written in one step and one Undo entry. Every wall the
      # plan changes is cut, made wholly Ground or Outdoors, left out or taken back; a wall the plan leaves whole
      # is listed with its reason and not touched. The grade is saved with the walls.
      #
      # The preview fixes everything the host does not decide: each piece's outline, the ids a cut may hand out,
      # each piece's copy of the wall's extension data, and the piece each glued component goes to. SplitStep
      # checks the Model against it, cuts, and works out which piece the host left on the original Face.
      module Split
        ACTION = "#{FEATURE_ID}.grade.split"
        # The walls left whole a reply lists; `left_total` counts them all.
        LEFT_LISTED = 50

        module_function

        def call(request, proposal, params)
          request.scope.require_writable!
          check_expected_grade!(request.model, params)
          reading = Plan.read(request, params)
          outcomes = reading.outcomes
          walls = outcomes.select(&:changes).map { |outcome| wall_plan(request, outcome) }
          unless walls.empty?
            settings = Settings::DEFINITION
            settings.propose(request.model, proposal, :values => Settings.for_grade(params.fetch("grade")),
                                                      :expected_values => Settings.read(request.model))
            scopes = walls.map { |wall| wall.fetch("reference").fetch("zone_path") }.uniq
                          .map { |path| Operations::EntityScope.new(path) }
            proposal.add_step(SplitStep.new(:walls => walls, :catalog => request.registry.catalog),
                              :scopes => scopes)
          end
          left = outcomes.select { |outcome| outcome.result == "left" }
          { "summary" => Plan.summary(outcomes, reading.floors_below, reading.unclassified),
            "left" => left.first(LEFT_LISTED).map(&:row), "left_total" => left.length }
        end

        # A caller that read the saved grade may say so; a grade saved since then refuses the split.
        def check_expected_grade!(model, params)
          return unless params.key?("expected_grade")
          return if params.fetch("expected_grade") == Settings.read(model)

          raise CodedError.new("target.changed", "The saved grade changed since it was read. Nothing was written.")
        end

        # One wall as SplitStep reads it: what it was at preview, and what to make of it.
        def wall_plan(request, outcome)
          wall = outcome.wall
          return joined_plan(request, outcome) if wall.joined?

          record = wall.record
          plan = { "reference" => wall.occurrence.reference(record.fetch("id")),
                   "zone_name" => wall.occurrence.zone.record.fetch("name"), "before" => record,
                   "persistent_id" => wall.occurrence.entity.persistent_id,
                   "outline_digest" => FaceGeometry.outline_digest(wall.geometry), "result" => outcome.result }
          return plan.merge("after" => whole_record(outcome)) unless outcome.result == "cut"

          plan.merge(cut_plan(request, outcome))
        end

        # A wall kept whole: its boundary, and the mark of a wall left out set or taken away. The `cut_id` of an
        # earlier cut stays on a piece with no other to join, so it joins one that is a wall again later
        # (context/CONTRACTS.md, "Grade").
        def whole_record(outcome)
          record = DeepCopy.call(outcome.wall.record)
          record["boundary_condition"] = Plan::RESULT_BOUNDARY.fetch(outcome.result)
          record.delete("opaque_shading_factor") if record["boundary_condition"] == "Ground"
          if outcome.result == "exempt"
            record["grade"] = { "exempt" => true }
          elsif record.dig("grade", "exempt")
            record.delete("grade")
          end
          Faces::Schema.validate!(record)
        end

        # A cut wall: the outline of every piece in world metres, a Face id for each piece but the one the host
        # leaves on the original Face, each new id's copy of the extension data, one `cut_id`, and the piece above
        # each glued component goes to.
        def cut_plan(request, outcome)
          wall = outcome.wall
          basis = outcome.line.basis
          below, above = world_shapes(outcome, basis)
          fresh = (below.length + above.length).times.map { |index| derived_id(request, wall, "fac", index) }
          { "below_m" => below, "above_m" => above, "area_m2" => wall.geometry.area_m2,
            "cut_id" => derived_id(request, wall, "grc", nil), "fresh_ids" => fresh,
            "extension_copies" => fresh.to_h { |id| [id, extension_copy(request, wall, id)] },
            "glued" => glued_components(wall, basis, outcome.pieces.above) }
        end

        # The pieces of an earlier cut, joined and then cut at the new line, made wholly Ground or Outdoors, or left
        # out: each piece as it was at preview, the joined outline the host must leave once the old line is erased,
        # and each new piece with the side and shape it is matched to, its Face id and the piece whose record it
        # takes (`source`). A new id gets that piece's copy of the extension data; an old id no new piece keeps is
        # in `removed_ids`.
        def joined_plan(request, outcome)
          wall = outcome.wall
          pieces = wall.faces
          basis = outcome.line.basis
          below, above = world_shapes(outcome, basis)
          fresh = []
          planned = outcome.sources.map do |source|
            member = pieces.fetch(source.member)
            id = if source.keeps_id
                   member.record.fetch("id")
                 else
                   derived_id(request, wall, "fac", fresh.length).tap { |new_id| fresh << [new_id, member] }
                 end
            { "side" => source.side, "shape" => source.shape, "id" => id, "source" => source.member }
          end
          { "reference" => wall.reference, "zone_name" => wall.occurrence.zone.record.fetch("name"),
            "result" => outcome.result,
            "members" => pieces.map do |piece|
              { "reference" => piece.reference, "before" => piece.record,
                "outline_digest" => FaceGeometry.outline_digest(piece.geometry) }
            end,
            "joined_m" => wall.geometry.loops_m, "below_m" => below, "above_m" => above,
            "area_m2" => wall.geometry.area_m2,
            "cut_id" => outcome.result == "cut" ? derived_id(request, wall, "grc", nil) : nil,
            "pieces" => planned, "fresh_ids" => fresh.map(&:first),
            "extension_copies" => fresh.to_h { |id, member| [id, extension_copy(request, member, id)] },
            "glued" => glued_components(wall, basis, outcome.pieces.above),
            "removed_ids" => pieces.map { |piece| piece.record.fetch("id") } - planned.map { |new| new.fetch("id") } }
        end

        # The outcome's shapes below and above, each its loops in world metres.
        def world_shapes(outcome, basis)
          [outcome.pieces.below, outcome.pieces.above].map do |shapes|
            shapes.map { |loops| loops.map { |loop| loop.map { |point| basis.unproject(point) } } }
          end
        end

        # An id derived from the Model, the revision and the wall, so a preview and its invoke agree.
        def derived_id(request, wall, prefix, piece)
          occurrence = wall.occurrence
          seed = { "model" => request.model.guid, "revision" => request.revision,
                   "zone_path" => occurrence.zone.path, "entity_path" => occurrence.path }
          seed[piece.nil? ? "grade" : "piece"] = piece.nil? ? true : piece
          Records::Identity.derived(prefix, seed)
        end

        def extension_copy(request, wall, id)
          record = wall.record
          entry = Records::ReferenceEntry.new(:kind => Faces::REFERENCE_KIND,
                                              :key => wall.key + [id], :record => record.merge("id" => id))
          Records::Extension.copy_data(record.fetch("extension_data", {}), request.registry.catalog, "Face",
                                       record.fetch("id"), { record.fetch("id") => id },
                                       :engine => request.engine,
                                       :reference_plan => Records::ReferencePlan.new(:entries => [entry]))
        end

        # Each glued component on the wall, with the piece above that holds the middle of its box. A component that
        # reaches below the line, or that is glued to this wall and lies on no piece above, has already left the
        # wall whole (`grade.component_below`); one glued to another Face and lying off every piece keeps its glue.
        def glued_components(wall, basis, above_shapes)
          Plan.components_on(wall, basis).filter_map do |component|
            index = Plan.holding_shape(above_shapes, component)
            next unless index

            instance = component.instance
            { "persistent_id" => instance.persistent_id, "matrix" => instance.transformation.to_a, "above" => index }
          end
        end
      end
    end
  end
end
