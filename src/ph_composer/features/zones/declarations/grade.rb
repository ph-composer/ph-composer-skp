# frozen_string_literal: true

module PhComposer
  module Zones
    # Split walls at grade: the saved grade, the plan of what a grade would cut, and the split itself. The
    # handlers are Grade::Plan, Grade::SelectedSurface and Grade::Split.
    module GradeRegistration
      PLAN_REFUSES = (Refuses::READ + Refuses::PAGE + Refuses::FACE_TARGET +
                      %w[geometry.invalid grade.surface_invalid grade.surface_too_large]).uniq.sort.freeze
      SPLIT_REFUSES = (PLAN_REFUSES + Refuses::METADATA +
                       %w[copy.rule_missing target.changed target.locked]).uniq.sort.freeze
      EXAMPLE_ZONE = { "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201] }.freeze

      module_function

      def install(feature)
        feature.query("#{FEATURE_ID}.grade.get",
                      :description => "The grade last used to split walls, and any saved surface path that no " \
                                      "longer names what it did.",
                      :refuses => %w[record.unreadable],
                      :params => Shapes::NONE, :result => Grade::Schema::GET_RESULT, :examples => [{}]) do |request|
          grade = Grade::Settings.read(request.model)
          { "grade" => grade, "missing" => Grade::SelectedSurface.missing(request.scope, grade.fetch("surface_paths")) }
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
      end
    end
  end
end
