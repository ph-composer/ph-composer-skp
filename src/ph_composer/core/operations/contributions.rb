# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Operations
    # What a proposal held before a nested contributor ran, so the foundation can check the contributor
    # only added to it. A participant may stage new writes, steps and findings; it may not remove or
    # change one an earlier contributor made. New record writes are confined to the contributor's owner
    # while it runs (Records::ChangeSet#guarded), so this checks the prefix alone. A bare
    # Records::ChangeSet, which has writes only, is accepted as a proposal without steps or findings.
    module Contributions
      Snapshot = Data.define(
        :writes, #: Array[Records::ChangeSet::Write]
        :steps, #: Array[untyped]
        :descriptors, #: Array[untyped]
        :findings #: Array[untyped]
      )

      module_function

      # Staged writes are frozen whole (Records::ChangeSet#put), so the snapshot keeps the writes themselves: a
      # copy would cost the size of the proposal on every contribution.
      #
      # @rbs (Proposal | Records::ChangeSet proposal) -> Snapshot
      def snapshot(proposal)
        Snapshot.new(:writes => proposal.writes,
                     :steps => steps(proposal).dup, :descriptors => descriptors(steps(proposal)),
                     :findings => DeepCopy.call(findings(proposal)))
      end

      # Raises `proposal.contribution_replaced` unless every earlier write, step and finding is still
      # there, in order: writes and findings by value, steps by identity and by descriptor, so a step
      # whose payload was edited in place counts as changed.
      #
      # @rbs (Proposal | Records::ChangeSet proposal, Snapshot before) -> void
      def preserved!(proposal, before)
        writes = proposal.writes.first(before.writes.length)
        steps = steps(proposal).first(before.steps.length)
        kept = writes.length == before.writes.length &&
               writes.zip(before.writes).all? { |now, was|
                 now.equal?(was) || (!was.nil? && now.descriptor == was.descriptor)
               } &&
               findings(proposal).first(before.findings.length) == before.findings &&
               steps.length == before.steps.length && steps.zip(before.steps).all? { |now, was| now.equal?(was) } &&
               descriptors(steps) == before.descriptors
        return if kept

        raise CodedError.new("proposal.contribution_replaced",
                             "A participant removed or changed what an earlier contributor proposed.")
      end

      # @rbs (untyped proposal) -> Array[untyped]
      def steps(proposal)
        proposal.respond_to?(:steps) ? proposal.steps : []
      end

      # @rbs (Array[untyped] steps) -> Array[untyped]
      def descriptors(steps)
        DeepCopy.call(steps.map(&:descriptor))
      end

      # @rbs (untyped proposal) -> Array[untyped]
      def findings(proposal)
        proposal.respond_to?(:findings) ? proposal.findings : []
      end
      private_class_method :steps, :descriptors, :findings
    end
  end
end
