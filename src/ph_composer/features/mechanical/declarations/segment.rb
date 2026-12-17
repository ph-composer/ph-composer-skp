# frozen_string_literal: true

module PhComposer
  module Mechanical
    # What the Building Segment mechanical settings and heat pump settings register: each an extension on Zones'
    # Segment record and a read of one Segment's values with the defaults applied. Zones owns the settings dialog and
    # its Save; the panel sections are html/features/mechanical/segment_settings.js and segment_heat_pump.js, and the
    # exports SegmentExport and HeatPumpExport.
    module SegmentRegistration
      READ = "#{SegmentSettings::NAMESPACE}.get"
      SEGMENT_ID = SchemaShapes.id("bsg", "The Building Segment.").freeze
      VALUES = SchemaShapes.object({
        "mechanical_cooling" => { "type" => "boolean", "description" => "Whether the Segment has mechanical cooling." },
        "mech_room_temp_c" => { "type" => "number", "description" => "The mechanical room temperature, in C." },
        "summer_bypass_mode" => { "type" => "string", "enum" => SegmentSettings::BYPASS_MODES,
                                  "description" => "The summer heat recovery mode: when the ventilation " \
                                                   "system's heat recovery runs in summer. always: whatever the " \
                                                   "weather, for units with no bypass. temperature_controlled and " \
                                                   "enthalpy_controlled: bypassed when outdoor air helps. none: " \
                                                   "never. Whether a unit has a bypass is the Ventilator's " \
                                                   "has_summer_bypass." },
        "ventilation_system_ach" => { "type" => %w[number null], "minimum" => 0,
                                      "description" => "The ventilation system's summer air changes per hour; null " \
                                                       "for none entered." },
        "daytime_window_ach" => { "type" => "number", "minimum" => 0,
                                  "description" => "Daytime window ventilation air changes per hour." },
        "nighttime_window_ach" => { "type" => "number", "minimum" => 0,
                                    "description" => "Nighttime window ventilation air changes per hour." }
      }).freeze
      HEAT_PUMP_READ = "#{SegmentHeatPump::NAMESPACE}.get"
      HEAT_PUMP_VALUES = SchemaShapes.object({
        SegmentHeatPump::COVERAGE => {
          "type" => %w[number null], "minimum" => 0, "maximum" => 1, "x-unit" => "fraction",
          "description" => "The share of the Segment's space heating its blended heat pump covers; null, the " \
                           "default, for what its Electric Heaters leave."
        },
        HeatPumps::Dehumidification::SWITCH => {
          "type" => "boolean",
          "description" => "Whether its blended heat pump dehumidifies while it cools; true, the default. One that " \
                           "does not cool never does."
        },
        HeatPumps::Dehumidification::COP => {
          "type" => %w[number null], "exclusiveMinimum" => 0, "maximum" => HeatPumps::Dehumidification::MAX_COP,
          "description" => "Its COP for dehumidification; null, the default, for Phius's " \
                           "#{HeatPumps::Dehumidification::DEFAULT_COP}."
        }
      }).freeze
      STATUS = {
        "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
        "extension_status" => { "type" => %w[string null],
                                "description" => "The stored envelope's status, as a record read reports it; null " \
                                                 "when the Segment has none." }
      }.freeze
      READ_RESULT = SchemaShapes.object({
        "id" => SEGMENT_ID,
        "values" => SchemaShapes.described(VALUES, "The six settings: the stored payload when it is understood, " \
                                                   "else the defaults.")
      }.merge(STATUS)).freeze
      HEAT_PUMP_READ_RESULT = SchemaShapes.object({
        "id" => SEGMENT_ID,
        "values" => SchemaShapes.described(HEAT_PUMP_VALUES, "The stored payload when it is understood, with the " \
                                                             "default for each field it leaves out, else the " \
                                                             "defaults.")
      }.merge(STATUS)).freeze

      module_function

      def install(feature)
        feature.extension(SegmentSettings::EXTENSION)
        feature.query(READ, :description => "One Building Segment's mechanical settings (mechanical cooling, the " \
                                            "mechanical room temperature and summer ventilation), with the " \
                                            "defaults where it has none.",
                            :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                            :refuses => %w[target.not_found record.unreadable],
                            :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
          SegmentSettings.read(request, request.params.fetch("id"))
        end
        install_heat_pump(feature)
      end

      def install_heat_pump(feature)
        feature.extension(SegmentHeatPump::EXTENSION)
        feature.query(HEAT_PUMP_READ, :description => "One Building Segment's heat pump settings: the share of its " \
                                                      "space heating its blended heat pump covers, null while it " \
                                                      "takes what the Electric Heaters leave, and its " \
                                                      "dehumidification.",
                                      :params => SchemaShapes.object({ "id" => SEGMENT_ID }),
                                      :result => HEAT_PUMP_READ_RESULT,
                                      :refuses => %w[target.not_found record.unreadable],
                                      :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
          SegmentHeatPump.read(request, request.params.fetch("id"))
        end
      end
    end
  end
end
