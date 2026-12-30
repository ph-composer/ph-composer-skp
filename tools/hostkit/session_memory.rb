# frozen_string_literal: true

# Counts the Model sessions still in memory and names what keeps each closed one. Never shipped. Load it by hand:
#
#   load "<repo>/tools/hostkit/session_memory.rb"
#   PhComposerSessionMemory.count      # sessions after garbage collection, and the size of the heap and the process
#   PhComposerSessionMemory.holders    # for each closed session, the separate chains of references to it, up to 15
#
# Read `count` in a bridge call of its own, after the call that closed the Model and after the timers have run.
# Neither asks `Sessions` for anything, because reading `Sessions.all` drops closed sessions. Keep no session in
# a variable of a bridge call: every call shares one binding, so the variable keeps the session.
require "objspace"

module PhComposerSessionMemory
  # The roots that hold the running call, whose own variables refer to the sessions: `machine_context` in Ruby 3.2,
  # and `vm` too in 3.4. A session found right under one of them is the probe's.
  STACK_ROOTS = %w[machine_context vm].freeze
  INTERNAL = ObjectSpace::InternalObjectWrapper
  CONTAINERS = [Array, Hash, Module, INTERNAL].freeze
  # Taken from Kernel, because a BasicObject answers none of them.
  CLASS_OF, VARIABLES, VARIABLE = %i[class instance_variables instance_variable_get]
                                  .map { |name| Kernel.instance_method(name) }.freeze
  MAXIMUM_CHAINS = 15

  class << self
    def count
      apart do
        open, closed = live_sessions.partition { |session| open?(session) }
        { "open" => open.length, "closed" => closed.length,
          "closed_detached" => closed.count { |session| session.instance_variable_get(:@detached) },
          "ruby_mb" => megabytes(ObjectSpace.memsize_of_all), "live_objects" => GC.stat(:heap_live_slots),
          "process_mb" => process_footprint }
      end
    end

    def holders
      apart do
        closed = live_sessions.reject { |session| open?(session) }
        own = [closed, Thread.current, Fiber.current]
        closed.to_h { |session| [session.id[0, 8], chains(session, own)] }
      end
    end

    private

    # In a fiber, whose stack ends with it: Ruby also keeps what a leftover slot of a running stack refers to, so
    # one reading could keep a session for the next.
    def apart
      collect
      Fiber.new { yield }.resume
    end

    # macOS only; nil elsewhere.
    def process_footprint
      return unless File.executable?("/usr/bin/footprint")

      `/usr/bin/footprint -p #{Process.pid} 2>/dev/null`[/Footprint: (\S+ \S+)/, 1]
    end

    def collect
      3.times { GC.start }
    end

    def live_sessions
      ObjectSpace.each_object(PhComposer::ModelSession).to_a
    end

    def open?(session)
      model = session.model
      !model.respond_to?(:valid?) || model.valid?
    end

    def megabytes(bytes)
      (bytes / 1_048_576.0).round(1)
    end

    # Finds a chain, cuts it at its first object that is not a plain container, and looks again, so each chain
    # listed is enough on its own to keep the session, and stops at MAXIMUM_CHAINS. Chains that read alike are
    # listed once, with their number.
    def chains(session, own)
      cut = {}.compare_by_identity
      own.each { |object| cut[object] = true }
      internals = {}
      found = []
      while found.length < MAXIMUM_CHAINS
        root, *objects = chain_to(session, cut, internals)
        break unless root

        found << [root, *objects.each_cons(2).map { |from, to| step(from, to) }].join(" > ")
        owners = objects[0...-1]
        break if owners.empty?

        cut[owners.find { |object| !plain?(object) } || owners.last] = true
      end
      found.tally.merge(found.length < MAXIMUM_CHAINS ? {} : { "stopped at #{MAXIMUM_CHAINS}: there may be more" => 1 })
    end

    # Breadth first from Ruby's own roots, so the chain is a shortest one: [root name, object, ..., session].
    # Ruby wraps an internal object anew each time it is reached, so `internals` keeps the first wrapper of each.
    def chain_to(session, cut, internals)
      parents = {}.compare_by_identity
      own = [parents, cut, internals]
      # Not `except`: this Hash compares its String keys by identity.
      ObjectSpace.reachable_objects_from_root.each do |name, objects|
        next if name == STACK_ROOTS.first

        objects = objects.reject { |object| session.equal?(object) } if STACK_ROOTS.include?(name)
        queue = []
        own << queue
        visit = lambda do |object, parent|
          object = internals[object.internal_object_id] ||= object if INTERNAL === object
          next if parents.key?(object) || cut.key?(object) || own.any? { |item| item.equal?(object) }

          parents[object] = parent
          queue << object
        end
        objects.each { |object| visit.call(object, name) }
        position = 0
        while position < queue.length
          object = queue[position]
          position += 1
          return unwind(parents, object, name) if session.equal?(object)

          Array(ObjectSpace.reachable_objects_from(object)).each { |reached| visit.call(reached, object) }
        end
      end
      nil
    end

    def unwind(parents, object, root)
      chain = [object]
      chain.unshift(object) while !(object = parents.fetch(object)).equal?(root)
      [root, *chain]
    end

    def plain?(object)
      CONTAINERS.any? { |kind| kind === object }
    end

    def step(from, to)
      case from
      when INTERNAL then from.type.to_s
      when Module then "#{from.name}#{variable(from, to)}"
      when Proc then "Proc(#{from.source_location&.join(':')&.sub(%r{.*/ph_composer/}, '')})"
      else "#{CLASS_OF.bind_call(from)}#{variable(from, to)}"
      end
    end

    def variable(from, to)
      name = VARIABLES.bind_call(from).find { |item| VARIABLE.bind_call(from, item).equal?(to) }
      ".#{name}" if name
    end
  end
end
