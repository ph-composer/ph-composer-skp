# frozen_string_literal: true

require_relative "../../core/model_settings"

module PhComposer
  module Underlays
    # The grid as a Model setting (Schema::GRID): read without repair, and written whole in one guarded step that
    # refuses target.changed when the grid differs from the one the caller read. A grid write is panel-scoped: it
    # advances the revision but not the Model generation, so geometry caches elsewhere stay as they are.
    module Grid
      # ModelSettings reads a stored JSON `null` as absent. The grid's contract reads only a dictionary with no
      # record as absent: a present record that is not a grid, `null` included, is unreadable for every read,
      # the write's own read and the step's recheck alike, so nothing replaces it unseen.
      class Settings < ModelSettings
        def read(model)
          if store.marks?(model) && store.read(model).nil?
            raise CodedError.new("record.unreadable", "#{label} settings cannot be used: the stored grid is null.")
          end

          super
        end
      end

      SETTINGS = Settings.new(:dictionary => Schema::GRID_DICTIONARY, :defaults => Schema::EMPTY_GRID,
                              :schema => Schema::GRID, :label => "Grid", :step_name => "update_underlay_grid",
                              :panel_scoped => true,
                              :affected => [{ "kind" => "underlay_grid", "id" => FEATURE_ID,
                                              "change" => "updated" }]) do |grid|
        Schema.grid_problems(grid)
      end

      module_function

      def read(model)
        SETTINGS.read(model)
      end

      # Stages the grid `grid`, each label trimmed, in the caller's operation, against `expected`, the grid as
      # read. Answers the grid written.
      def propose(model, proposal, grid:, expected:)
        SETTINGS.propose(model, proposal, :values => trimmed(grid), :expected_values => expected)
      end

      def trimmed(grid)
        return grid unless grid.is_a?(Hash)

        grid.transform_values { |rows| rows.is_a?(Array) ? rows.map { |row| trim(row) } : rows }
      end

      # Anything but a labelled row passes through for validation to refuse.
      def trim(row)
        row.is_a?(Hash) && row["label"].is_a?(String) ? row.merge("label" => row["label"].strip) : row
      end
    end
  end
end
