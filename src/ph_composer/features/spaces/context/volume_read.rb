# frozen_string_literal: true

module PhComposer
  module Spaces
    # The part of the Volume inventory whose truth follows the edit path. The panel keeps only the
    # inventory's paths grouped by parent, so this read revisits the affected Volumes without
    # measuring Floors or walking an unrelated collection.
    class VolumeContextRead
      SECTION = "#{FEATURE_ID}.volume_context".freeze
      QUERY = "#{SECTION}.get".freeze

      def self.for(session)
        session.feature_state(:spaces_volume_context) { new }
      end

      def self.read(request)
        active = EditContext.current(request.model)
        ids = active.map(&:persistent_id)
        paths = if request.snapshot_reads&.model_generation
                  self.for(request.session).paths(request.session.panel_generations.model_generation, ids)
                else
                  active_volumes(active)
                end
        lookup = OccurrencePath::Lookup.new(request.model)
        { "edit_path" => ids, "volumes" => paths.filter_map { |path| status(request.model, lookup, path, ids) } }
      end

      def self.active_volumes(active)
        parent_path = []
        active.flat_map do |instance|
          parent_path = parent_path + [instance.persistent_id]
          children = OccurrencePath.contents(instance).filter_map do |entity|
            parent_path + [entity.persistent_id] if Protection.volume?(entity)
          end
          Protection.volume?(instance) ? [parent_path] + children : children
        end.uniq
      end

      def self.status(model, lookup, path, active)
        entity = Occurrences.entity_at(model, path, :lookup => lookup)
        return unless entity && Protection.volume?(entity)

        record = VOLUME_STORE.read(entity)
        return unless record

        Spaces.validate!(VOLUME, record)
        volume = VolumeOccurrence.new(:entity => entity, :path => path, :record => record)
        row = { "reference" => volume.reference, "open" => active[0, path.length] == path,
                "moved" => Navigation.moved?(model, volume), "protected" => entity.locked?,
                "values" => record }
        row.slice("reference", "open", "moved").merge("findings" => Findings.volume_context(row))
      end

      def remember(generation, active, rows)
        @generation = generation
        @baseline = active
        paths = rows.flat_map { |space| space.fetch("volumes").map { |volume| volume.dig("reference", "entity_path") } }
        @by_parent = paths.group_by { |path| path[-2] }
      end

      def paths(generation, active)
        return [] unless @generation == generation

        # A Volume on the path is a child of one of these containers. Include the inventory's
        # original context so leaving it can restore status for those rows as well.
        (@baseline | active).flat_map { |id| @by_parent.fetch(id, []) }
      end
    end
  end
end
