# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # The record kinds and extensions installed in this process. The registry publishes into it
    # (shell/registry.rb); the engine reads it and never looks up a kind any other way.
    class Catalog
      # @rbs!
      #   @kinds: Hash[String, RecordKind]
      #   @reference_targets: Hash[String, ReferenceTarget]
      #   @extensions: Hash[String, Extension]

      # @rbs (?kinds: Array[RecordKind], ?extensions: Array[Extension],
      #       ?reference_targets: Array[ReferenceTarget]) -> void
      def initialize(kinds: [], extensions: [], reference_targets: [])
        @kinds = {}
        kinds.each { |kind| @kinds[kind.id] = kind }
        @reference_targets = {}
        reference_targets.each { |target| @reference_targets[target.id] = target }
        @extensions = {}
        extensions.each { |extension| @extensions[extension.namespace] = extension }
      end

      # @rbs () -> Array[RecordKind]
      def kinds
        @kinds.values
      end

      # @rbs () -> Array[ReferenceTarget]
      def reference_targets
        @reference_targets.values
      end

      # @rbs (String id) -> ReferenceTarget?
      def reference_target(id)
        @reference_targets[id]
      end

      # @rbs () -> Array[Extension]
      def extensions
        @extensions.values
      end

      # @rbs (String id) -> RecordKind
      def kind(id)
        @kinds.fetch(id) { raise CodedError.new("params.invalid", "There is no record kind #{id.inspect}.") }
      end

      # The descriptor of a catalog kind or a registered entity target, or nil.
      #
      # @rbs (String id) -> Descriptor?
      def descriptor(id)
        kind = @kinds[id]
        return kind.descriptor if kind

        @reference_targets[id]&.descriptor
      end

      # @rbs (String id) -> bool
      def kind?(id)
        @kinds.key?(id)
      end

      # The installed extension for a namespace, or nil when none is installed.
      #
      # @rbs (String namespace) -> Extension?
      def extension(namespace)
        @extensions[namespace]
      end
    end
  end
end
