# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  class Error < StandardError; end

  # What a boundary that runs contributed code answers as an unexpected failure. An unimplemented method or a
  # failed `require` raises a ScriptError and unbounded recursion a SystemStackError; neither is a
  # StandardError. Anything else, such as Interrupt or SystemExit, is left to reach the caller.
  CONTRIBUTED_ERRORS = [StandardError, ScriptError, SystemStackError].freeze #: Array[singleton(Exception)]

  # The message is written for the user and may be shown verbatim.
  class UserError < Error; end

  # A user-facing error that also carries a stable code a caller can key behavior on. The codes are
  # listed in context/CONTRACTS.md, "Outcomes and codes".
  class CodedError < UserError
    attr_reader :code #: String
    attr_reader :detail #: untyped

    # `detail` is structured data a caller needs to act on the refusal, so that it reads values
    # rather than parsing them back out of the message.
    #
    # @rbs (String | Symbol code, String message, ?untyped detail) -> void
    def initialize(code, message, detail = nil)
      @code = code.to_s
      @detail = detail
      super(message)
    end
  end

  # The message is for diagnostics. The user sees a generic line; the class name goes to the log.
  class InternalError < Error; end
end
