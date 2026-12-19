# frozen_string_literal: true

require_relative "building_versions"
require_relative "scope"

module PhComposer
  # Where a command that makes a building object puts it, for every command that makes one: Make Zone, Create
  # Space and the line groups. Drawn in the active Building Version, the object stays there; drawn outside every
  # version, it moves into the active one, since no read sees it outside. `containers` are the Groups from the
  # root to what the object is made from.
  module BuildingPlacement
    module_function

    # Why the command refuses, as `[code, message]`, or nil when it may run.
    def refusal(scope, containers)
      return unindexed_refusal(scope.model, containers) unless scope.versioned?

      scope.require_writable!
      entry = scope.entry
      if containers.none? { |entity| BuildingVersions.version_entity?(entity) }
        BuildingVersions.find_writable_entry!(scope.model, entry.id, entry.path)
        return nil
      end

      scope.check_site_path!(containers)
      return nil unless entry.entity.respond_to?(:locked?) && entry.entity.locked?

      ["target.locked", "Building Version \"#{entry.name}\" is locked."]
    rescue CodedError => error
      [error.code, error.message]
    end

    # Whether the object has to move into the active version: the file has versions and `containers` do not
    # include the active one's Group.
    def adopts?(scope, containers)
      scope.versioned? && containers.none? { |entity| entity.equal?(scope.entry&.entity) }
    end

    # Rollback scopes for adopting a new object into the active Building Version.
    def adoption_scopes(scope, base_scope)
      [base_scope, Operations::EntityScope.new(scope.entry.path, :members => []), BuildingVersions::MutationScope.new]
    end

    # A file holding Building Groups with no Building Versions state record is damaged: nothing says which
    # version is active, so nothing is made in it.
    def unindexed_refusal(model, containers)
      unless BuildingVersions.index(model).empty?
        return ["record.unreadable", "The file has Building Groups without a Building Versions state record."]
      end
      return nil unless containers.any? { |entity| BuildingVersions.version_entity?(entity) }

      ["target.wrong_hierarchy", "That is inside a Building Group without a Building Versions state record."]
    end
    private_class_method :unindexed_refusal
  end
end
