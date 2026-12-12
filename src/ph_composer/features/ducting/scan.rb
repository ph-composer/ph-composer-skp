# frozen_string_literal: true

module PhComposer
  module Ducting
    # The live read behind the schedule: the shared layer's walk with Ducting's spec, each duct as a Runs::Fact. It
    # opens no operation and writes nothing; a record that cannot be read is a row, never a raise. Which Ventilators
    # serve a Zone is Mechanical's published read, so nothing here names Mechanical's internals.
    module Scan
      SERVED_READ = "ph_composer.mechanical.serves.ventilator_ids"

      module_function

      # The whole schedule over the live Model: every run with its findings, the totals, the Ventilator and Duct Type
      # rows and every record that cannot be read.
      def schedule(request)
        facts, unreadable = call(request)
        engine = request.engine
        served_ids = request.query(SERVED_READ).fetch("ventilator_ids")
        types = records(engine, DUCT_TYPE_KIND)
        ventilators = records(engine, Mechanical::VENTILATOR_KIND)
        # Serves matches each Ventilator by its record id, even when an older Model stores it under a different key.
        ventilator_record_ids = ventilators.values.map { |record| record.fetch("id") }
        Schedule.call(facts, :types => types, :ventilators => ventilators,
                             :served => ventilator_record_ids & served_ids)
                .merge("unreadable" => unreadable, "unreadable_total" => unreadable.length)
      end

      # The most Ducting group names one Ventilator row lists in each list; the counts count them all.
      GROUP_NAMES = 20
      NO_GROUPS = LineGroups::GroupOperations::LinkedNames.new(:unlinkable => [], :blocking => []).freeze

      # Each Ventilator's two duct lengths, quantity applied, for the Ventilators table: the runs without findings or
      # Zones, each name cut as a schedule page cuts it; the Ducting groups linked to it, which its delete leaves
      # unlinked unless a replacement takes them; and the groups whose record fails its schema but still names it,
      # which refuse its delete until they are repaired. One walk reads all three.
      def ventilators(request)
        walked = LineGroups::Scan.walk(LINE_GROUP, request.scope)
        facts, = call(request, :zones => false, :walked => walked)
        rows = Schedule.ventilator_rows(Runs.call(facts), records(request.engine, Mechanical::VENTILATOR_KIND))
        linked = LineGroups::GroupOperations.names_by_link(LINE_GROUP, walked)
        { "ventilators" => rows.map do |row|
          names = linked.fetch(row.fetch("ventilator_id"), NO_GROUPS)
          row.merge(OccurrencePath.bounded_names(row.slice("name")))
             .merge("group_names" => listed(names.unlinkable), "group_count" => names.unlinkable.length,
                    "blocking_group_names" => listed(names.blocking), "blocking_group_count" => names.blocking.length)
        end }
      end

      # The first GROUP_NAMES names, each cut as a schedule page cuts it.
      def listed(names)
        names.first(GROUP_NAMES).map { |name| name[0, OccurrencePath::NAME_CHARACTERS] }
      end

      # Each Duct Type id's used length, quantity applied, as the schedule's types rows give it.
      def used_lengths(request)
        totals = Hash.new(0.0)
        Scope.all_version_scopes(request.model).each do |version_scope|
          walked = if version_scope.same_version?(request.scope)
                     LineGroups::Scan.walk_for_type_inventory(LINE_GROUP, request)
                   else
                     LineGroups::Scan.walk(LINE_GROUP, version_scope)
                   end
          facts, = call(request, :zones => false, :walked => walked)
          Schedule.used_lengths(Runs.call(facts)).each { |id, length_m| totals[id] += length_m }
        end
        totals.to_h
      end

      # Every record of `kind` by id. One that cannot be read refuses the read, as it refuses its own.
      def records(engine, kind)
        engine.ids(kind).to_h { |id| [id, engine.find(kind, id)] }
      end

      # Every readable duct occurrence as a Runs::Fact, and the group and duct records that cannot be read
      # (LineGroups::Scan.edges, which says what `zones` and `walked` do).
      def call(request, zones: true, walked: LineGroups::Scan.walk(LINE_GROUP, request.scope))
        edges, unreadable = LineGroups::Scan.edges(LINE_GROUP, request, :zones => zones, :walked => walked)
        [edges.map { |edge| fact(edge) }, unreadable]
      end

      # One LineGroups::Scan::Edge, from the live walk or the export snapshot, as a Runs::Fact.
      def fact(edge)
        record = edge.record
        Runs::Fact.new(:path => edge.path, :group => edge.group, :record_id => record.fetch("id"),
                       :duct_type_id => record.fetch("duct_type_id"), :direction => record.fetch("direction"),
                       :quantity => record.fetch("quantity"), :points_m => edge.points_m, :shared => edge.shared)
      end
    end
  end
end
