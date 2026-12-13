# frozen_string_literal: true

module PhComposer
  module Zones
    # Solve adjacencies and retire one pair. The handlers are Zones module functions
    # (adjacency/operations.rb); Classify calls `Zones.retire_pairs` directly, as the same feature.
    module AdjacencyRegistration
      # The resolved mutation set, whatever produced it: the selected Zones, or every Zone when the
      # caller is the export preflight. One Zone is allowed; it simply pairs with nothing.
      SOLVE_PARAMS = Shapes.object({
        "zones" => { "type" => "array", "items" => ZONE_REFERENCE, "minItems" => 1,
                     "description" => "The Zone occurrences whose shared Faces to pair; Faces shared with a Zone " \
                                      "outside the scope are left alone." }
      }).freeze
      SOLVE_RESULT = Shapes.object({
        "pair_ids" => Shapes.list(Shapes::ID, :description => "Every Surface pair current after the Solve."),
        "already_paired" => Shapes::COUNT.merge("description" => "How many of those pairs were already current, " \
                                                                 "so this Solve wrote nothing for them."),
        "reported" => Shapes::COUNT.merge("description" => "Findings reported instead of paired, as outcome findings.")
      }).freeze
      RETIRE_PARAMS = Shapes.object({
        "face" => Faces::FACE_REFERENCE.merge("description" => "Either Face of the Surface pair to retire.")
      }).freeze
      RETIRE_RESULT = Shapes.object({
        "pair_id" => { "type" => %w[string null], "description" => "The pair retired." }
      }).freeze
      EXAMPLE_ZONES = [{ "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201] },
                       { "zone_id" => "zon_Gh78Ij90Kl12", "zone_path" => [1301] }].freeze
      EXAMPLE_FACE = { "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201], "entity_path" => [1202],
                       "entity_id" => "fac_Mn34Op56Qr78" }.freeze

      module_function

      def install(feature)
        feature.action("#{FEATURE_ID}.solve_adjacency",
                       :description => "Reconcile and pair shared Faces within an explicit Zone scope.",
                       :refuses => Refuses::SOLVE,
                       :params => SOLVE_PARAMS, :result => SOLVE_RESULT, :undo_name => "Solve Zone Adjacency",
                       :examples => [{ "zones" => EXAMPLE_ZONES }],
                       :side_effects => "Retires old Surface pairs and writes current " \
                                        "endpoints.") do |request, proposal|
          Zones.solve_adjacency(request, proposal, :zones => request.params.fetch("zones"))
        end
        feature.action("#{FEATURE_ID}.retire_adjacency",
                       :description => "Retire one reciprocal Surface pair.",
                       :refuses => Refuses::FACE_TARGET + %w[adjacency.not_surface adjacency.unresolved],
                       :params => RETIRE_PARAMS, :result => RETIRE_RESULT, :undo_name => "Retire Zone Adjacency",
                       :examples => [{ "face" => EXAMPLE_FACE }],
                       :side_effects => "Removes both endpoints and leaves their boundary condition " \
                                        "unassigned.") do |request, proposal|
          Zones.retire_adjacency(request, proposal, :face => request.params.fetch("face"))
        end
        feature.transition_contributor(
          "#{FEATURE_ID}.rewrite_version_pair_paths",
          :transition => BuildingVersions::TRANSITION_PATHS_CHANGED,
          :refuses => %w[record.unreadable target.locked target.shared_definition target.changed]
        ) do |request, proposal, description|
          face_paths = check_version_pair_rewrite(request, description)
          step = Adjacency::RewritePairPathsStep.new(
            :slot_key => description.fetch("slot_key"),
            :check_locked => %w[adopt_outside rebuild].include?(description["reason"])
          )
          scopes = face_paths.empty? ? [] : [Adjacency::PairRewriteScope.new(face_paths)]
          proposal.add_step(step, :scopes => scopes)
          []
        end
      end

      def check_version_pair_rewrite(request, description)
        if description["reason"] == "duplicate" && description["source_id"]
          Adjacency::RewritePairPathsStep.check_source!(request.model, description.fetch("source_id"))
          []
        elsif description["reason"] == "native_copy" && description["source_id"]
          Adjacency::RewritePairPathsStep.check_source!(
            request.model, description.fetch("source_id"),
            :source_path => description["source_path"], :ignore_version_sharing => true
          )
          []
        elsif description["reason"] == "adopt_outside"
          Adjacency::RewritePairPathsStep.check_adopt_outside!(request.model)
        elsif description["reason"] == "rebuild"
          Adjacency::RewritePairPathsStep.check_rebuild!(
            request.model, description.fetch("parent_path"), description.fetch("child_ids")
          )
        else
          []
        end
      end
    end
  end
end
