# frozen_string_literal: true

module PhComposer
  module Underlays
    # The grid check over the Model's underlays (GridCheck, context/CONTRACTS.md, "Underlays"). It reports and
    # changes nothing. What is checked is decided before any drawing is read: a mark that cannot be read, a drawing
    # not yet placed and a drawing with no line to check against are never read inside. A placed drawing is read
    # once, its Edges streamed straight into the check (Drawing.each_edge_m), where its Group stands.
    module GridRun
      # The host events after which a drawing may have changed without PH-Composer having changed it.
      OUTSIDE_EDITS = %i[transaction_committed transaction_undone transaction_redone].freeze
      # How many commits, Undos and Redos this session saw outside its own operations.
      OutsideEdits = Struct.new(:count)

      module_function

      # `ids`: the underlays to check, or nil for every placed one. Answers the grid used and one entry per
      # underlay with the fit and drawing state it was checked at, so a caller can tell when either has changed
      # since. Two Groups carrying one id refuse target.ambiguous either way, as `find!` does.
      def check(session, ids)
        model = session.model
        grid = Grid.read(model)
        found = ids ? ids.uniq.map { |id| Drawing.find!(model, id) } : unique!(Drawing.all(model).select(&:record))
        { "grid" => grid, "underlays" => found.map { |drawing| underlay(session, drawing, grid) } }
      end

      def unique!(found)
        repeated = found.group_by { |drawing| drawing.record.fetch("id") }.find { |_id, same| same.length > 1 }
        raise CodedError.new("target.ambiguous", "More than one Group carries underlay #{repeated.first}.") if repeated

        found
      end

      def underlay(session, found, grid)
        record = found.record
        kind = record.fetch("kind")
        entry = { "id" => record.fetch("id"), "name" => found.group.name.to_s, "kind" => kind,
                  "fit" => record["fit"], "drawing_state" => drawing_state(session, found.group) }
        return entry.merge("result" => "not_placed", "worst" => nil, "lines" => []) unless record["fit"]

        rows = if GridCheck.lines?(kind, grid)
                 GridCheck.check(:kind => kind, :matrix => matrix(found.group), :grid => grid,
                                 :edges_m => Drawing.each_edge_m(found.group))
               else
                 []
               end
        entry.merge(GridCheck.summary(rows)).merge("lines" => rows)
      end

      # An opaque token that changes whenever the drawing may have moved or changed: the Group's own
      # transformation, however it was set, and any commit, Undo or Redo made outside PH-Composer's own operations,
      # since an edit inside a drawing is not watched and its contents are never read for this. Its name, its tag
      # and whether it is shown are not part of it. `list` and `grid.check` answer the same token for an unchanged
      # drawing in one session.
      def drawing_state(session, group)
        CanonicalJson.digest([group.transformation.to_a.map(&:to_f), outside_edits(session).count])
      end

      def outside_edits(session)
        session.feature_state(:underlay_outside_edits) { OutsideEdits.new(0) }
      end

      # A host event from OUTSIDE_EDITS. One inside this session's own operation is its own change, never counted.
      def outside_edit(session)
        outside_edits(session).count += 1 unless session.operating?
      end

      # The Group's transformation as GridCheck takes it, translation in metres: where the drawing stands.
      def matrix(group)
        values = group.transformation.to_a.map(&:to_f)
        (12..14).each { |index| values[index] /= Drawing::INCHES_PER_M }
        values
      end
    end
  end
end
