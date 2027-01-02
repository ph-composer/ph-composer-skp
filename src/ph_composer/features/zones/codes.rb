# frozen_string_literal: true

module PhComposer
  module Zones
    # The codes Zones raises under its own nouns, published in docs/API_REFERENCE.md. Shared-noun
    # codes (target.*, geometry.*) are listed in context/CONTRACTS.md.
    module Codes
      ALL = {
        "adjacency.counterpart_omitted" => "A Surface Face's counterpart is omitted from the export, so the pair " \
                                           "is exported as omitted too.",
        "adjacency.glued_instances" => "A Face carries glued Component instances and was not cut for adjacency.",
        "adjacency.invalid" => "A Face's stored Surface adjacency cannot be read.",
        "adjacency.multiple_neighbours" => "A Face meets more than one neighbouring Zone and was not cut.",
        "adjacency.not_surface" => "The Face has no Surface pair to retire.",
        "adjacency.overlapping_zones" => "Two Zones overlap, facing the same way, so no Surface pair was made.",
        "adjacency.sliver_skipped" => "A shared region below the geometry tolerance was not cut.",
        "adjacency.stale" => "A Surface pair's geometry changed since it was matched; the Face is omitted.",
        "adjacency.unpaired" => "Two exported Zones share touching Faces that Solve adjacencies would pair, " \
                                "and are not paired.",
        "adjacency.unresolved" => "A Surface pair's counterpart cannot be found or does not point back.",
        "adjacency.unsupported_shape" => "A shared region's shape cannot be cut exactly.",
        "assignment.pending" => "An Attached zone assignment is still open; finish it first.",
        "attached_zone.absent" => "An AttachedZone Face names no Attached zone.",
        "attached_zone.dangling" => "An AttachedZone Face names an Attached zone that is not in the Model.",
        "attached_zone.factor_below_phius_floor" => "An Attached zone's factor is below the Phius floor and needs " \
                                                    "the Phius Temperature Reduction Factor evidence.",
        "attached_zone.invalid" => "An AttachedZone Face names an Attached zone record that cannot be read.",
        "attached_zone.unavailable" => "An AttachedZone Face names an Attached zone written by a newer schema or " \
                                       "carrying extension data this installation does not understand.",
        "construction.dangling" => "A Face names an Assembly that is not in the Model.",
        "construction.incomplete" => "A Face names an Assembly that cannot export yet; the message gives the first " \
                                     "of its export_blockers.",
        "construction.invalid" => "A Face names an Assembly record that cannot be read.",
        "construction.missing" => "An exported Face names no Assembly. An interior Face within one " \
                                  "Building-Segment needs none.",
        "face.assembly_exterior_condition_mismatch" => "The Face's boundary condition differs from its Assembly's " \
                                                       "exterior condition.",
        "face.assembly_pair_mismatch" => "The two Faces of a Surface pair do not hold one Assembly, " \
                                         "reversed on one side.",
        "face.aperture_host" => "The Face hosts a glued cutting component, such as a Window, so its classification " \
                                "cannot be cleared.",
        "face.assembly_type_mismatch" => "The Face's type differs from its Assembly's type.",
        "face.boundary_unassigned" => "A Face has no boundary condition and is omitted from the export.",
        "face.cut_component_crossed" => "A glued component, such as a Window, crosses the cut height, so the wall " \
                                        "is left whole.",
        "face.cut_line_assigned" => "An Edge of the line an earlier height cut drew carries a record, so the wall " \
                                    "is left in its pieces.",
        "face.cut_touches_zone" => "A wall touches another Zone, so it is left whole until Solve has run.",
        "face.cut_wall_hole" => "The cut height crosses a hole in a wall, so the wall is left whole.",
        "face.cut_wall_level" => "A wall is too near level to cut at a height, so it is left whole.",
        "face.identity_unique" => "The Face has no split copies sharing its identity to repair.",
        "face.invalid" => "A Face's assignment record cannot be read.",
        "face.opaque_shading_ignored" => "A Face carries an opaque shading reduction factor on an ineligible " \
                                         "boundary or Face type; export omits it until cleared or reclassified.",
        "face.opaque_shading_ineligible" => "Opaque shading reduction factor applies only to exterior (Outdoors) " \
                                            "opaque Faces (Wall, RoofCeiling, Floor).",
        "face.outside_envelope" => "The Face is inside a Zone but not part of its envelope, so no Zone read or " \
                                   "write takes it.",
        "face.partner_left_out" => "A Surface Face is paired with a Face of a Zone in no Building Segment, which " \
                                   "export leaves out.",
        "face.surface_paired" => "The Face is one side of a Surface pair, so its classification cannot be cleared " \
                                 "until the pair is retired.",
        "face.type_missing" => "A Face has no Face type.",
        "face.unclassified" => "A Zone has unclassified Faces.",
        "face.wrong_zone" => "A Face is contained by more than one Zone.",
        "grade.component_below" => "A glued component, such as a Window, reaches below grade, so the wall is " \
                                   "left whole.",
        "grade.line_assigned" => "An Edge of the line an earlier cut drew carries a record, so the wall is left in " \
                                 "its pieces.",
        "grade.surface_ambiguous" => "The grade surface has two heights at a wall, so the wall is left whole.",
        "grade.surface_invalid" => "The grade surface is empty, inside or holding a Zone, or has only upright " \
                                   "Faces.",
        "grade.surface_missing" => "The grade surface does not reach a wall, so the wall is left whole.",
        "grade.surface_too_large" => "The grade surface has more triangles than one run reads.",
        "grade.touches_zone" => "A wall touches another Zone, so it is left whole until Solve has run.",
        "grade.wall_hole" => "The grade crosses a hole in a wall, so the wall is left whole.",
        "grade.wall_leans" => "A wall leans and the grade is a drawn surface, so the wall is left whole.",
        "gesture.retirement_conflict" => "One gesture would retire the same Face's pair two different ways.",
        "gesture.too_large" => "The gesture selects more Faces than one edit may change.",
        "zone.option_duplicate" => "An equivalent managed option name already exists.",
        "zone.option_last_segment" => "The Model keeps at least one Building Segment, so the last one cannot be " \
                                      "deleted.",
        "zone.option_export_conflict" => "Distinct Building Segments share one export identifier; map to a survivor.",
        "zone.options_conflict" => "Recovery or shared-storage choice evidence conflicts; explicit repair is required.",
        "zone.options_adoption_required" => "Adopt the copied choices before editing categories.",
        "zone.component" => "A Zone record sits on a component, as Make Component leaves it, so it is not read " \
                            "as a Zone; Undo, or explode the component and restore the Zone.",
        "zone.exploded" => "An exploded Zone's stamped Faces remain in the Model outside any Zone; use Undo, " \
                           "or Restore Zone when eligible to regroup them.",
        "zone.ownership_conflict" => "A Zone record sits on, or inside, a Group another feature owns; deleting " \
                                     "or removing that Group through its feature is refused while it is there.",
        "zone.identity_in_use" => "The Zone being restored is already in the Model.",
        "zone.identity_unique" => "The Zone's identity is already unique; there is nothing to repair.",
        "zone.left_out" => "A Zone is in no Building Segment, so export leaves it out with its Faces and everything " \
                           "inside it.",
        "zone.no_segment" => "No Zone is in a Building Segment, so export has nothing to write.",
        "zone.none" => "The Model has no Zone to export.",
        "zone.not_closed" => "An exported Zone's exported Faces do not close as one solid within 1 cm, so its " \
                             "volume is unknown.",
        "zone.segment_empty" => "A Building Segment holds no Zone, so export leaves it out.",
        "zone.restore_is_limited" => "Restore recovers the Zone id, Building-Segment and Level only.",
        "zone.restore_unsafe" => "The Zone cannot be restored from what remains."
      }.freeze

      module_function

      def install(feature)
        ALL.each { |code, description| feature.code(code, :description => description) }
      end
    end
  end
end
