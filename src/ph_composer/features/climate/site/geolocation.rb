# frozen_string_literal: true

module PhComposer
  module Climate
    # ShadowInfo can hold the template's coordinates before the Model is georeferenced. Use
    # Model#georeferenced? to distinguish that case. Leave the offset unset because TZOffset may
    # be an estimate from longitude. See context/SKETCHUP_HOST_BEHAVIOR.md, "Geolocation".
    module Geolocation
      NONE = { "geolocated" => false, "latitude_deg" => nil, "longitude_deg" => nil, "hours_from_utc" => nil }.freeze

      module_function

      def read(model)
        return NONE unless model.respond_to?(:georeferenced?) && model.georeferenced?

        shadow = model.shadow_info
        latitude = degrees(shadow["Latitude"], 90)
        longitude = degrees(shadow["Longitude"], 180)
        return NONE if latitude.nil? || longitude.nil?

        { "geolocated" => true, "latitude_deg" => latitude, "longitude_deg" => longitude, "hours_from_utc" => nil }
      end

      def degrees(value, limit)
        return nil unless value.is_a?(Numeric) && value.to_f.finite? && value.abs <= limit

        value.to_f
      end
    end
  end
end
