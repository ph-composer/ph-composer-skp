# frozen_string_literal: true

module PhComposer
  module Zones
    # Split walls at grade: the saved grade and the plan of what a grade would cut. Both read only; the
    # handlers are Grade::Plan and Grade::SelectedSurface.
    module GradeRegistration
      PLAN_REFUSES = (Refuses::READ + Refuses::PAGE + Refuses::FACE_TARGET +
                      %w[geometry.invalid grade.surface_invalid grade.surface_too_large]).uniq.sort.freeze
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
      end
    end
  end
end
