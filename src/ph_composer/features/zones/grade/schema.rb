# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The shapes of the grade operations. The Face record's own `grade` value is Faces::GRADE_VALUE.
      module Schema
        PATH = Settings::PATH
        GRADE = Shapes.object({
          "height_m" => { "type" => "number", "x-unit" => "m",
                          "description" => "A flat grade: its height on the SketchUp blue axis." },
          "surface" => { "type" => "array", "items" => PATH,
                         "description" => "A drawn grade: the root-to-entity persistent-id paths of the Faces, " \
                                          "Groups or components the user selected, outside every Zone." }
        }, :optional => %w[height_m surface],
           :description => "The grade: exactly one of height_m or surface.").freeze
        FACES = { "type" => "array", "items" => Faces::FACE_REFERENCE, "maxItems" => Pages::MAXIMUM_LIMIT }.freeze
        PLAN_PARAMS = Shapes.object({
          "grade" => GRADE,
          "zones" => { "type" => "array", "items" => ZONE_REFERENCE,
                       "description" => "The checked Zones; every Zone when absent or empty." },
          "exempt" => FACES.merge("description" => "Walls to leave out, whole and Outdoors, beside those left out " \
                                                   "before."),
          "include" => FACES.merge("description" => "Walls left out before to take back."),
          "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR
        }, :optional => %w[zones exempt include limit cursor]).freeze
        AREA = { "type" => %w[number null], "x-unit" => "m2" }.freeze
        REASON = { "type" => %w[object null], "additionalProperties" => false, "required" => %w[code message],
                   "properties" => { "code" => { "type" => "string" }, "message" => { "type" => "string" } },
                   "description" => "Why the wall is left whole; null otherwise." }.freeze
        ROW = Shapes.object({
          "reference" => Faces::FACE_REFERENCE, "zone_name" => { "type" => "string" },
          "result" => { "type" => "string", "enum" => %w[cut ground outdoors exempt left],
                        "description" => "cut: Ground below the line and Outdoors above it. ground, outdoors: the " \
                                         "whole wall. exempt: left out, whole and Outdoors. left: left whole, with " \
                                         "the reason." },
          "changes" => { "type" => "boolean", "description" => "Whether a split would change this wall." },
          "reason" => REASON,
          "below_area_m2" => AREA.merge("description" => "The area below the line; null where there is no line."),
          "above_area_m2" => AREA.merge("description" => "The area above the line; null where there is no line."),
          "line_m" => { "type" => %w[number null], "x-unit" => "m",
                        "description" => "The length of the cut; null where there is no line." },
          "joins" => { "type" => %w[array null], "items" => Faces::FACE_REFERENCE,
                       "description" => "The pieces of an earlier cut this wall is joined from, the first being " \
                                        "`reference`; null for a wall that is one Face." }
        }).freeze
        COUNT = Shapes::COUNT
        SUMMARY = Shapes.object({
          "cut" => COUNT, "ground" => COUNT, "outdoors" => COUNT, "exempt" => COUNT, "left" => COUNT,
          "boundary_changes" => COUNT.merge("description" => "Walls wholly Ground, wholly Outdoors or left out " \
                                                             "whose boundary changes."),
          "ground_wall_area_m2" => { "type" => "number", "x-unit" => "m2",
                                     "description" => "Ground wall area after the split, in these Zones." },
          "unclassified" => COUNT.merge("description" => "Faces in these Zones with no type or boundary, skipped."),
          "floors_below" => Shapes.list(Faces::FACE_REFERENCE,
                                        :description => "Outdoors Floors wholly below grade, which the split does " \
                                                        "not change; the first #{Plan::FLOORS_LISTED}."),
          "floors_below_total" => COUNT
        }).freeze
        PLAN_RESULT = Shapes.object({
          "summary" => SUMMARY.merge("description" => "Every wall, not only this page."),
          "walls" => Shapes.list(ROW, :description => "One page of walls in path order."),
          "next_cursor" => Pages::NEXT_CURSOR, "total" => Pages::TOTAL
        }).freeze
        SPLIT_PARAMS = Shapes.object({
          "grade" => GRADE, "zones" => PLAN_PARAMS.dig("properties", "zones"),
          "exempt" => PLAN_PARAMS.dig("properties", "exempt"), "include" => PLAN_PARAMS.dig("properties", "include"),
          "expected_grade" => Settings::VALUES.merge("description" => "The saved grade as the caller read it " \
                                                                      "(grade.get); a different one refuses.")
        }, :optional => %w[zones exempt include expected_grade]).freeze
        SPLIT_RESULT = Shapes.object({
          "summary" => SUMMARY.merge("description" => "Every wall, as the split left it."),
          "left" => Shapes.list(ROW, :description => "Walls left whole, with the reason; the first " \
                                                     "#{Split::LEFT_LISTED}."),
          "left_total" => COUNT
        }).freeze
        GET_RESULT = Shapes.object({
          "grade" => Settings::VALUES.merge("description" => "The grade last used."),
          "missing" => Shapes.list(PATH, :description => "Saved surface paths that no longer name what they did: " \
                                                         "select the surface again.")
        }).freeze
      end
    end
  end
end
