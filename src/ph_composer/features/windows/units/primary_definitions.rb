# frozen_string_literal: true

require_relative "definition_geometry"
require_relative "definition_index"
require_relative "definition_plan"
require_relative "definition_writer"
require_relative "native_unit"

module PhComposer
  module Windows
    module Units
      # The primary definitions one step places Units from, one per Type: read and checked at preview, proved
      # unchanged at apply, and created there for a Type that has none yet. A Type in `new_type_ids` is
      # written by the same proposal, so it must not be stored when the step runs.
      class PrimaryDefinitions
        def initialize(model, types, new_type_ids: [])
          @types = DeepCopy.call(types.uniq { |type| type.fetch("id") })
          @new_type_ids = new_type_ids.dup.freeze
          @index = DeepCopy.call(DefinitionIndex.read(model))
          @index.each_key { |id| DefinitionIndex.resolve(model, id) }
          @before = stored_types.each_with_object({}) do |type, found|
            definition = DefinitionIndex.resolve(model, type.fetch("id"))
            next unless definition

            NativeUnit.check_primary!(definition, :type_id => type.fetch("id"), :plan => DefinitionPlan.build(type))
            found[type.fetch("id")] = { "id" => definition.persistent_id,
                                        "before" => DefinitionGeometry.capture(definition) }
          end
        end

        # The persistent ids of the definitions that already exist.
        def ids
          @before.values.map { |row| row.fetch("id") }
        end

        def descriptor
          { "types" => @types, "new_type_ids" => @new_type_ids, "index_before" => @index,
            "definitions_before" => @before }
        end

        # Refuses when a Type, the index or a definition is not what the preview read.
        def verify!(model)
          @new_type_ids.each do |id|
            next unless Types::KIND.store.ids(model).include?(id) || DefinitionIndex.read(model).key?(id)

            NativeUnit.changed!("The new Window Type's identity is already in use.")
          end
          unless stored_types.all? { |type| Types::KIND.store.read(model, type.fetch("id")) == type }
            NativeUnit.changed!("The authored Window Type changed after preview.")
          end
          NativeUnit.changed!("The Window definition index changed after preview.") unless
            DefinitionIndex.read(model) == @index
          @before.each do |type_id, row|
            definition = DefinitionIndex.resolve(model, type_id)
            unless definition && DefinitionGeometry.capture(definition) == row.fetch("before")
              NativeUnit.changed!("The canonical Window definition changed after preview.")
            end
          end
        end

        # `type`'s primary definition, drawn from `plan` and indexed the first time a Type without one is asked
        # for. Writes to the Model, so only a step's apply calls it, after `verify!`.
        def resolve_or_create(model, type, plan)
          existing = DefinitionIndex.resolve(model, type.fetch("id"))
          return existing if existing

          index = DefinitionIndex.read(model)
          created = DefinitionWriter.create(:model => model, :type => type, :plan => plan)
          DefinitionIndex.write(model, index.merge(type.fetch("id") => created.persistent_id), :expected => index)
          created
        end

        private

        def stored_types
          @types.reject { |type| @new_type_ids.include?(type.fetch("id")) }
        end
      end
    end
  end
end
