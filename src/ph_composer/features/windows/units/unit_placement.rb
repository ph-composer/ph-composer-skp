# frozen_string_literal: true

require_relative "definition_plan"
require_relative "records"
require_relative "world_geometry"
require_relative "../placement/plane"

module PhComposer
  module Windows
    module Units
      # One Unit to place: its record, its Type, the located host and where it lands, as a world `matrix` and
      # the outline that gives. Planned from detached values; PlaceStep writes it.
      UnitPlacement = Struct.new(:record, :type, :plan, :host, :matrix, :outline_m, :keyword_init => true) do
        # The record's anchor lands at the world point `point_m`, the Unit square to the host's up and right.
        def self.at(host:, type:, record:, point_m:)
          plan = plan_for(type, record)
          plane = Placement::Plane.new(host.geometry)
          mapped = plane.map(plan, :point_m => point_m, :anchor => record.fetch("anchor"))
          matrix = plane.instance_matrix(mapped)
          WorldGeometry.transform_state(matrix)
          new(:record => record, :type => type, :plan => plan, :host => host, :matrix => matrix.freeze,
              :outline_m => mapped.outer_polygon_m)
        end

        # The whole world placement is already known, as Restore reads it from the panes it adopts.
        def self.with_matrix(host:, type:, record:, matrix:)
          plan = plan_for(type, record)
          WorldGeometry.transform_state(matrix)
          new(:record => record, :type => type, :plan => plan, :host => host, :matrix => matrix,
              :outline_m => WorldGeometry.map(plan, matrix).outer_polygon_m)
        end

        def self.plan_for(type, record)
          Units.validate!(record)
          unless record.fetch("window_type_id") == type.fetch("id") && Types::KIND.problems(type).empty?
            raise CodedError.new("validation.failed", "Choose the authored Window Type referenced by this unit.")
          end

          DefinitionPlan.build(type)
        end
        private_class_method :plan_for

        def geometry
          host.geometry
        end
      end
    end
  end
end
