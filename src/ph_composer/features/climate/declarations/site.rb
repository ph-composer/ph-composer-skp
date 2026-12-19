# frozen_string_literal: true

module PhComposer
  module Climate
    # The Climate tab's Site read, the guarded location and true north edits, and the geolocation and
    # station limit check queries used in Set Location.
    module SiteRegistration
      PREFIX = "#{FEATURE_ID}.site".freeze
      EXAMPLE = { "latitude_deg" => 40.6782, "longitude_deg" => -73.9442, "elevation_m" => 10.0,
                  "climate_zone" => 14, "hours_from_utc" => -5 }.freeze

      module_function

      def install(feature)
        install_location(feature)
        install_true_north(feature)
        install_sketchup_sync(feature)
        feature.snapshot_section(PREFIX, :query => "#{PREFIX}.get", :dependencies => [:model])
      end

      def install_location(feature)
        feature.query("#{PREFIX}.get",
                      :description => "The Model's latitude, longitude, elevation, climate zone, hours from UTC " \
                                      "and true north, with the location state. A new Model reads not_set with " \
                                      "true north at 0 degrees.",
                      :refuses => %w[record.unreadable], :params => Shapes::NONE, :result => Shapes::SITE,
                      :examples => [{}]) do |request|
          Settings.describe_site(Settings::SITE.read_for(request)).merge(Settings::TRUE_NORTH.read_for(request))
        end
        feature.action("#{PREFIX}.update",
                       :description => "Set the five site fields together, guarded by the five last read. " \
                                       "Latitude, longitude and elevation are all given or all null; climate zone " \
                                       "and hours from UTC may be null with the site set.",
                       :refuses => %w[record.unreadable target.changed validation.failed],
                       :params => Shapes.object({
                         "values" => Shapes.described(Settings::SITE_VALUES, "The five new site fields."),
                         "expected_values" => Shapes.described(Settings::SITE_VALUES,
                                                               "The five site fields last read; a change refuses.")
                       }),
                       :result => Shapes::SITE_UPDATE, :undo_name => "Set Site Location",
                       :side_effects => "Stores the site in this SKP.",
                       :examples => [{ "values" => EXAMPLE,
                                       "expected_values" => Settings::SITE_DEFAULTS }]) do |request, proposal|
          site = Settings.propose_site(request, proposal, :values => request.params.fetch("values"),
                                                          :expected_values => request.params.fetch("expected_values"))
          site.merge("limit_check" => Operations.limit_check(request.engine, site))
        end
        feature.query("#{PREFIX}.geolocation",
                      :description => "What SketchUp reports for the Model's geolocation: latitude and longitude " \
                                      "when SketchUp reports the Model geolocated, else nulls. Never an elevation. " \
                                      "Nothing is written to SketchUp or to the Model.",
                      :refuses => [], :params => Shapes::NONE, :result => Shapes::GEOLOCATION,
                      :examples => [{}]) { |request| Geolocation.read(request.model) }
        feature.query("#{PREFIX}.preview_limit_check",
                      :description => "The Phius limit check the Model's climate would get at a proposed latitude, " \
                                      "longitude and elevation; null with no climate. Nothing is written.",
                      :refuses => %w[record.unreadable], :params => Shapes::PROPOSED_SITE,
                      :result => Shapes.object({ "limit_check" => Shapes::LIMIT_CHECK_OR_NULL }),
                      :examples => [EXAMPLE.slice(*Settings::LOCATION_FIELDS)]) do |request|
          { "limit_check" => Operations.limit_check(request.engine, request.params) }
        end
      end

      def install_true_north(feature)
        feature.action("#{PREFIX}.true_north.update",
                       :description => "Set the Model's true north angle independently of its site location, " \
                                       "guarded by the angle last read.",
                       :refuses => %w[record.unreadable target.changed],
                       :params => Shapes.with(Settings::TRUE_NORTH_VALUES,
                                              "expected_true_north_deg" => Shapes.described(Settings::TRUE_NORTH_ANGLE,
                                                                                            "The angle last read.")),
                       :result => Settings::TRUE_NORTH_VALUES, :undo_name => "Set True North",
                       :side_effects => "Stores the angle in this SKP. HBJSON exports use it to orient the building " \
                                        "geometry to true north.",
                       :examples => [{ "true_north_deg" => 25, "expected_true_north_deg" => 0 }]) do |request, proposal|
          angle, expected = request.params.values_at("true_north_deg", "expected_true_north_deg")
          Settings.propose_true_north(request, proposal, :true_north_deg => angle, :expected_true_north_deg => expected)
        end
      end

      def install_sketchup_sync(feature)
        feature.query("#{PREFIX}.apply_to_sketchup_preview",
                      :description => "Compare SketchUp's current ShadowInfo and geolocation with the PH-Composer " \
                                      "site and true north without writing anything.",
                      :refuses => %w[record.unreadable climate.site_not_set],
                      :params => Shapes::NONE, :result => Shapes::SKETCHUP_SYNC_PREVIEW,
                      :examples => [{}]) do |request|
          SketchupSyncHost.preview(request.model)
        end
        feature.action("#{PREFIX}.apply_to_sketchup",
                       :description => "Write the PH-Composer site location, hours from UTC (when set) and true " \
                                       "north to SketchUp's ShadowInfo and GeoReference dictionary so shadows match " \
                                       "the site. Converts PH-Composer's counterclockwise true north to SketchUp's " \
                                       "clockwise NorthAngle. Leaves GeoReferenceNorthAngle, ModelTranslationX/Y, " \
                                       "City and Country unchanged.",
                       :refuses => %w[record.unreadable climate.site_not_set],
                       :params => Shapes::NONE, :result => Shapes::SKETCHUP_SYNC_PREVIEW,
                       :undo_name => "Apply Site to SketchUp",
                       :side_effects => "Updates SketchUp's GeoReference dictionary and ShadowInfo (Latitude, " \
                                        "Longitude, NorthAngle, and TZOffset when set). Records a sync token in " \
                                        "this SKP so Undo and Redo restore ShadowInfo alongside GeoReference.",
                       :examples => [{}]) do |request, proposal|
          SketchupSyncHost.propose(request, proposal)
        end
        feature.on_host_event(:transaction_undone) do |session|
          SketchupSyncHost.state(session).history_changed(:undo)
        end
        feature.on_host_event(:transaction_redone) do |session|
          SketchupSyncHost.state(session).history_changed(:redo)
        end
      end
    end
  end
end
