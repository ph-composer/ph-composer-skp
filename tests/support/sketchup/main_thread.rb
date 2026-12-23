# frozen_string_literal: true

# The host's API belongs to its main thread: SketchUp runs Ruby threads only while the main thread
# yields, and nothing in its API is documented as safe from another thread. The extension's loopback
# servers keep every Sketchup and UI call on the main thread; the stub refuses one made elsewhere, so a
# worker that strays fails offline instead of corrupting a host.
#
# Each method is wrapped in place, not through `prepend`: Minitest's `stub` aliases the method it
# replaces, and an alias of a prepended wrapper would call itself.
#
# The wrapper is a `def` built from a string, not `define_method`: on Ruby 3.2, disabling a TracePoint
# aimed at a block-defined method ends every process-wide line trace, Coverage included. HostStateProbe
# aims at these methods.
module StubMainThreadOnly
  def self.guard(target)
    owner = target.singleton_class
    owner.public_instance_methods(false).each do |name|
      original = :"off_guard_#{name}"
      owner.send(:alias_method, original, name)
      owner.send(:private, original)
      owner.class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{name}(*arguments, &block)
          raise ThreadError, "#{target}.#{name} called off the main thread" unless Thread.current.equal?(Thread.main)

          __send__(:#{original}, *arguments, &block)
        end
      RUBY
      owner.send(:ruby2_keywords, name)
    end
  end
end

StubMainThreadOnly.guard(Sketchup)
StubMainThreadOnly.guard(UI)
