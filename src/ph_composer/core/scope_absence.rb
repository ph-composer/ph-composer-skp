# frozen_string_literal: true

require_relative "scope"

module PhComposer
  # Why a Scope leaves out an entity, for a tool that has to tell the user what the pointer is over.
  module ScopeAbsence
    module_function

    # Why `scope` leaves out the entity a root-to-entity path names, or nil when it holds it: `not_found` (a step
    # missing or repeated), `outside_version` (in another Building Version, or in a Zone outside this one) or
    # `outside_zone` (in the Model, in no Zone). With no active version to be outside of, it raises the Scope's own
    # refusal, which says how to get one back.
    def reason(scope, path)
      entities = OccurrencePath.along(scope, path, :lookup => OccurrencePath::Lookup.new(scope.model))
      return "not_found" unless entities
      return nil if scope.contains_entities?(entities)

      scope.require_writable! unless scope.readable?
      others = entities.reject { |entity| entity.equal?(scope.entry&.entity) }
      in_building = others.any? do |entity|
        BuildingVersions.version_entity?(entity) || Records::EntityStore.reports_outside_version?(entity)
      end
      in_building ? "outside_version" : "outside_zone"
    end
  end
end
