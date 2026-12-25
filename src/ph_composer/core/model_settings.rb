# frozen_string_literal: true

require "json"

module PhComposer
  # One Model-owned settings dictionary. Features declare the schema and domain checks; this
  # service reads without repair and stages one guarded write in the caller's native operation.
  class ModelSettings
    attr_reader :store, :defaults, :schema, :label, :step_name, :affected, :panel_tag

    def initialize(dictionary:, defaults:, schema:, label:, step_name:, affected:, panel_scoped: false, &problems)
      @store = Records::EntityStore.new(dictionary)
      @panel_tag = "settings:#{dictionary}".freeze if panel_scoped
      @defaults = DeepCopy.frozen(defaults)
      @schema = DeepCopy.frozen(schema)
      @label = label.dup.freeze
      @step_name = step_name.dup.freeze
      @affected = DeepCopy.frozen(affected)
      @problems = problems
      validate!(@defaults)
    end

    # Only a proposal consisting entirely of audited settings steps can preserve
    # the geometry generation. Mixed proposals keep the full Model refresh.
    def self.panel_tags(proposal)
      return unless proposal.record_changes.empty?
      return unless proposal.steps.all? { |step| step.instance_of?(Step) && step.panel_tag }

      proposal.steps.map(&:panel_tag).uniq
    end

    # Snapshot consumers of a scoped dictionary register its tag before validation.
    # A nested read that rescues a refusal must also see the next correction.
    def read_for(request)
      request.snapshot_reads&.record_kind_read(panel_tag) if panel_tag
      read(request.model)
    end

    # Stored settings that fail validation are unreadable: a read refuses rather than repairs them.
    def read(model)
      read_values(stored(model))
    end

    # The stored settings, or nil when there are none. A JSON `null` is none too, where the store refuses it.
    def stored(model)
      parse_stored(model.get_attribute(store.dictionary, store.key))
    end

    # The same read over a detached export snapshot's Model dictionaries, so every export section applies
    # the same non-text, JSON and validation rules as `read`.
    def read_snapshot(snapshot)
      raw = snapshot.model_dictionaries.fetch(store.dictionary, {})[store.key]
      read_values(parse_stored(raw))
    end

    # A field the stored dictionary does not hold takes its default, so a field added later needs no migration.
    # Anything but an object passes through for validation to refuse.
    def effective(stored)
      return DeepCopy.call(defaults) if stored.nil?

      stored.is_a?(Hash) ? DeepCopy.call(defaults).merge(stored) : stored
    end

    def validate!(values)
      problem = problems(values).first
      return values unless problem

      raise CodedError.new("validation.failed", "#{label} settings are invalid: #{problem}. Nothing was written.")
    end

    def propose(model, proposal, values:, expected_values:)
      before = read(model)
      unless before == expected_values
        raise CodedError.new("target.changed", "#{label} settings changed since they were read. Nothing was written.")
      end

      after = validate!(values)
      proposal.add_step(step(before, after), :scopes => [scope]) unless before == after
      after
    rescue *CONTRIBUTED_ERRORS => error
      proposal.refuse(error)
      raise
    end

    def scope
      Scope.new(self)
    end

    def step(before, after)
      Step.new(self, before, after)
    end

    private

    def read_values(stored)
      values = effective(stored)
      problem = problems(values).first
      raise CodedError.new("record.unreadable", "#{label} settings cannot be used: #{problem}.") if problem

      values
    end

    def parse_stored(raw)
      return nil if raw.nil?
      unless raw.is_a?(String)
        raise CodedError.new("record.unreadable", "The #{store.dictionary} record is not valid JSON.")
      end

      JSON.parse(raw)
    rescue JSON::ParserError
      raise CodedError.new("record.unreadable", "The #{store.dictionary} record is not valid JSON.")
    end

    def problems(values)
      found = JsonSchema.validate(values, schema)
      found.empty? ? Array(@problems&.call(values)) : found
    end

    # Defaults are a read projection, never the stored pre-image: absent data must remain absent
    # when the host aborts or undoes a write, rather than becoming an authored defaults dictionary.
    class Scope
      def initialize(settings)
        @settings = settings
      end

      def path
        [@settings.store.dictionary]
      end

      def capture(model)
        CanonicalJson.digest(@settings.stored(model))
      end

      def unchanged?(model, before)
        capture(model) == before
      rescue *CONTRIBUTED_ERRORS
        false
      end
    end

    class Step
      def initialize(settings, before, after)
        @settings = settings
        @before = DeepCopy.call(before)
        @after = DeepCopy.call(after)
      end

      def panel_tag
        @settings.panel_tag
      end

      def descriptor
        { "name" => @settings.step_name, "before" => @before, "after" => @after }
      end

      def affected
        DeepCopy.call(@settings.affected)
      end

      def apply(model, _slots)
        unless @settings.read(model) == @before
          raise CodedError.new("target.changed",
                               "#{@settings.label} settings changed after preview. Nothing was written.")
        end
        @settings.store.write(model, @after)
      end
    end
  end
end
