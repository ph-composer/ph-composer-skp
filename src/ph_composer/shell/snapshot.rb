# frozen_string_literal: true

require "fiber"
require_relative "snapshot_reads"

module PhComposer
  # The panel's view of one Model session: each registered snapshot section is the result of its
  # query, run through the same public interface every client uses. A section that fails reports its
  # own outcome; the others are unaffected.
  module Snapshot
    # The read cache and detached section outcomes belong to one build, even when the panel
    # advances it across several UI turns. The caller can discard the build between turns.
    class Build
      # Cancellation unwinds suspended reads without turning them into failed query outcomes.
      class Canceled < Exception; end
      private_constant :Canceled

      attr_reader :section_record_kinds

      def initialize(context, sections, session)
        @session_id = context.session_id
        @revision = session&.revision
        @sections = sections
        @outcomes = {}
        @section_record_kinds = {}
        @reads = SnapshotReads.new(session&.panel_generations&.model_generation) { |can_yield| checkpoint(can_yield) }
        dispatch = Dispatch.new(Registry.current)
        @query = ->(name, params) { dispatch.query(context, name, params, :snapshot_reads => @reads) }
      end

      def advance(budget: nil)
        return true if @complete
        return false if @closed
        return read_sections unless budget

        @fiber ||= Fiber.new { read_sections }
        @deadline = monotonic_time + budget
        @advancing = true
        @fiber.resume
      ensure
        @advancing = false
      end

      def result
        { "session" => @session_id, "revision" => @revision, "sections" => @outcomes }
      end

      def close
        return if @closed

        @closed = true
        if @fiber&.alive?
          # A host callback can reenter during a read. Let that callback finish its work, then
          # unwind the old read at its next checkpoint.
          @fiber.raise(Canceled) unless @advancing
        else
          @reads.close
        end
      end

      private

      def read_sections
        @sections.each do |section|
          checkpoint
          outcome, observed = @reads.observe_section { Snapshot.section_outcome(@query, section) }
          checkpoint
          @outcomes[section.name] = DeepCopy.call(outcome)
          @section_record_kinds[section.name] =
            if observed == :all || outcome["status"] != "completed" ||
               section.dependencies.nil? || section.dependencies == :always
              :all
            else
              observed
            end
        end
        @complete = true
      rescue Canceled
        false
      ensure
        @reads.close
      end

      def checkpoint(can_yield = true)
        return unless @fiber && Fiber.current.equal?(@fiber)

        raise Canceled if @closed

        Fiber.yield(false) if can_yield && monotonic_time >= @deadline
      end

      def monotonic_time
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end

    module_function

    def build(context, sections: Registry.current.snapshot_sections.values, record_kinds: nil)
      work = Build.new(context, sections, Sessions.find(context.session_id))
      work.advance
      record_kinds&.replace(work.section_record_kinds)
      work.result
    ensure
      work&.close
    end

    # A section whose query fails (a handler bug, a value that misses its declared result schema) reports
    # the failed outcome the dispatcher gives every client; the error goes to the log there.
    def section_outcome(query, section)
      query.call(section.query, section.params)
    end
  end
end
