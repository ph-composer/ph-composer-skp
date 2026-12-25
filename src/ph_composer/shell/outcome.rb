# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  # The one result shape every public query and operation answers with (context/CONTRACTS.md,
  # "Outcomes and codes"):
  #
  #   {"status": "completed", "code": "ok", "message": "...", "effect": "committed", "revision": 7,
  #    "value": {...}, "affected": [{"kind": "...", "id": "...", "change": "updated"}],
  #    "findings": [...], "detail": null}
  #
  # `status` says how the request ended, `effect` what happened to the Model, `code` why. Fields are
  # nested and named; a handler's value never merges into the envelope.
  module Outcome
    NOTHING_WRITTEN = "Nothing was written." #: String
    ROLLED_BACK = "The change could not be completed. No changes were retained." #: String
    # The abort ran, but the unchanged-data check failed or could not run, so the message cannot
    # confirm that nothing changed.
    UNVERIFIED = "The change could not be completed, and PH-Composer could not confirm that the Model " \
                 "is unchanged. Check the Model before continuing." #: String

    STATUSES = %w[completed refused failed busy pending cancelled].freeze #: Array[String]
    EFFECTS = %w[none committed rolled_back unknown].freeze #: Array[String]
    # The envelope as JSON Schema, published by discovery so a client can check what it reads.
    SCHEMA = {
      "type" => "object", "additionalProperties" => false,
      "required" => %w[status code message effect revision value affected findings detail proposal_digest],
      "properties" => {
        "status" => { "type" => "string", "enum" => STATUSES }, "code" => { "type" => "string" },
        "message" => { "type" => "string" }, "effect" => { "type" => "string", "enum" => EFFECTS },
        "revision" => { "type" => %w[integer null] },
        "value" => { "type" => %w[object array string number integer boolean null],
                     "description" => "The operation's result, as its result schema says; null unless completed." },
        "affected" => { "type" => "array", "items" => { "type" => "object" } },
        "findings" => { "type" => "array", "items" => { "type" => %w[object string] },
                        "description" => "Advisory rows; a params refusal lists its schema problems as strings." },
        "detail" => { "type" => %w[object null] }, "proposal_digest" => { "type" => %w[string null] },
        "sequence" => { "type" => "integer",
                        "description" => "The mutation sequence an agent connection assigned; only on its invoke " \
                                         "and outcome results." }
      }
    }.freeze #: Hash[String, untyped]

    module_function

    # @rbs (revision: Integer?, ?value: untyped, ?effect: String, ?affected: Array[Hash[String, untyped]],
    #       ?findings: Array[untyped], ?proposal_digest: String?, ?message: String) -> Hash[String, untyped]
    def completed(revision:, value: nil, effect: "none", affected: [], findings: [], proposal_digest: nil,
                  message: "Done.")
      build("completed", "ok", message, effect, revision, :value => value, :affected => affected,
                                                          :findings => findings, :proposal_digest => proposal_digest)
    end

    # A preview and an invocation can raise the same refusal. Only the mutation reports that
    # nothing was written, even when a shared handler already supplied that sentence.
    #
    # @rbs (String code, String message, revision: Integer?, ?status: String, ?mutation: bool,
    #       ?findings: Array[untyped], ?detail: Hash[String, untyped]?) -> Hash[String, untyped]
    def refused(code, message, revision:, status: "refused", mutation: false, findings: [], detail: nil)
      text = if mutation
               message.end_with?(NOTHING_WRITTEN) ? message : "#{message} #{NOTHING_WRITTEN}"
             else
               message.delete_suffix(" #{NOTHING_WRITTEN}")
             end
      build(status, code, text, "none", revision, :findings => findings, :detail => detail)
    end

    # What an unexpected failure may say about itself: the log's reference and the kind of error. The
    # error's message stays in the log.
    #
    # @rbs (String incident, Exception error) -> Hash[String, String?]
    def failure_detail(incident, error)
      { "incident" => incident, "error_class" => error.class.name }
    end

    # `incident` is the log's reference for an unexpected failure (Diagnostics.incident).
    #
    # @rbs (effect: String, revision: Integer?, ?reason: CodedError?,
    #       ?incident: String?, ?error: Exception?) -> Hash[String, untyped]
    def failed(effect:, revision:, reason: nil, incident: nil, error: nil)
      message = effect == "rolled_back" ? ROLLED_BACK : UNVERIFIED
      code = effect == "rolled_back" ? "operation.failed" : "operation.rollback_unverified"
      # A declared domain failure remains actionable even when it arose during a native cut.
      # Keep rollback certainty separate; never expose an unexpected exception's message.
      detail = reason && { "cause" => reason.code, "detail" => copied_detail(reason) } #: Hash[String, untyped]?
      detail = (detail || {}).merge("incident" => incident) if incident
      detail = detail.merge("error_class" => error.class.name) if detail && incident && error && !reason
      # A step's reason may end by saying nothing was written. Once the operation has opened only the
      # rollback check can say that, so `message` alone does.
      cause = reason ? reason.message.delete_suffix(NOTHING_WRITTEN).rstrip : ""
      message = "#{cause} #{message}" unless cause.empty?
      build("failed", code, message, effect, revision, :detail => detail)
    end

    # The reason's detail, or nil when it cannot be copied, such as one that holds itself: what became of the
    # Model is still reported.
    #
    # @rbs (CodedError reason) -> untyped
    def copied_detail(reason)
      DeepCopy.call(reason.detail)
    rescue *CONTRIBUTED_ERRORS
      nil
    end

    # @rbs (String status, String code, String message, String effect, Integer? revision, ?value: untyped,
    #       ?affected: Array[Hash[String, untyped]], ?findings: Array[untyped],
    #       ?detail: Hash[String, untyped]?, ?proposal_digest: String?) -> Hash[String, untyped]
    def build(status, code, message, effect, revision, value: nil, affected: [], findings: [], detail: nil,
              proposal_digest: nil)
      {
        "status" => status, "code" => code, "message" => message, "effect" => effect, "revision" => revision,
        "value" => value, "affected" => affected, "findings" => findings, "detail" => detail,
        "proposal_digest" => proposal_digest
      }
    end
  end
end
