# frozen_string_literal: true

module PhComposer
  module Underlays
    # Imports one chosen drawing inside the action's operation, so the import, the Group and the tag are one Undo
    # step (Route A, context/SKETCHUP_HOST_BEHAVIOR.md, "CAD import"). In order:
    #
    # 1. Copy the chosen bytes to a private temporary file and check its SHA-256 (Files.stage).
    # 2. `DefinitionList#import` it, with no dialog, into an unplaced definition.
    # 3. Add an empty Group at the Model root and write the mark on it before it holds anything, so the container
    #    watch passes it by and never reads the drawing.
    # 4. Place one instance of the definition in it, not exploded, on Untagged rather than the active tag.
    # 5. In the definitions the import made, at every depth: erase all but Edges, Groups and components and put
    #    everything on Untagged. A definition that was in the Model before is never changed. A definition whose
    #    Ruby objects disagree with their typename is first swapped for a copy that reads correctly (#rewrap).
    # 6. Remove the tags the import made, and no others. Fail underlay.holds_other when a definition that was in
    #    the Model before, used by the drawing, holds more than Edges (Markable.count_edges), and underlay.empty
    #    when no Edge is left.
    # 7. Put the Group on a new tag of its own in the CAD Underlays folder, and lock it.
    #
    # Any failure aborts the operation; the outcome, not the step's message, says whether that was verified.
    class ImportStep
      # The options CU-S1 measured: no dialog, the drawing's own origin, and nothing merged or oriented.
      OPTIONS = { :preserve_origin => true, :merge_coplanar_faces => false, :orient_faces => false,
                  :import_materials => false, :show_summary => false }.freeze
      # The typenames cleanup keeps; an entity reporting one of them is never erased.
      GEOMETRY = %w[Edge Group ComponentInstance].freeze
      private_constant :GEOMETRY

      attr_reader :affected

      def initialize(chosen:, id:, name:)
        @chosen = chosen
        @id = id
        @name = name
        @affected = [{ "kind" => "underlay", "change" => "created", "reference" => { "id" => id } }].freeze
      end

      # The file's name and checksum, never its path.
      def descriptor
        { "name" => "underlay_import", "id" => @id, "underlay_name" => @name, "file_name" => @chosen.file_name,
          "source_sha256" => @chosen.sha256 }
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        Files.stage(@chosen) { |copy| import(model, copy) }
      end

      private

      def import(model, copy)
        definitions_before = model.definitions.to_a.to_h { |definition| [definition.persistent_id, true] }
        tags_before = model.layers.to_a.to_h { |tag| [tag.persistent_id, true] }
        definition = read(model, copy)
        tag = Drawing.add_tag(model, @name)
        group = OccurrencePath.root_entities(model).add_group
        @model = model
        @wrapper = group
        group.name = @name
        Schema::STORE.write(group, record(tag))
        untagged = model.layers[0]
        group.entities.add_instance(definition, Geom::Transformation.new).layer = untagged
        clean(definition, definitions_before, untagged, {})
        remove_made_tags(model, tags_before.merge(tag.persistent_id => true))
        check_contents!(group)
        group.layer = tag
        group.locked = true
      end

      def read(model, copy)
        definition = model.definitions.import(copy, OPTIONS)
        raise IOError, "no definition" unless definition.is_a?(Sketchup::ComponentDefinition)

        definition
      rescue IOError, ArgumentError, SystemCallError, TypeError
        raise CodedError.new("underlay.import_failed", "SketchUp could not read the drawing."), :cause => nil
      end

      def record(tag)
        { "schema_version" => Schema::SCHEMA_VERSION, "id" => @id, "kind" => "plan",
          "file_name" => @chosen.file_name, "source_sha256" => @chosen.sha256, "fit" => nil,
          "tag_persistent_id" => tag.persistent_id }
      end

      # Cleans one definition the import made and those it holds, once each. An instance of a definition that was
      # in the Model before is put on Untagged, and its definition is left as it is.
      def clean(definition, before, untagged, seen)
        return if before.key?(definition.persistent_id) || seen.key?(definition.persistent_id)

        seen[definition.persistent_id] = true
        definition = rewrap(definition, before, seen) if miswrapped?(definition.entities)
        entities = definition.entities
        doomed = entities.to_a.reject { |entity| Markable.drawing_element?(entity) }
        entities.erase_entities(doomed) unless doomed.empty?
        entities.to_a.each do |entity|
          entity.layer = untagged
          clean(entity.definition, before, untagged, seen) unless entity.is_a?(Sketchup::Edge)
        end
      end

      # SketchUp 26.1 on Mac can hand Ruby a Layer object whose typename is Edge for a block or solid hatch in a
      # definition the import made (SKETCHUP_HOST_BEHAVIOR.md). Cleanup would erase it as a non-Edge, so it is
      # never erased.
      def miswrapped?(entities)
        entities.to_a.any? do |entity|
          !Markable.drawing_element?(entity) && entity.respond_to?(:typename) && GEOMETRY.include?(entity.typename)
        end
      end

      # A copy of the definition reads correctly. Make one with a second, temporary instance (Make Unique does
      # nothing to a definition's only instance), move every instance of the import's definition onto the copy
      # and remove the original, now unused. Only a definition the import made gets here, so no definition or
      # instance that was in the Model before changes. Fails, erasing nothing, when the copy reads wrong too.
      def rewrap(original, before, seen)
        inconsistent! unless original.instances.all? { |instance| instance.is_a?(Sketchup::ComponentInstance) }
        temporary = @wrapper.entities.add_instance(original, Geom::Transformation.new)
        temporary.make_unique
        copy = temporary.definition
        @wrapper.entities.erase_entities([temporary])
        inconsistent! unless rewrapped?(copy, original, before)
        original.instances.each { |instance| instance.definition = copy }
        inconsistent! unless original.instances.empty?
        @model.definitions.remove(original)
        seen[copy.persistent_id] = true
        copy
      end

      def rewrapped?(copy, original, before)
        copy.is_a?(Sketchup::ComponentDefinition) && !copy.equal?(original) && !before.key?(copy.persistent_id) &&
          !miswrapped?(copy.entities)
      end

      def inconsistent!
        raise CodedError.new("underlay.import_failed", "SketchUp reported inconsistent drawing geometry. " \
                                                       "Reopen the Model and try again.")
      end

      # The tags the import made, never the active tag or one that was there before.
      def remove_made_tags(model, before)
        model.layers.to_a.each do |made|
          next if before.key?(made.persistent_id) || Drawing.same_tag?(model.active_layer, made.persistent_id)

          model.layers.remove(made)
        end
      end

      # Every definition the drawing reaches, those that were there before too, holds only Edges, Groups and
      # components, and at least one Edge.
      def check_contents!(group)
        edges = Markable.count_edges(group.entities, {})
        if edges.nil?
          raise CodedError.new("underlay.holds_other", "The drawing uses a component already in this Model that " \
                                                       "holds more than Edges, and that component is left as it is.")
        end
        return unless edges.zero?

        raise CodedError.new("underlay.empty", "The drawing holds no Edges once Faces, text and the file's " \
                                               "layers are removed.")
      end
    end
  end
end
