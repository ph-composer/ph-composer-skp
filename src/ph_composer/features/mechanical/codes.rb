# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The codes the `mechanical` noun owns (context/CONTRACTS.md, "Outcomes and codes"): one refusal and the
    # findings the reads and the export report. Refusals Zones owns keep Zones' `target.*` codes, and a delete in
    # use keeps the foundation's reference.in_use.
    module Codes
      SLOT_FILLED = "mechanical.slot_filled"
      ZONE_UNVENTILATED = "mechanical.zone_unventilated"
      ITEM_UNSERVED = "mechanical.item_unserved"
      ITEM_MISSING = "mechanical.item_missing"
      ZONE_LEFT_OUT = "mechanical.zone_left_out"
      ITEM_ACROSS_SEGMENTS = "mechanical.item_across_segments"
      ZONE_NO_HOT_WATER = "mechanical.zone_no_hot_water"
      HOT_WATER_HEATER_INCOMPLETE = "mechanical.hot_water_heater_incomplete"
      FIXTURE_ROUTE_ALLOWANCES = "mechanical.fixture_route_allowances"
      TANK_UNSLOTTED = "mechanical.tank_unslotted"
      HOT_WATER_POOLED = "mechanical.hot_water_pooled"
      HOT_WATER_METHOD_MIXED = "mechanical.hot_water_method_mixed"
      HOT_WATER_FIXTURES_NOT_EXPORTED = "mechanical.hot_water_fixtures_not_exported"
      HOT_WATER_FACTORS_DIFFER = "mechanical.hot_water_factors_differ"
      HP_CLIMATE_MISSING = "mechanical.hp_climate_missing"
      HP_UNIT_UNPAIRED = "mechanical.hp_unit_unpaired"
      HP_EQUIPMENT_INCOMPLETE = "mechanical.hp_equipment_incomplete"
      HP_COOLING_OVER_200KW = "mechanical.hp_cooling_over_200kw"
      SEGMENT_COOLING_MISMATCH = "mechanical.segment_cooling_mismatch"
      SEGMENT_HEATING_COVERAGE = "mechanical.segment_heating_coverage"
      FAN_QUANTITY_NOT_IN_METR = "mechanical.fan_quantity_not_in_metr"
      PV_INCOMPLETE = "mechanical.pv_incomplete"
      PV_CAPACITY_MISSING = "mechanical.pv_capacity_missing"
      PV_UNASSIGNED = "mechanical.pv_unassigned"
      PV_ACROSS_SEGMENTS = "mechanical.pv_across_segments"
      PV_OFFSITE_CORE = "mechanical.pv_offsite_core"
      PV_UTILIZATION_METHOD = "mechanical.pv_utilization_method"

      DESCRIPTIONS = {
        SLOT_FILLED => "The Zone's slot already names another item; assign with replace to use the new one.",
        ZONE_UNVENTILATED => "A Zone in a Building Segment has no Ventilator.",
        ITEM_UNSERVED => "An item serves no Zone, so nothing exports it.",
        ITEM_MISSING => "A Zone's slot, or a heat pump unit, names an item that is not in the Model; reassign or " \
                        "clear it.",
        ZONE_LEFT_OUT => "A served Zone is in no Building Segment, so the export leaves its Room out.",
        ITEM_ACROSS_SEGMENTS => "An item serves Zones in more than one Building Segment; each Segment's model " \
                                "carries the whole item.",
        ZONE_NO_HOT_WATER => "A Zone in a Building Segment has no Hot Water System.",
        HOT_WATER_HEATER_INCOMPLETE => "An annual Hot Water Heater needs its performance ratio; export blocks " \
                                       "when its System serves an exported Zone.",
        FIXTURE_ROUTE_ALLOWANCES => "A Hot Water System has preliminary fixture route lengths. The export report " \
                                    "gives their count and total, and only connected distribution routes enter HBJSON.",
        TANK_UNSLOTTED => "A Hot Water Tank has no free slot of its role on its System, so the export leaves it out.",
        HOT_WATER_POOLED => "More than one Hot Water System serves one Building Segment; WUFI-Passive and METr pool " \
                            "their tanks and heaters.",
        HOT_WATER_METHOD_MIXED => "Hot Water Systems of one Building Segment set different piping calculation " \
                                  "methods, or one method with different fixtures; PHX then falls back to its " \
                                  "default, so WUFI-Passive gets the floor method (4) and METr the unit method " \
                                  "(3), both with low flow fixtures.",
        HOT_WATER_FIXTURES_NOT_EXPORTED => "A Hot Water System's fixture choice does not reach WUFI-Passive and " \
                                           "METr, because its calculation method carries none or another System of " \
                                           "its Building Segment differs; the finding gives what they get.",
        HOT_WATER_FACTORS_DIFFER => "A Hot Water Heater with an EF or UEF serves Building Segments that export " \
                                    "different grid electricity factors. It carries one pair of them, so export " \
                                    "blocks; give each Building Segment its own Hot Water System or the same factors.",
        HP_CLIMATE_MISSING => "Heat pumps serve Zones, and the Model's climate lacks its monthly mean air " \
                              "temperatures or its two design temperatures, so the blended heat pump is left out.",
        HP_UNIT_UNPAIRED => "A heat pump indoor unit serves no Zone, or an outdoor unit has no indoor unit serving " \
                            "one, so the blend leaves it out.",
        HP_EQUIPMENT_INCOMPLETE => "A heat pump outdoor model lacks a value the blend needs, or a Building " \
                                   "Segment's models blend to no heating COP, so the blend leaves them out.",
        HP_COOLING_OVER_200KW => "A Building Segment's blended cooling is over 200 kW (682 kBtu/h); PH-Composer " \
                                 "exports it as one system and PHX splits it for WUFI-Passive.",
        SEGMENT_COOLING_MISMATCH => "A Building Segment's mechanical cooling switch disagrees with its blended heat " \
                                    "pump: on with no heat pump cooling in its export, or off with a blend that cools.",
        SEGMENT_HEATING_COVERAGE => "A Building Segment's heat pump and electric heaters do not cover 100% of its " \
                                    "space heating in all, so METr gives no results, or its electric heaters leave " \
                                    "its heat pump nothing.",
        FAN_QUANTITY_NOT_IN_METR => "A kitchen hood or dryer Fan of quantity above 1 serves an exported Zone. The " \
                                    "pinned PHX writes METr and WUFI-Passive one range hood and one dryer per " \
                                    "Building Segment, each at the average flow of one Fan and with no quantity; " \
                                    "its Power keeps the quantity. A user-defined Fan's flow is written times its " \
                                    "quantity. A warning about the METr and WUFI-Passive files only.",
        PV_INCOMPLETE => "A photovoltaic Array has no annual production above 0, no utilization factor where it " \
                         "is entered, or no kind where it is off site, so the export leaves it out.",
        PV_CAPACITY_MISSING => "A photovoltaic Array has no capacity. Phius asks for it in the device's name; the " \
                               "Array still exports, and METr gets no array size.",
        PV_UNASSIGNED => "A photovoltaic Array is in no Building Segment with an exported Zone, so the export leaves " \
                         "it out.",
        PV_ACROSS_SEGMENTS => "Two Building Segments name one photovoltaic Array, so its production would count " \
                              "twice; export blocks until one does.",
        PV_OFFSITE_CORE => "An off-site photovoltaic Array is in a Building Segment on a Phius CORE program, which " \
                           "credits on-site renewables only (Phius Certification Guidebook v25.1.0, 1.4.4.14).",
        PV_UTILIZATION_METHOD => "An on-site photovoltaic Array's utilization is not found the way Phius asks: " \
                                 "METr's PV utilization calculator for CORE residential, an entered factor for " \
                                 "CORE non-residential and ZERO (Phius Certification Guidebook v25.1.0, 1.4.4.14)."
      }.freeze

      module_function

      def install(feature)
        DESCRIPTIONS.each { |code, description| feature.code(code, :description => description) }
      end

      # A read row's finding: an error blocks the export, a warning or info does not.
      def finding(code, severity, message)
        { "code" => code, "severity" => severity, "message" => message, "blocks_export" => severity == "error" }
      end
    end
  end
end
