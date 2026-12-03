# frozen_string_literal: true

module PhComposer
  # The generation of every section sent to one panel page. A delta rebuilds every dirty section,
  # so the unchanged sections were already represented at their current generations.
  class PanelPresentation
    attr_reader :session, :sequence, :header, :generations, :sections

    def initialize(session, sequence)
      @session = session&.id
      @sequence = sequence
      @sections = Registry.current.snapshot_sections.values
      @generations = session&.panel_generations&.for_publication
      @header = snapshot_header(session) if session
    end

    def message(session, previous: nil)
      return ["panel.snapshot", PanelPresence.empty_snapshot.merge(order)] unless session

      delta = delta_base?(previous)
      changed = delta ? sections.select { |section| dirty?(section, previous) } : sections
      payload = Snapshot.build(yield, :sections => changed).merge(order).merge("edit_path" => edit_path(session.model))
      require_replacement if payload.fetch("sections").values.any? { |outcome| outcome["code"] == "session.busy" }
      return ["panel.delta", payload.merge("base_sequence" => previous.sequence)] if delta

      session.panel_generations.remember_definitions { ContainerWatch.for(session).definitions_by_instance }
      ["panel.snapshot", payload.merge(header)]
    end

    def require_replacement
      @requires_replacement = true
    end

    def requires_replacement?
      @requires_replacement
    end

    private

    def order
      { "presentation_sequence" => sequence }
    end

    def delta_base?(previous)
      previous && !previous.requires_replacement? && previous.session == session && previous.header == header &&
        previous.sections == sections &&
        previous.generations.fetch(:model) == generations.fetch(:model)
    end

    def dirty?(section, previous)
      dependencies = section.dependencies
      return true if dependencies.nil? || dependencies == :always

      dependencies.any? do |dependency|
        previous.generations.fetch(dependency) != generations.fetch(dependency)
      end
    end

    def snapshot_header(session)
      { "product" => EXTENSION_NAME, "version" => VERSION, "file_name" => File.basename(session.model.path.to_s),
        "preferences" => Preferences.snapshot }
    end

    # The names of the groups and components the user has opened for editing, outermost first.
    def edit_path(model)
      Array(model.active_path).map do |instance|
        name = instance.respond_to?(:name) ? instance.name.to_s : ""
        definition = instance.definition if name.empty? && instance.respond_to?(:definition)
        definition.respond_to?(:name) ? definition.name.to_s : name
      end
    end
  end
end
