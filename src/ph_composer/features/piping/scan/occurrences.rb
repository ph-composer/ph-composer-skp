# frozen_string_literal: true

module PhComposer
  module Piping
    # The live read behind the schedule. One walk of the Model finds every Piping group occurrence and the pipes
    # directly in it, through Groups and components, once per placement; Zones answers only which group paths a Zone
    # holds. It opens no operation and writes nothing. A record that cannot be read is a row, never a raise.
    module Scan
      MAX_MESSAGE = RecordQueries::MAX_MESSAGE
      # One readable Piping group occurrence as the walk finds it (LineGroups::Scan::Occurrence).
      Occurrence = LineGroups::Scan::Occurrence

      module_function

      # The whole schedule over the live Model: every run with its findings, the totals, the System and Pipe Type
      # rows and every record that cannot be read.
      def schedule(request)
        facts, unreadable = call(request)
        Runs::Schedule.call(facts, :types => records(request.engine, PIPE_TYPE_KIND),
                                   :systems => records(request.engine, Mechanical::HOT_WATER_SYSTEM_KIND))
                      .merge("unreadable" => unreadable, "unreadable_total" => unreadable.length)
      end

      # Each Hot Water System's distribution length by role and recirculation sum, for the panel's Systems table:
      # the walk and the tree without the findings.
      def systems(request)
        facts = inventory(request)
        { "systems" => Runs::Schedule.system_rows(Runs::Tree.call(facts),
                                                  records(request.engine, Mechanical::HOT_WATER_SYSTEM_KIND)) }
      end

      # Each Pipe Type id's used length, the drawn length of its runs, as the schedule's types rows add it.
      def used_lengths(request)
        facts = inventory(request)
        Runs::Tree.call(facts).group_by(&:pipe_type_id).transform_values do |runs|
          runs.sum(0.0, &:length_m)
        end
      end

      def inventory(request)
        LineGroups::Scan.inventory(LINE_GROUP, request) do |walked|
          call(request, :zones => false, :walked => walked).first
        end
      end

      # File-wide usage of one Pipe Type across every version for Delete confirmation.
      def file_usage(request, id)
        LineGroups::Scan.type_file_usage(LINE_GROUP, request, id) do |edges|
          facts = edges.map { |edge| fact(edge) }
          Runs::Tree.call(facts).sum(0.0) { |run| run.pipe_type_id == id ? run.length_m : 0.0 }
        end
      end

      # Every record of `kind` by id. One that cannot be read refuses the read, as it refuses its own.
      def records(engine, kind)
        engine.ids(kind).to_h { |id| [id, engine.find(kind, id)] }
      end

      # Every readable pipe occurrence as a Runs::Fact, and the group and pipe records that cannot be read, each as
      # `{ path, code, message }` (LineGroups::Scan.edges, which says what `zones` and `walked` do).
      def call(request, zones: true, walked: walk(request.scope))
        edges, unreadable = LineGroups::Scan.edges(LINE_GROUP, request, :zones => zones, :walked => walked)
        [edges.map { |edge| fact(edge) }, unreadable]
      end

      # Every readable Piping group occurrence, and the groups that cannot be read (LineGroups::Scan.walk).
      def walk(scope_or_model)
        LineGroups::Scan.walk(LINE_GROUP, scope_or_model)
      end

      # One detached Edge from the Model walk or export snapshot as a pipe-run input.
      def fact(edge)
        record = edge.record
        role = record.fetch("role")
        Runs::Fact.new(:path => edge.path, :group => edge.group, :record_id => record.fetch("id"),
                       :pipe_type_id => record.fetch("pipe_type_id"), :role => role,
                       :values => record.slice(*Assignment.role_keys(role)),
                       :points_m => edge.points_m, :vertex_ids => edge.vertex_ids, :shared => edge.shared)
      end
    end
  end
end
