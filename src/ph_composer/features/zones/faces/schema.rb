# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # Every name the Face submodule registers: its actions, queries, view commands, colour modes,
      # menu items, snapshot sections, export section and the Face and Attached-zone kinds. The
      # feature id is Zones::FEATURE_ID; this is not a second feature.
      PREFIX = "#{FEATURE_ID}.faces"
      # The stored dictionary name predates the move into Zones and stays: renaming it would orphan
      # every Face record saved so far.
      FACE_DICTIONARY = "ph_composer.face_assignment"
      FACE_STORE = Records::EntityStore.new(FACE_DICTIONARY)
      ID_PATTERN = Records::Identity.pattern("fac")
      FACE_TYPES = %w[Wall RoofCeiling Floor AirBoundary].freeze
      # AirBoundary round trips through HBJSON but the Classify tool does not offer it.
      ASSIGNABLE_FACE_TYPES = %w[Wall RoofCeiling Floor].freeze
      # Opaque envelope Face types eligible for an opaque shading reduction factor when facing Outdoors.
      OPAQUE_FACE_TYPES = ASSIGNABLE_FACE_TYPES
      BOUNDARY_CONDITIONS = %w[Outdoors Ground Adiabatic Surface AttachedZone].freeze
      # Surface belongs to Solve adjacencies; every other condition is the Classify tool's.
      ASSIGNABLE_BOUNDARIES = %w[Outdoors Ground Adiabatic AttachedZone].freeze
      # What the palette lists. Surface is in it and is not assignable: it is shown and refused,
      # because a user who looks for it and finds nothing learns nothing about why.
      PALETTE_BOUNDARIES = (ASSIGNABLE_BOUNDARIES + %w[Surface]).freeze
      # The ceiling on Face occurrences one gesture may affect, counterparts included. Lowered from
      # the proposed 1,000 on 2026-09-20: a gesture affecting 1,000 Faces measured about 13 seconds
      # against the offline stub, because occurrence resolution walks the Model once per Face. 250 is
      # still far above a realistic drag and bounds the worst case to roughly a quarter of that. The
      # per-Face walk was later replaced by one `Zones::Index` walk per read phase; the ceiling bounds
      # the blast radius, it cannot bound elapsed time.
      GESTURE_FACE_LIMIT = 250

      class << self
        # The shipped bound is always GESTURE_FACE_LIMIT. The writer exists so a test can reach the
        # ceiling through reciprocal retirement targets without building a thousand-Face model, and
        # reset_for_test puts it back. Nothing in the extension sets it; raise the constant instead.
        attr_writer :gesture_face_limit

        def gesture_face_limit
          @gesture_face_limit ||= GESTURE_FACE_LIMIT
        end

        def reset_for_test
          @gesture_face_limit = nil
        end
      end
      PhComposer.on_reset("zones.faces") { reset_for_test }

      # One Face occurrence: its Zone's reference, the path from the Zone to the Face, and the Face
      # record's id, or null for a Face with no record yet.
      FACE_REFERENCE = {
        "type" => "object", "additionalProperties" => false,
        "required" => %w[zone_id zone_path entity_path entity_id],
        "properties" => {
          "zone_id" => { "type" => "string" }, "zone_path" => PATH, "entity_path" => PATH,
          "entity_id" => { "type" => %w[string null] }
        }
      }.freeze

      # Where a wall stands against the grade (context/CONTRACTS.md, "Grade"): left out of Split walls at grade,
      # `{ "exempt": true }`, or one piece of a cut, `{ "cut_id": "grc_...", "side": "below" }`. Not exported.
      GRADE_VALUE = {
        "type" => "object", "additionalProperties" => false,
        "description" => "Split walls at grade: { exempt: true } for a wall left out, or the cut_id and side " \
                         "(above or below) of one piece of a cut wall.",
        "properties" => {
          "exempt" => { "type" => "boolean", "enum" => [true] },
          "cut_id" => { "type" => "string", "pattern" => "^grc_[A-Za-z0-9]{12}$" },
          "side" => { "type" => "string", "enum" => %w[above below] }
        }
      }.freeze

      # One piece of a wall cut at one or more heights (context/CONTRACTS.md, "Cutting walls at a height").
      # Not exported.
      HEIGHT_CUT_VALUE = {
        "type" => "object", "additionalProperties" => false, "required" => %w[cut_id band],
        "description" => "Cut walls at a height: the cut_id of the cut and this piece's zero-based band from " \
                         "bottom to top.",
        "properties" => {
          "cut_id" => { "type" => "string", "pattern" => "^hct_[A-Za-z0-9]{12}$" },
          "band" => { "type" => "integer", "minimum" => 0 }
        }
      }.freeze

      # One Face record's values. Every field is optional: a Face is classified a field at a time.
      # The rules between fields (a reference only with its boundary condition) are Schema's.
      FACE_VALUES = {
        "type" => "object", "additionalProperties" => false,
        "properties" => {
          "face_type" => { "type" => "string", "enum" => FACE_TYPES },
          "boundary_condition" => { "type" => "string", "enum" => BOUNDARY_CONDITIONS },
          "attached_zone_id" => { "type" => %w[string null],
                                  "description" => "Id of an Attached zone record; only with AttachedZone." },
          "assembly_id" => { "type" => %w[string null], "description" => "Id of the Face's Assembly." },
          "assembly_reversed" => { "type" => "boolean",
                                   "description" => "True on the counterpart side of a Surface pair: the pair's " \
                                                    "Assembly seen from the other Zone, layers reversed. Only " \
                                                    "with Surface and an assembly_id." },
          "adjacency" => { "type" => "object",
                           "description" => "The Surface pair envelope Solve adjacencies writes; only with Surface." },
          "grade" => GRADE_VALUE,
          "height_cut" => HEIGHT_CUT_VALUE,
          "opaque_shading_factor" => {
            "type" => "number", "minimum" => 0, "maximum" => 1,
            "description" => "Optional dimensionless solar shading reduction factor for an exterior opaque " \
                             "Face (0 = fully shaded, 1 = no reduction). Absent uses the export default (1.0)."
          }
        }
      }.freeze

      module Schema
        module_function

        def problems(record)
          return ["Face assignment must be a JSON object"] unless record.is_a?(Hash)

          found = JsonSchema.validate(values(record), FACE_VALUES)
          found << "Face id is invalid" unless ID_PATTERN.match?(record["id"].to_s)
          found << "Face schema_version must be 1" unless record["schema_version"] == 1
          # An AttachedZone with no chosen record is stored: it is a visible incomplete authoring
          # state that blocks canonical export, not data the record layer refuses to keep.
          if record.key?("attached_zone_id") && record["boundary_condition"] != "AttachedZone"
            found << "attached_zone_id is only valid for AttachedZone"
          end
          if record["boundary_condition"] == "Surface" && !record["adjacency"].is_a?(Hash)
            found << "Surface needs adjacency"
          elsif record.key?("adjacency") && record["boundary_condition"] != "Surface"
            found << "adjacency is only valid for Surface"
          end
          found.concat(Zones::Adjacency.validate_envelope(record["adjacency"])) if record["adjacency"].is_a?(Hash)
          if record["assembly_reversed"] && !(record["boundary_condition"] == "Surface" && record["assembly_id"])
            found << "assembly_reversed is only valid on a Surface Face with an Assembly"
          end
          if record.key?("grade") && !grade?(record["grade"])
            found << "grade is either exempt or a cut_id with its side"
          end
          found.concat(metadata_problems(record))
          found
        end

        # The two shapes a `grade` value takes, which the value schema alone cannot tell apart.
        def grade?(value)
          return false unless value.is_a?(Hash)

          value.keys.sort == ["exempt"] || value.keys.sort == %w[cut_id side]
        end

        def validate!(record)
          found = problems(record)
          return record if found.empty?

          name = record.is_a?(Hash) ? "Face #{record['id']}" : "A Face"
          raise CodedError.new("validation.failed", "#{name} is not valid: #{found.first}.", "findings" => found)
        end

        # A Face leaving its Surface pair loses what only the pair explains: the adjacency envelope and
        # which side of the pair's Assembly it holds.
        def leave_pair!(record)
          record.delete("adjacency")
          record.delete("assembly_reversed")
          record
        end

        def opaque_shading_eligible?(record)
          record.is_a?(Hash) && record["boundary_condition"] == "Outdoors" &&
            OPAQUE_FACE_TYPES.include?(record["face_type"])
        end

        def opaque_shading_ignored?(record)
          record.is_a?(Hash) && record.key?("opaque_shading_factor") && !opaque_shading_eligible?(record)
        end

        def opaque_shading_ignored_message(record)
          factor = format("%g", record.fetch("opaque_shading_factor"))
          if record["face_type"] == "AirBoundary"
            "This Face's opaque shading reduction factor (#{factor}) is ignored because Air boundary is not " \
              "an opaque Face type. Clear it or change the Face type."
          elsif record["boundary_condition"] && record["boundary_condition"] != "Outdoors"
            boundary = ColourModes::BOUNDARY_LABELS.fetch(record["boundary_condition"], record["boundary_condition"])
            "This Face's opaque shading reduction factor (#{factor}) is ignored because its boundary is " \
              "#{boundary}, not Outdoors. Clear it or change the boundary to Outdoors."
          else
            "This Face's opaque shading reduction factor (#{factor}) is ignored until it has an opaque Face " \
              "type and Outdoors boundary. Clear it or complete classification."
          end
        end

        EMPTY_FINDINGS = [].freeze

        def opaque_shading_findings(record)
          return EMPTY_FINDINGS unless opaque_shading_ignored?(record)

          [{ "code" => "face.opaque_shading_ignored", "message" => opaque_shading_ignored_message(record),
             "assembly_id" => nil }]
        end

        def values(record)
          record.reject { |key, _value| %w[id schema_version user_data extension_data].include?(key) }
        end

        def metadata_problems(record)
          %w[user_data extension_data].flat_map do |key|
            next [] unless record.key?(key)

            value = record[key]
            if value.is_a?(Hash)
              JsonValue.problems(value).map { |problem| "#{key} #{problem}" }
            else
              ["#{key} must be an object"]
            end
          end
        end
        private_class_method :metadata_problems
      end
    end
  end
end
