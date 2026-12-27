# frozen_string_literal: true

require_relative "../core/model_settings"

module PhComposer
  # Writes an accepted proposal as one native operation and answers what became of the Model
  # (context/CONTRACTS.md, "Compound proposals"). Dispatch calls it once everything else has been checked.
  #
  # Steps and scopes are called before the operation opens, where an error reaches the caller with nothing
  # written, or inside it, where an error rolls the change back. None is called after the commit, so nothing one
  # raises can replace the committed answer. SketchUp refusing to open the operation is an error before it.
  module Commit
    module_function

    def perform(session, action, engine, proposal, value)
      digest = proposal.digest
      changes = proposal.steps.empty? ? proposal.writes.map(&:kind).uniq : ModelSettings.panel_tags(proposal)
      proposal.capture(session.model)
      # Last, since a permission it checks can lapse while the digest and the pre-image are read.
      proposal.run_commit_checks!
      # Not read from the error's class: a step whose own operation is refused raises the same one.
      opened = false
      begin
        affected = write(session, action, engine, proposal, changes) { opened = true }
      rescue *CONTRIBUTED_ERRORS => error
        raise unless opened

        return failed(session, action, engine, proposal, error)
      end
      # The message names what completed, by the same words the Undo menu shows, so a confirmation reads
      # "Done: Make Zone." rather than a bare "Done.".
      Outcome.completed(:revision => session.revision, :value => value, :effect => "committed",
                        :affected => affected, :findings => proposal.findings, :proposal_digest => digest,
                        :message => "Done: #{action.undo_name}.")
    end

    # Applies the proposal in one operation and answers its affected references. Some steps complete theirs as
    # they apply, so they are read last; copied there too, so one that cannot be copied rolls back. Yields once
    # the operation is open, before anything is written.
    def write(session, action, engine, proposal, changes)
      affected = nil
      session.mutate(:record_kinds => changes) do
        ModelOperation.perform(session.model, action.undo_name) do
          yield
          proposal.apply(session.model, engine)
          affected = DeepCopy.call(proposal.affected)
        end
        true
      end
      affected
    end

    def failed(session, action, engine, proposal, error)
      effect = verified_unchanged?(session.model, engine, proposal) ? "rolled_back" : "unknown"
      reason = error.is_a?(CodedError) ? error : nil
      incident = Diagnostics.incident("operation_failed", error, "operation" => action.name, "effect" => effect,
                                                                 "code" => reason&.code || "operation.failed")
      Outcome.failed(:effect => effect, :revision => session.revision, :reason => reason, :incident => incident,
                     :error => error)
    end

    def verified_unchanged?(model, engine, proposal)
      proposal.unchanged?(model, engine)
    rescue *CONTRIBUTED_ERRORS
      false
    end

    private_class_method :write, :failed, :verified_unchanged?
  end
end
