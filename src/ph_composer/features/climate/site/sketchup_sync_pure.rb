# frozen_string_literal: true

module PhComposer
  module Climate
    # Pure planning and angle-conversion rules for writing the Site's location and True North to SketchUp's
    # ShadowInfo and GeoReference dictionary. SketchUp ShadowInfo["NorthAngle"] is positive clockwise from +Y
    # and wraps into [0, 360), opposite PH-Composer's true_north_deg (positive counterclockwise from +Y).
    module SketchupSyncPure
      COORD_TOLERANCE_DEG = 1e-6
      ANGLE_TOLERANCE_DEG = 1e-6
      TZ_TOLERANCE_H = 1e-6

      module_function

      def true_north_to_shadow_north(true_north_deg)
        angle = (-true_north_deg.to_f) % 360.0
        angle.zero? ? 0.0 : angle
      end

      def shadow_north_to_true_north(north_angle)
        return nil unless finite_number?(north_angle)

        raw = (-north_angle.to_f) % 360.0
        signed = raw > 180.0 ? raw - 360.0 : raw
        rounded = signed.round(6)
        rounded.zero? ? 0.0 : rounded
      end

      def angle_close?(actual, expected, tolerance = ANGLE_TOLERANCE_DEG)
        return false unless finite_number?(actual) && finite_number?(expected)

        diff = ((actual.to_f - expected.to_f + 180.0) % 360.0) - 180.0
        diff.abs <= tolerance
      end

      def close?(actual, expected, tolerance)
        return false unless finite_number?(actual) && finite_number?(expected)

        (actual.to_f - expected.to_f).abs <= tolerance
      end

      def finite_number?(value)
        value.is_a?(Numeric) && value.to_f.finite?
      end

      def finite_or_nil(value)
        finite_number?(value) ? value.to_f : nil
      end

      # Builds the preview document (`current`, `proposed`, `changed`) and exact ShadowInfo / GeoReference
      # writes for applying the PH-Composer Site and True North to SketchUp. Raises climate.site_not_set
      # when latitude, longitude and elevation are not set.
      def plan(site:, true_north_deg:, current_shadow:, current_georef:, georeferenced:)
        if site.fetch("state") != "set" || site["latitude_deg"].nil? || site["longitude_deg"].nil?
          raise CodedError.new(Stations::Operations::SITE_NOT_SET,
                               "The site's latitude, longitude and elevation are not set. Nothing was written.")
        end

        shadow = current_shadow || {}
        georef = current_georef || {}
        current = build_current(shadow, georeferenced)
        proposed, target_tz, write_tz = build_proposed(site, true_north_deg, current)
        changed = !matches?(shadow, georef, georeferenced, proposed, write_tz)
        shadow_writes = {
          "Latitude" => proposed.fetch("latitude_deg"),
          "Longitude" => proposed.fetch("longitude_deg"),
          "NorthAngle" => proposed.fetch("shadow_north_angle_deg")
        }
        shadow_writes["TZOffset"] = target_tz if write_tz
        georef_writes = {
          "Latitude" => proposed.fetch("latitude_deg"),
          "Longitude" => proposed.fetch("longitude_deg"),
          "UsesGeoReferencing" => true,
          "LocationSource" => "Manual"
        }
        {
          :result => { "current" => current, "proposed" => proposed, "changed" => changed },
          :changed => changed,
          :shadow_writes => shadow_writes,
          :georef_writes => georef_writes
        }
      end

      def build_current(shadow, georeferenced)
        {
          "geolocated" => georeferenced ? true : false,
          "latitude_deg" => finite_or_nil(shadow["Latitude"]),
          "longitude_deg" => finite_or_nil(shadow["Longitude"]),
          "true_north_deg" => shadow_north_to_true_north(shadow["NorthAngle"]),
          "shadow_north_angle_deg" => finite_or_nil(shadow["NorthAngle"]),
          "hours_from_utc" => finite_or_nil(shadow["TZOffset"])
        }
      end

      def build_proposed(site, true_north_deg, current)
        target_lat = site.fetch("latitude_deg").to_f
        target_lon = site.fetch("longitude_deg").to_f
        target_true_north = true_north_deg.to_f
        target_true_north = 0.0 if target_true_north.zero?
        target_shadow_north = true_north_to_shadow_north(target_true_north)
        write_tz = !site.fetch("hours_from_utc").nil?
        target_tz = write_tz ? site.fetch("hours_from_utc").to_f : current["hours_from_utc"]
        proposed = {
          "geolocated" => true,
          "latitude_deg" => target_lat,
          "longitude_deg" => target_lon,
          "true_north_deg" => target_true_north,
          "shadow_north_angle_deg" => target_shadow_north,
          "hours_from_utc" => target_tz,
          "tz_offset_written" => write_tz
        }
        [proposed, target_tz, write_tz]
      end

      def matches?(shadow, georef, georeferenced, proposed, write_tz)
        lat = proposed.fetch("latitude_deg")
        lon = proposed.fetch("longitude_deg")
        shadow_ok = close?(shadow["Latitude"], lat, COORD_TOLERANCE_DEG) &&
                    close?(shadow["Longitude"], lon, COORD_TOLERANCE_DEG) &&
                    angle_close?(shadow["NorthAngle"], proposed.fetch("shadow_north_angle_deg")) &&
                    (!write_tz || close?(shadow["TZOffset"], proposed.fetch("hours_from_utc"), TZ_TOLERANCE_H))
        georef_ok = (georeferenced ? true : false) &&
                    georef["UsesGeoReferencing"] == true &&
                    close?(georef["Latitude"], lat, COORD_TOLERANCE_DEG) &&
                    close?(georef["Longitude"], lon, COORD_TOLERANCE_DEG)
        shadow_ok && georef_ok
      end

      private_class_method :build_current, :build_proposed, :matches?
    end
  end
end
