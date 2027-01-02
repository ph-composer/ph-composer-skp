# frozen_string_literal: true

module PhComposer
  module Zones
    # Registration of `ph_composer.zones.faces.split_at_height`: cutting chosen walls at one or more heights
    # while keeping their boundary condition, Assembly and data.
    module HeightCutRegistration
      REFUSES = (Refuses::FACE_TARGET + Refuses::METADATA +
                 %w[copy.rule_missing geometry.invalid geometry.split_failed reference.in_use]).uniq.sort.freeze
      EXAMPLE_FACE = { "zone_id" => "zon_Ab12Cd34Ef56", "zone_path" => [1201], "entity_path" => [1202],
                       "entity_id" => "fac_Mn34Op56Qr78" }.freeze

      module_function

      def install(feature)
        feature.action(HeightCut::Split::ACTION,
                       :description => "Cut chosen Wall Faces at one or more heights, keeping each piece's " \
                                       "boundary condition, Assembly and data, in one Undo step. Running again " \
                                       "on any piece moves or removes the cut. Walls that cannot be cut are " \
                                       "left as they stand and listed with the reason.",
                       :refuses => REFUSES,
                       :params => HeightCut::Schema::PARAMS,
                       :result => HeightCut::Schema::RESULT,
                       :undo_name => "Split Walls at Height",
                       :examples => [{ "faces" => [EXAMPLE_FACE], "height_m" => 0.9 },
                                     { "faces" => [EXAMPLE_FACE], "heights_m" => [2.8, 3.2] },
                                     { "faces" => [EXAMPLE_FACE], "height_m" => nil }],
                       :side_effects => "Cuts chosen walls at the given height or heights, joins earlier " \
                                        "height cuts when moved or removed, writes their Face records and Zone " \
                                        "stamps, and glues each Window to its piece.") do |request, proposal|
          HeightCut::Split.call(request, proposal, request.params)
        end
      end
    end
  end
end
