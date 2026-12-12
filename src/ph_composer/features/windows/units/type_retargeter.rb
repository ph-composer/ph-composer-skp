# frozen_string_literal: true

require_relative "swap_step"
require_relative "remove_step"
require_relative "read_context"
require_relative "identity_step"
require_relative "type_cleanup_step"

module PhComposer
  module Windows
    module Units
      module TypeRetargeter
        module_function

        def install(feature)
          feature.reference_retargeter("#{FEATURE_ID}.units.retarget_type", :target_kind => TYPE_KIND) do |request,
 proposal, from:, to:|
            retarget(request, proposal, :from => from, :to => to)
          end
        end

        # Types::Operations.delete has already prepared identity repairs. Reference removals retain
        # the original inventory preimages; native steps consume the projected post-repair records.
        def retarget(request, proposal, from:, to:)
          occurrences = Occurrences.all(Scope.file(request.model))
          items = occurrences.select { |item| item.record.fetch("window_type_id") == from }
          expected = occurrences.to_h { |item| [item.path, Mutation.record(proposal, item)] }
          target = to && request.engine.find(TYPE_KIND, to)
          plan = if target && !items.empty?
                   swap(request, proposal, items, expected, target)
                 else
                   remove(request, proposal, occurrences, items, expected)
                 end
          cleanup(request, proposal, request.engine.find(TYPE_KIND, from),
                  :moved_ids => items.map { |item| item.entity.persistent_id }, :target_type => target)
          plan
        end

        def cleanup(request, proposal, type, moved_ids: [], target_type: nil)
          step = TypeCleanupStep.new(:model => request.model, :type_id => type.fetch("id"),
                                     :moved_ids => moved_ids, :target_type => target_type)
          proposal.add_step(step, :scopes => [step.scope]) if step.needed?
        end

        def swap(request, proposal, items, expected, target)
          outsiders = {}
          hosts = {}
          prefixed = Scope.all_version_scopes(request.model).map { |scope| [scope, scope.entry&.path] }
          grouped = items.group_by do |item|
            path = item.path
            prefixed.find do |_s, prefix|
              prefix.nil? || (path.length >= prefix.length && path[0, prefix.length] == prefix)
            end&.first || Scope.for_path(request.model, path)
          end
          grouped.each do |version_scope, version_items|
            reads = ReadContext.new(request.with(:scope => version_scope.allowing_version_lock))
            outsiders.merge!(reads.outsider_outlines(:except => version_items.map(&:path)))
            version_items.each { |item| hosts[item.path] = reads.host(item) }
          end
          source = request.engine.find(TYPE_KIND, items.first.record.fetch("window_type_id"))
          step = SwapStep.new(:model => request.model, :target_type => target, :expected_records => expected,
                              :outsider_outlines_m => outsiders, :all_versions => true,
                              :items => items.map do |item|
                                          { :reference => item.reference, :expected_record => expected.fetch(item.path),
                                            :from_type => source, :host => hosts.fetch(item.path) }
                                        end)
          proposal.add_step(step, :scopes => [step.scope]) if step.needed?
          step.reference_plan
        end

        def remove(request, proposal, occurrences, items, expected)
          steps = items.map do |item|
            RemoveStep.new(:model => request.model, :reference => item.reference,
                           :expected_record => expected.fetch(item.path))
          end
          occs_by_scope = occurrences.group_by { |item| Scope.for_path(request.model, item.path) }
          items.zip(steps).group_by { |item, _step| Scope.for_path(request.model, item.path) }
               .each do |version_scope, pairs|
            version_items = pairs.map(&:first)
            version_steps = pairs.map(&:last)
            version_removed = version_items.to_set(&:path)
            version_occs = occs_by_scope.fetch(version_scope, [])
            version_plan = reference_plan(version_occs, version_removed, version_items, version_steps, expected)
            engine = version_scope == request.scope ? request.engine : Records::Engine.new(version_scope,
                                                                                           request.registry.catalog)
            version_steps.each do |step|
              engine.check_identity_removal!(REFERENCE_KIND, step.affected.first.fetch("id"),
                                             :change_set => proposal.record_changes, :reference_plan => version_plan)
            end
          end
          steps.each do |step|
            path = step.affected.first.fetch("reference").fetch("entity_path")
            proposal.add_step(step, :scopes => [MutationScope.new(:path => path),
                                                PhComposer::Operations::EntityScope.new(path[0...-1])])
          end
          reference_plan(occurrences, items.to_set(&:path), items, steps, expected)
        end

        def reference_plan(occurrences, removed_paths, items, steps, expected)
          Records::ReferencePlan.new(
            :entries => occurrences.reject { |item| removed_paths.include?(item.path) }.map do |item|
              Records::ReferenceEntry.new(:kind => REFERENCE_KIND, :key => item.path,
                                          :record => expected.fetch(item.path))
            end,
            :removals => steps.zip(items).map { |step, item| step.removal(:before_record => item.record) }
          )
        end
        private_class_method :swap, :remove, :reference_plan
      end
    end
  end
end
