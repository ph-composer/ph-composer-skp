# frozen_string_literal: true

require_relative "snapshot_reads"

module PhComposer
  # The panel's view of one Model session: each registered snapshot section is the result of its
  # query, run through the same public interface every client uses. A section that fails reports its
  # own outcome; the others are unaffected.
  module Snapshot
    module_function

    def build(context, sections: Registry.current.snapshot_sections.values)
      registry = Registry.current
      reads = SnapshotReads.new
      dispatch = Dispatch.new(registry)
      query = ->(name, params) { dispatch.query(context, name, params, :snapshot_reads => reads) }
      outcomes = sections.to_h do |section|
        outcome = section_outcome(query, section)
        [section.name, DeepCopy.call(outcome)]
      end
      session = Sessions.find(context.session_id)
      { "session" => context.session_id, "revision" => session&.revision, "sections" => outcomes }
    ensure
      reads&.close
    end

    # A section whose query fails (a handler bug, a value that misses its declared result schema) reports
    # the failed outcome the dispatcher gives every client; the error goes to the log there.
    def section_outcome(query, section)
      query.call(section.query, section.params)
    end
  end
end
