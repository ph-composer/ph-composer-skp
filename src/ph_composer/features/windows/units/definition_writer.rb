# frozen_string_literal: true

require_relative "records"
require_relative "definition_plan"
require_relative "view_refresh"

module PhComposer
  module Windows
    module Units
      # Native writes only. The caller resolves the definition, validates Type/plan and owns the
      # enclosing proposal/operation. No canonical definition lookup or instance placement lives here.
      module DefinitionWriter
        NAME_PREFIX = "PhComposer_Window_"
        GLASS_NAME = "PhComposer_Window_Glass"
        # An element that exports as opaque: a door, through-wall equipment or a panel.
        OPAQUE_NAME = "PhComposer_Window_Opaque"
        MATERIALS = { GLASS_NAME => { :rgb => [173, 216, 230], :alpha => 0.35 },
                      OPAQUE_NAME => { :rgb => [150, 140, 128], :alpha => 1.0 } }.freeze

        module_function

        def create(model:, type:, plan:)
          definition = model.definitions.add(NAME_PREFIX + type.fetch("name"))
          write_entities(:model => model, :definition => definition, :type => type, :plan => plan)
        end

        def rewrite(model:, definition:, type:, plan:)
          write_entities(:model => model, :definition => definition, :type => type, :plan => plan)
          ViewRefresh.schedule_for(model)
          definition
        end

        def write_entities(model:, definition:, type:, plan:)
          type_id = type.fetch("id")
          definition.name = NAME_PREFIX + type.fetch("name")
          definition.entities.clear!
          plan.panes.each do |pane|
            points = pane.polygon_m.map { |point| Geom::Point3d.new(*point.map { |value| value / INCH_TO_M }) }
            face = definition.entities.add_face(points)
            raise CodedError.new("geometry.failed", "The Window pane could not be generated.") unless face

            face.reverse! if face.normal.z.negative?
            painted = material(model, pane.opaque ? OPAQUE_NAME : GLASS_NAME)
            face.material = painted
            face.back_material = painted
            PANE_STORE.write(face, "window_type_id" => type_id, "element_id" => pane.element_id)
          end
          configure(definition.behavior)
          stamp = DEFINITION_STORE.read(definition) || {}
          DEFINITION_STORE.write(definition, stamp.merge("window_type_id" => type_id,
                                                         "generated_size_m" => {
                                                           "width_m" => plan.width_m, "height_m" => plan.height_m
                                                         }))
          definition
        end

        # The Model's material of that name as the user has it, or a new one.
        def material(model, name)
          existing = model.materials[name]
          return existing if existing

          model.materials.add(name).tap do |added|
            added.color = Sketchup::Color.new(*MATERIALS.fetch(name).fetch(:rgb))
            added.alpha = MATERIALS.fetch(name).fetch(:alpha)
          end
        end

        # Whether `behavior` is what `configure` sets: a two-dimensional component that cuts its opening,
        # glues to any plane and refuses every native scale handle.
        def configured?(behavior)
          behavior.is2d? && behavior.cuts_opening? && behavior.snapto == SnapTo_Arbitrary &&
            behavior.no_scale_mask? == 127
        end

        def configure(behavior)
          behavior.is2d = true
          behavior.cuts_opening = true
          behavior.snapto = SnapTo_Arbitrary
          behavior.no_scale_mask = 127
        end
        private_class_method :write_entities, :material, :configure
      end
    end
  end
end
