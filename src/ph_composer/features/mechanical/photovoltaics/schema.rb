# frozen_string_literal: true

module PhComposer
  module Mechanical
    PHOTOVOLTAIC_KIND = "#{FEATURE_ID}.photovoltaic"

    # The photovoltaic Array: a Model-owned definition of one array, the values honeybee-ph's PhPhotovoltaicDevice
    # carries. Its capacity is the nameplate rating in kW, its annual production the yearly total from PVWatts before
    # any utilization factor, and its utilization factor the share of that production credited. Each is blank until
    # typed: nothing comes from the Model, and a blank factor never stands for 100%. It is a definition only: which
    # Building Segment has it is stored on the Segment.
    #
    # Its location is on site or off site. An on-site Array's factor is entered, or worked out by METr's PV
    # utilization calculator; an off-site Array's kind says how the project owns its production, and METr credits it.
    # The choices that do not apply stay stored and are not read, so switching back keeps a typed factor. A record
    # stored before these choices existed has none of them and reads as on site with an entered factor.
    module Photovoltaics
      KIND_ID = PHOTOVOLTAIC_KIND
      LOCATIONS = %w[on_site off_site].freeze
      ONSITE_METHODS = %w[entered calculator].freeze
      # Directly owned off-site, community, a virtual power purchase agreement and renewable energy certificates.
      OFFSITE_KINDS = %w[owned community virtual_ppa recs].freeze
      FIELDS = Fields.with_source_snapshot(Fields.common + [
        Fields.field("manufacturer", { "type" => %w[string null], "description" => "The maker; absent when unknown." }),
        Fields.field("model",
                     { "type" => %w[string null], "description" => "The maker's model; absent when unknown." }),
        Fields.field("capacity_kw", { "type" => %w[number null], "exclusiveMinimum" => 0, "x-unit" => "kW",
                                      "description" => "The array's nameplate capacity in kW; absent when not " \
                                                       "entered." }),
        Fields.field("annual_production_kwh", { "type" => %w[number null], "minimum" => 0, "x-unit" => "kWh/yr",
                                                "description" => "The yearly total it produces, before any " \
                                                                 "utilization factor; absent when not entered." }),
        Fields.field("utilization_factor", { "type" => %w[number null], "minimum" => 0, "maximum" => 1,
                                             "x-unit" => "fraction",
                                             "description" => "The share of its production credited, 0 to 1; " \
                                                              "absent when not entered." }),
        Fields.field("location", { "type" => "string", "enum" => LOCATIONS,
                                   "description" => "Where the array is: on_site or off_site; absent reads " \
                                                    "on_site." }),
        Fields.field("onsite_method", { "type" => "string", "enum" => ONSITE_METHODS,
                                        "description" => "How an on-site array's utilization is found: entered (its " \
                                                         "utilization factor) or calculator (METr's PV utilization " \
                                                         "calculator); absent reads entered." }),
        Fields.field("offsite_kind", { "type" => %w[string null], "enum" => OFFSITE_KINDS + [nil],
                                       "description" => "How the project owns an off-site array's production: " \
                                                        "owned, community, virtual_ppa or recs; absent until " \
                                                        "chosen." })
      ])
      SNAPSHOT_SCHEMA = Fields.source_snapshot_schema(FIELDS)

      KIND = Records::RecordKind.new(
        :id => KIND_ID, :label => "Array", :schema_version => 1, :id_prefix => "pva", :fields => FIELDS,
        :home => :version,
        :validate => ->(values) { Fields.problems(values) + Fields.source_problems(values["source"], SNAPSHOT_SCHEMA) }
      )

      module_function

      # A new Array is on site with an entered factor, and has no values but its name: each is typed.
      def defaults(values)
        { "location" => "on_site", "onsite_method" => "entered" }.merge(Fields.defaults(values))
      end

      # Where the Array is; a record with none is on site.
      def location(values)
        values["location"] || "on_site"
      end

      # How an on-site Array's utilization is found; a record with none has an entered factor.
      def onsite_method(values)
        values["onsite_method"] || "entered"
      end

      # Whether the Array's factor is the typed one: on site, entered. Otherwise METr credits it.
      def entered_factor?(values)
        location(values) == "on_site" && onsite_method(values) == "entered"
      end

      # The values an Array still needs before it exports: a production above 0, and a factor where it is entered or
      # an off-site kind where it is off site. A production of 0 reaches METr as no number.
      def missing(values)
        production = values["annual_production_kwh"]
        found = production.nil? || production.zero? ? ["annual_production_kwh"] : []
        found << "utilization_factor" if entered_factor?(values) && values["utilization_factor"].nil?
        found << "offsite_kind" if location(values) == "off_site" && values["offsite_kind"].nil?
        found
      end

      # The factor the Array exports: the typed one where it is entered, else 1.0, and METr works out the share
      # credited. Nil while an entered factor is blank.
      def exported_factor(values)
        entered_factor?(values) ? values["utilization_factor"] : 1.0
      end

      # The production credited, production times an entered factor; nil while either is blank, and where METr works
      # it out.
      def credited_kwh(values)
        production = values["annual_production_kwh"]
        factor = values["utilization_factor"]
        production && factor && entered_factor?(values) ? production * factor : nil
      end

      # The name the Array exports under: its name with its capacity and maker, as Phius asks for the device's name
      # (2024 Certification Guidebook, 1.4.4.14): "Roof south (50 kW, Maker)". A name that already holds "kW" (or
      # "kWp") as a word or after a number is left as typed, and a blank capacity or maker adds nothing.
      def export_name(values)
        name = values.fetch("name")
        return name if name.match?(/(?<![a-z])kwp?(?![a-z])/i)

        capacity = values["capacity_kw"]
        parts = [capacity && "#{number(capacity)} kW", values["manufacturer"]&.strip].reject { |part| part.to_s.empty? }
        parts.empty? ? name : "#{name} (#{parts.join(', ')})"
      end

      # A number as a person types it: up to three decimal places, no trailing zeros.
      def number(value)
        format("%.3f", value).sub(/\.?0+\z/, "")
      end
    end
  end
end
