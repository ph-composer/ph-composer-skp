# frozen_string_literal: true

module PhComposer
  module Windows
    # What an element exports as and, for an opaque one, where its U-value comes from. A Window Type element holds
    # both in `export_as` and `opaque`; an element without them exports as a window. Every reader asks this module, so
    # the defaults are written once.
    module ElementExport
      WINDOW = "window"
      OPAQUE_DOOR = "opaque_door"
      EQUIPMENT = "through_wall_equipment"
      OPAQUE_PANEL = "opaque_panel"
      CHOICES = [WINDOW, OPAQUE_DOOR, EQUIPMENT, OPAQUE_PANEL].freeze
      FRAME_AND_PANEL = "frame_and_panel"
      RATED = "rated"
      U_SOURCES = [FRAME_AND_PANEL, RATED].freeze
      # The export takes the air films, up to 0.17 m2K/W, out of the U-value, so 5.88 would leave no material.
      MAX_U_W_M2K = 5.5
      # R-2 in h ft2 F/Btu, films included: where equipment starts, and the best it may be without a warning.
      R2_U_W_M2K = 2.839
      RATED_U = { "type" => %w[number null], "exclusiveMinimum" => 0, "maximum" => MAX_U_W_M2K,
                  "x-unit" => "W/m2K" }.freeze
      EXPORT_AS = { "type" => "string", "enum" => CHOICES }.freeze
      U_SOURCE = { "type" => "string", "enum" => U_SOURCES }.freeze
      DEFAULTS = { "u_source" => FRAME_AND_PANEL, "rated_u_w_m2k" => nil, "equipment_u_w_m2k" => nil }.freeze
      # The two element fields this module owns.
      FIELDS = %w[export_as opaque].freeze

      module_function

      def choice(cell)
        cell.fetch("export_as", WINDOW)
      end

      def opaque?(cell)
        choice(cell) != WINDOW
      end

      def exterior_door?(cell)
        choice(cell) == OPAQUE_DOOR
      end

      # Where an opaque element's U-value comes from, nil for a window. Equipment is always rated.
      def u_source(cell)
        return nil unless opaque?(cell)

        choice(cell) == EQUIPMENT ? RATED : cell.fetch("opaque", DEFAULTS).fetch("u_source")
      end

      # Whether the element's U-value is one typed number, so it needs no Glazing, Frames or operation.
      def rated?(cell)
        u_source(cell) == RATED
      end

      # The `opaque` field that holds the rated value of an Export as choice. A door and equipment keep theirs
      # apart, so trying equipment on a door never leaves the door at R-2.
      def rated_field(choice)
        choice == EQUIPMENT ? "equipment_u_w_m2k" : "rated_u_w_m2k"
      end

      def rated_u(cell)
        cell.fetch("opaque", DEFAULTS).fetch(rated_field(choice(cell)))
      end

      # `cell` with `choice` and the `opaque` values given over the ones it holds. An element that becomes
      # equipment and has no equipment value starts at R-2, unless one is given; giving nil leaves it blank.
      def set(cell, choice, given)
        opaque = DEFAULTS.merge(cell.fetch("opaque", {}))
        becomes_equipment = choice == EQUIPMENT && choice(cell) != EQUIPMENT
        opaque["equipment_u_w_m2k"] ||= R2_U_W_M2K if becomes_equipment
        canonical(cell.merge("export_as" => choice, "opaque" => opaque.merge(given)))
      end

      # The element without whichever of the two fields says only what its absence says, so an element that never
      # was opaque and one set back to a window with no value kept are stored, and fingerprinted, alike.
      def canonical(cell)
        cell.reject do |key, value|
          (key == "export_as" && value == WINDOW) || (key == "opaque" && value == DEFAULTS)
        end
      end
    end
  end
end
