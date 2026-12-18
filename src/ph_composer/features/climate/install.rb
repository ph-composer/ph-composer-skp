# frozen_string_literal: true

# One feature owns a Model's climate. Today that is the site location and the design temperatures, as
# Model settings, the climate itself, one record with the Phius limit check against the site, the climate
# data folders set up on this computer, the Phius station reader with the station list and attach, and the
# Site export section; the Climate tab joins it later. It requires Zones, which that export section builds
# on; no Zones file names it. Climate is not a Library kind and registers no library provider.
#
#   site/           the climate-zone codes and their labels, and what SketchUp reports for the geolocation
#   settings.rb     location, true north and design-temperature settings and their derived states
#   climate/        the climate record: its schema, the pure rules (completeness, edits, the limit check), the
#                   builder that rewrites its provenance, and its operations
#   folders/        the climate data folders: Climate's section of this computer's settings file and its changes
#   stations/       the Phius station reader, one walk of a folder, and the station list, attach, replace and
#                   source status over them
#   export/         the Site export record with its findings, and the report's climate section
#   export.rb       the Site export section and its preflight
#   codes.rb        the codes under the climate noun
#   declarations/   what Climate registers: the site, the design temperatures, the climate, the summary, the
#                   folders and the stations
module PhComposer
  module Climate
    FEATURE_ID = "ph_composer.climate"
  end
end

require_relative "site/climate_zones"
require_relative "site/geolocation"
require_relative "site/sketchup_sync_pure"
require_relative "site/sketchup_sync_host"
require_relative "settings"
require_relative "climate/schema"
require_relative "climate/completeness"
require_relative "climate/edits"
require_relative "climate/limit_check"
require_relative "climate/record"
require_relative "climate/operations"
require_relative "folders/store"
require_relative "folders/operations"
require_relative "stations/phius_station_file"
require_relative "stations/folder_scan"
require_relative "stations/operations"
require_relative "export/site_record"
require_relative "export/site_report"
require_relative "export"
require_relative "declarations/shapes"
require_relative "declarations/site"
require_relative "declarations/design_temperatures"
require_relative "declarations/climate"
require_relative "declarations/summary"
require_relative "declarations/folders"
require_relative "declarations/stations"
require_relative "codes"

module PhComposer
  module Climate
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.zones"])
      SiteRegistration.install(feature)
      DesignTemperaturesRegistration.install(feature)
      ClimateRegistration.install(feature)
      SummaryRegistration.install(feature)
      FoldersRegistration.install(feature)
      StationsRegistration.install(feature)
      SiteExport.install(feature)
      Codes.install(feature)
    end
  end
end
