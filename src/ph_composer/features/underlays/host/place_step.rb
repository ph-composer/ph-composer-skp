# frozen_string_literal: true

module PhComposer
  module Underlays
    # Sets an underlay's transformation to its fit and writes the fit and kind to its mark, in one step. The Group
    # stays locked: Ruby can transform a locked Group (context/SKETCHUP_HOST_BEHAVIOR.md). The record as planned is
    # checked again first, so a change since refuses target.changed rather than writing over it.
    class PlaceStep
      attr_reader :affected

      def initialize(id:, before:, fit:)
        @id = id
        @before = DeepCopy.frozen(before)
        @fit = fit
        @affected = [{ "kind" => "underlay", "change" => "updated", "reference" => { "id" => id } }].freeze
      end

      def descriptor
        { "name" => "underlay_place", "id" => @id, "kind" => @fit.kind, "fit" => Reads.stored_fit(@fit),
          "matrix" => @fit.matrix }
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        found = Steps.current!(model, @id, @before)
        found.group.transformation = Drawing.transformation(@fit.matrix)
        Schema::STORE.write(found.group, @before.merge("kind" => @fit.kind, "fit" => Reads.stored_fit(@fit)))
      end
    end

    # What every step on an existing underlay shares.
    module Steps
      module_function

      # The underlay `id`, its record still `before`.
      def current!(model, id, before)
        found = Drawing.find!(model, id)
        return found if found.record == before

        raise CodedError.new("target.changed", "The underlay changed after the command was planned.")
      end
    end
  end
end
