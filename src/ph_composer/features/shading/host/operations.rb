# frozen_string_literal: true

module PhComposer
  module Shading
    # Assign and Clear over explicit references. Each resolves every target strictly, so a stale path refuses
    # the whole command; judges each with Eligibility; and writes what can change in one step, so the command is
    # one native operation and one Undo step. What cannot change is named in `left_out` with its code. The
    # command refuses whole only when every target is left out; the dispatcher owns the operation.
    module Operations
      module_function

      def assign(request, proposal, targets:)
        run(request, proposal, targets, :done => "assigned", :change => "created", :verb => "take the mark") do |facts|
          Eligibility.assign(facts)
        end
      end

      def clear(request, proposal, targets:)
        run(request, proposal, targets, :done => "cleared", :change => "removed", :verb => "lose a mark") do |facts|
          Eligibility.clear(facts)
        end
      end

      def run(request, proposal, targets, done:, change:, verb:)
        # The params schema bounds `targets` at Mark::TARGET_LIMIT.
        paths = targets.map { |target| target.fetch("entity_path") }.uniq
        result = { done => [], "unchanged" => [], "left_out" => [] }
        Targets.facts(request, paths).each do |facts|
          decision = yield(facts)
          entry = { "entity_path" => facts.path }
          entry.merge!(decision.refusal) if decision.refusal
          result.fetch(decision.outcome) << entry
        end
        changed = result.fetch(done)
        refuse!(result, verb) if changed.empty? && result.fetch("unchanged").empty?

        propose(request.model, proposal, changed, change)
        result
      end

      # Every target left out: the first one's code, with the whole result in the detail.
      def refuse!(value, verb)
        rows = value.fetch("left_out")
        first = rows.first
        message = if rows.length == 1
                    first.fetch("message")
                  else
                    "None of the #{rows.length} entities can #{verb}. The first: #{first.fetch('message')}"
                  end
        raise CodedError.new(first.fetch("code"), "#{message} Nothing was written.", value)
      end

      def propose(model, proposal, references, change)
        return if references.empty?

        updates = references.map do |row|
          { "entity_path" => row.fetch("entity_path"), "change" => change, "marked" => change == "removed" }
        end
        paths = references.map { |row| member_path(model, row.fetch("entity_path")) }
        scopes = PhComposer::Operations::EntityScope.for_members(paths)
        proposal.add_step(Mark::WriteStep.new(:updates => updates), :scopes => scopes)
      end

      # EntityScope can resolve only Groups. Capture the first component and everything in it when the
      # mark lies inside one, otherwise the marked entity itself.
      def member_path(model, path)
        entities = Targets.resolve!(model, path)
        component = entities.index { |entity| entity.is_a?(Sketchup::ComponentInstance) }
        component ? path.take(component + 1) : path
      end
    end
  end
end
