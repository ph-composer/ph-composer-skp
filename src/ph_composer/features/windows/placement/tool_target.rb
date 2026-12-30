# frozen_string_literal: true

require_relative "host"
require_relative "../units/definition_plan"

module PhComposer
  module Windows
    module Placement
      # Zone state is read at choose/button-down. A pointer move reads at most one Zones `host_context`
      # row per newly picked path, which scans only the collections on that path, kept until the next
      # refresh, and previews on the Face the pick already holds. A path with no row in the active Building
      # Version costs one `containment` read, for the reason. Both go through the public API, so while the
      # session is busy a hover reports the refusal instead of a preview.
      class ToolTarget
        ON_WINDOW = "That is already a Window. Click a wall or roof Face beside it."
        # Why no Zone read answers for the picked Face, and what to click instead.
        NO_HOST = {
          "outside_zone" => "That Face is in no Zone. Click a wall or roof Face of a Zone.",
          "outside_version" => "That Face is outside the active Building Version. Click a Face in one of its Zones.",
          "outside_envelope" => "That Face is not part of its Zone's envelope. Click a wall or roof Face that is.",
          "cutting_instance" => "That Face is part of a component that cuts an opening. " \
                                "Click a wall or roof Face of a Zone.",
          "not_found" => "That Face could not be found in the Model. Click another Face."
        }.freeze

        def initialize(session, context)
          @session, @context = session, context
        end

        def refresh(type_id)
          @rows = {}
          @refusals = {}
          @scope = nil
          @zone_states = Hosts.zone_states(query(Hosts::ZONES).fetch("zones"))
          @plan = Units::DefinitionPlan.build(type_values(type_id))
          @revision = @session.revision
          @edit_path = Array(@session.model.active_path).map(&:persistent_id)
          @plan
        end

        def current?
          @revision == @session.revision && @edit_path == Array(@session.model.active_path).map(&:persistent_id)
        end

        # A preview host on the picked Face. A host whose path Zones refuses for writing (a locked Zone,
        # locked or shared storage) refuses here with Zones' code; the Place action still locates it
        # through Zones' resolver when the gesture commits, which catches a duplicated id as well.
        def resolve(picked, fixed_host = nil)
          return unless picked

          entities = picked.fetch(:path)
          path = entities.map(&:persistent_id)
          row = row(path)
          raise CodedError.new("target.wrong_zone", refusal(entities, path)) unless row
          if fixed_host && fixed_host != row.fetch("reference")
            raise CodedError.new("target.changed", "Point at the Face chosen for this Place tool.")
          end

          state = Hosts.zone_state(@zone_states, row)
          Hosts.placeable!(row, state)
          transform = entities[0...-1].reduce(Geom::Transformation.new) do |carried, entity|
            carried * entity.transformation
          end
          Hosts.read(entities.last, path[0...-1], transform, row, state)
        end

        # Checks a Face reference chosen before the tool starts, from the same public row.
        def check!(reference)
          row = row(reference.fetch("zone_path") + reference.fetch("entity_path"))
          unless row && row.fetch("reference") == reference
            raise CodedError.new("target.changed", "The host Face reference no longer matches the Zone read.")
          end

          Hosts.placeable!(row, Hosts.zone_state(@zone_states, row))
        end

        private

        def row(path)
          return @rows[path] if @rows.key?(path)

          @rows[path] = query(Hosts::CONTEXT, "paths" => [path]).fetch("faces").first
        end

        # What the picked Face is, and what to click instead, when no Zone read answers for it.
        def refusal(entities, path)
          @refusals[path] ||= if entities.any? { |entity| Units::STORE.marks?(entity) }
                                ON_WINDOW
                              else
                                NO_HOST.fetch(absence_reason(path))
                              end
        end

        # Zones answers `not_found` for a Face outside the active Building Version too, so the Scope is asked first.
        # Finding it walks the Model's versions, so one lookup serves every refusal until the next refresh.
        def absence_reason(path)
          @scope ||= Scope.active(@session.model)
          ScopeAbsence.reason(@scope, path) ||
            query(Hosts::CONTAINMENT, "paths" => [path]).fetch("paths").first.fetch("reason")
        end

        def type_values(type_id)
          read = query("ph_composer.records.list", "kind" => TYPE_KIND, "ids" => [type_id])
          if (unreadable = read.fetch("unreadable").first)
            raise CodedError.new(unreadable.fetch("code"), unreadable.fetch("message"))
          end

          records = read.fetch("records")
          raise CodedError.new("target.not_found", "There is no Window Type with id #{type_id}.") if records.empty?

          records.first.fetch("values")
        end

        def query(name, params = {})
          result = API.query(:context => @context, :name => name, :params => params)
          unless result.fetch("status") == "completed"
            raise CodedError.new(result.fetch("code"), result.fetch("message"))
          end

          result.fetch("value")
        end
      end
    end
  end
end
