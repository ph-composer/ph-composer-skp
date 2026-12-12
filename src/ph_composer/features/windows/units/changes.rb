# frozen_string_literal: true

require_relative "identity_step"
require_relative "type_change_step"
require_relative "read_context"

module PhComposer
  module Windows
    module Units
      module Changes
        module_function

        def count(model, type_id)
          Occurrences.all(Scope.file(model)).count { |item| item.record.fetch("window_type_id") == type_id }
        end

        def type(request, proposal, before:, after:)
          return unless DefinitionIndex.resolve(request.model, before.fetch("id"))

          occurrences = Occurrences.all(Scope.file(request.model))
          expected = occurrences.to_h do |item|
            [item.path, Mutation.record(proposal, item)]
          end
          geometry_changed = DefinitionPlan.build(before).signature != DefinitionPlan.build(after).signature
          hosts = {}
          outsiders = nil
          if geometry_changed
            definition = DefinitionIndex.resolve(request.model, before.fetch("id"))
            # The Units on the Type's primary definition move with it; every other outline is a neighbour.
            primary_id = definition.persistent_id
            outsiders = {}
            by_version = version_groups(request.model, occurrences)
            by_version.each do |version_scope, version_items|
              canonical = version_items.select { |item| item.entity.definition.persistent_id == primary_id }
              next unless canonical.any? { |item| item.entity.glued_to }

              reads = ReadContext.new(request.with(:scope => version_scope.allowing_version_lock))
              outsiders.merge!(reads.outsider_outlines(:except => canonical.map(&:path)))
              canonical.each { |item| hosts[item.path] = reads.host(item) if item.entity.glued_to }
            end
          end
          step = TypeChangeStep.new(:model => request.model, :before => before, :after => after,
                                    :expected_records => expected, :hosts => hosts, :outsider_outlines_m => outsiders)
          step.findings.each { |finding| proposal.add_finding(finding) }
          proposal.add_step(step, :scopes => [step.scope]) if step.needed?
        end

        def version_groups(model, occurrences)
          scopes = Scope.all_version_scopes(model)
          return [[scopes.first, occurrences]] if scopes.length == 1 && !scopes.first.versioned?

          prefixed = scopes.map { |scope| [scope, scope.entry&.path] }
          grouped = Hash.new { |hash, key| hash[key] = [] }
          occurrences.each do |item|
            path = item.path
            match = prefixed.find do |_s, prefix|
              prefix && path.length >= prefix.length && path[0, prefix.length] == prefix
            end
            grouped[match&.first] << item if match
          end
          grouped.to_a
        end
        private_class_method :version_groups
      end
    end
  end
end
