# frozen_string_literal: true

module PhComposer
  module Zones
    # Split walls at grade: the saved grade, the plan of what a grade would cut, and the split itself, and for the
    # dialog the selection as a surface, the grade line in the viewport and the Ground walls selected. The
    # handlers are Grade::Plan, Grade::SelectedSurface, Grade::Split and Grade::Lines.
    module GradeRegistration
      PLAN_REFUSES = (Refuses::READ + Refuses::PAGE + Refuses::FACE_TARGET +
                      %w[geometry.invalid grade.surface_invalid grade.surface_too_large]).uniq.sort.freeze
      SPLIT_REFUSES = (PLAN_REFUSES + Refuses::METADATA +
                       %w[copy.rule_missing target.changed target.locked]).uniq.sort.freeze
      EXAMPLE_ZONE = { "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201] }.freeze
      # A change to the Model, an Undo, a Redo or another Model shown leaves the grade line stale: it goes, and
      # the dialog draws it again for the new revision.
      LINE_CLEARS = %i[transaction_committed transaction_undone transaction_redone model_activated].freeze

      module_function

      def install(feature)
        feature.query("#{FEATURE_ID}.grade.get",
                      :description => "The grade last used to split walls, and any saved surface path that no " \
                                      "longer names what it did.",
                      :refuses => %w[record.unreadable],
                      :params => Shapes::NONE, :result => Grade::Schema::GET_RESULT, :examples => [{}]) do |request|
          grade = Grade::Settings.read(request.model)
          paths = grade.fetch("surface_paths")
          { "grade" => grade, "missing" => Grade::SelectedSurface.missing(request.scope, paths),
            "surface_label" => Grade::SelectedSurface.describe(request.scope, paths) }
        end
        feature.query(Grade::Plan::QUERY,
                      :description => "For a grade, which Outdoors and Ground walls would be cut, made wholly Ground " \
                                      "or Outdoors, or left whole and why: a summary of every wall and a page of " \
                                      "them. Reads only.",
                      :refuses => PLAN_REFUSES,
                      :params => Grade::Schema::PLAN_PARAMS, :result => Grade::Schema::PLAN_RESULT,
                      :examples => [{ "grade" => { "height_m" => 0.9 } },
                                    { "grade" => { "surface" => [[1500]] }, "zones" => [EXAMPLE_ZONE] }]) do |request|
          Grade::Plan.call(request, request.params)
        end
        feature.action(Grade::Split::ACTION,
                       :description => "Split walls at grade: cut every Outdoors and Ground wall the grade crosses, " \
                                       "Ground below and Outdoors above, and make the rest wholly Ground or " \
                                       "Outdoors, in one Undo step. A wall that cannot be cut is left whole and " \
                                       "listed.",
                       :refuses => SPLIT_REFUSES, :params => Grade::Schema::SPLIT_PARAMS,
                       :result => Grade::Schema::SPLIT_RESULT, :undo_name => "Split Walls at Grade",
                       :examples => [{ "grade" => { "height_m" => 0.9 } },
                                     { "grade" => { "surface" => [[1500]] }, "zones" => [EXAMPLE_ZONE],
                                       "expected_grade" => { "kind" => nil, "height_m" => nil,
                                                             "surface_paths" => [] } }],
                       :side_effects => "Cuts walls, writes their Face records and Zone stamps, glues each Window " \
                                        "to its piece, and saves the grade.") do |request, proposal|
          Grade::Split.call(request, proposal, request.params)
        end
        install_dialog(feature)
      end

      # What the dialog asks besides the plan: the selection as a surface, the grade line, the Ground walls selected.
      def install_dialog(feature)
        feature.query("#{FEATURE_ID}.grade.selection",
                      :description => "SketchUp's selection as a grade surface: the selected Faces, Groups and " \
                                      "components as paths, and what they are. Refuses a selection that cannot be " \
                                      "the grade.",
                      :refuses => PLAN_REFUSES, :params => Shapes::NONE, :result => Grade::Schema::SELECTION_RESULT,
                      :examples => [{}]) do |request|
          Grade::SelectedSurface.selection(request.scope, request.model)
        end
        LINE_CLEARS.each { |kind| feature.on_host_event(kind) { |session| Grade::Lines.highlight(session).clear } }
        feature.view_command("#{FEATURE_ID}.grade.show",
                             :description => "Draw the grade line in the viewport on each wall a plan reads: solid " \
                                             "where it will cut, dashed on a wall left whole. Replaces the last.",
                             :refuses => PLAN_REFUSES, :params => Grade::Schema::LINES_PARAMS,
                             :result => Grade::Schema::LINES_RESULT,
                             :examples => [{ "grade" => { "height_m" => 0.9 } }]) do |request|
          Grade::Lines.show(request, request.params)
        end
        feature.view_command("#{FEATURE_ID}.grade.hide", :description => "Clear the grade line from the viewport.",
                                                         :refuses => [], :params => Shapes::NONE,
                                                         :result => Shapes::NONE, :examples => [{}]) do |request|
          Grade::Lines.hide(request.session)
        end
        feature.view_command("#{FEATURE_ID}.grade.select_ground",
                             :description => "Select every Ground wall a plan reads, in these Zones, and bring them " \
                                             "into view: after a split, the walls an Assembly for below grade goes on.",
                             :refuses => PLAN_REFUSES, :params => Grade::Schema::LINES_PARAMS,
                             :result => Grade::Schema::SELECT_RESULT,
                             :examples => [{ "grade" => { "height_m" => 0.9 } }]) do |request|
          select_ground(request)
        end
      end

      # Faces::Locate.select adds only resolved Faces in the open edit context, because SketchUp's
      # Selection#add would otherwise add out-of-context Faces without highlighting them
      # (context/SKETCHUP_HOST_BEHAVIOR.md). A wall whose Face reference does not resolve (for example,
      # a duplicate Face id) is counted in `unresolved`, not `not_selected`.
      def select_ground(request)
        walls = Grade::Plan.read(request, request.params).outcomes.flat_map { |outcome| outcome.wall.faces }
        ground = walls.select { |wall| wall.boundary == "Ground" }.uniq(&:key)
        found = Faces::Locate.select(request.session, ground.map(&:reference))
        selection = request.session.model.selection
        selected = Faces::Locate.in_active_context(request.session.model, found)
                                .count { |face| selection.include?(face.entity) }
        { "selected" => selected, "not_selected" => found.length - selected,
          "unresolved" => ground.length - found.length }
      end
    end
  end
end
