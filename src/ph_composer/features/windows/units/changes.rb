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

          expected = Occurrences.all(Scope.file(request.model)).to_h do |item|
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
            Scope.all_version_scopes(request.model).each do |version_scope|
              reads = ReadContext.new(request.with(:scope => version_scope))
              canonical = reads.occurrences.select { |item| item.entity.definition.persistent_id == primary_id }
              outsiders.merge!(reads.outsider_outlines(:except => canonical.map(&:path)))
              canonical.each { |item| hosts[item.path] = reads.host(item) if item.entity.glued_to }
            end
          end
          step = TypeChangeStep.new(:model => request.model, :before => before, :after => after,
                                    :expected_records => expected, :hosts => hosts, :outsider_outlines_m => outsiders)
          step.findings.each { |finding| proposal.add_finding(finding) }
          proposal.add_step(step, :scopes => [step.scope]) if step.needed?
        end
      end
    end
  end
end
