# frozen_string_literal: true

module PhComposer
  module Certification
    # The Phius certification settings of one Building Segment: a structured extension on the Segment record
    # (context/EXTENSIBILITY.md, "Building Segment settings"). Zones' Save stages it like every settings section, so
    # this feature writes no record. A Segment with no payload, or one this version does not understand, reads
    # the defaults, which are honeybee-ph's own (honeybee_ph/phius.py, PhiusCertification). The number of floors
    # (honeybee_ph/bldg_segment.py, num_floor_levels) is null until it is entered, and null exports as 1. The source
    # energy and CO2e factors (EnergyFactors) are null until entered, and null exports the program's. The performance
    # limits (Limits) are entered by default, each null until entered.
    #
    # The default program stays Phius 2021 CORE though Phius 2024 is newer: a Segment with no settings stores
    # nothing to tell a new one from an old one, so a newer default would change what existing Models export.
    module Segment
      NAMESPACE = "#{FEATURE_ID}.segment"
      SEGMENT_KIND = Zones::Options::SEGMENT_KIND
      # Each field's values, in the order the section offers them. The translation maps each to honeybee-ph's
      # PhiusCertification enums (python/ph_composer_translation/certification_sections.py).
      CHOICES = {
        "category" => %w[residential non_residential],
        "program" => Program::ALL.keys,
        "use" => %w[residential office_administrative school other undefined_unfinished],
        "status" => %w[in_planning under_construction complete],
        "type" => %w[new_construction retrofit mixed]
      }.transform_values(&:freeze).freeze
      # Whether the Building Segment is in Passive House certification scope. Omitted in older stored payloads,
      # which then read true so existing Models keep working.
      CERTIFIED = "certified"
      DEFAULT_CERTIFIED = true
      # The number of total full-height floors, as Phius counts them: a basement included. It may be left out of a
      # payload, which then reads null, so settings stored before it existed stay understood.
      FLOORS = "number_of_floors"
      # What a Segment with none entered exports: honeybee-ph's own default.
      DEFAULT_FLOORS = 1
      FIELDS = ([CERTIFIED] + CHOICES.keys + [FLOORS] + EnergyFactors::FIELDS + Limits::FIELDS).freeze
      DEFAULTS = { CERTIFIED => DEFAULT_CERTIFIED, "category" => "residential", "program" => "phius_2021_core",
                   "use" => "residential", "status" => "in_planning", "type" => "new_construction", FLOORS => nil }
                 .merge(EnergyFactors::FIELDS.to_h { |field| [field, nil] }, Limits::DEFAULTS).freeze

      module_function

      # Every reason `payload` is not a whole certification payload: certification scope, each of the five choices
      # holding one of its values, the number of floors, the factors and the limits where they are given, and nothing
      # else.
      def problems(payload)
        extra = payload.keys - FIELDS
        found = extra.empty? ? [] : ["unknown fields #{extra.sort.join(', ')}"]
        certified = payload.fetch(CERTIFIED, DEFAULT_CERTIFIED)
        found << "#{CERTIFIED} must be true or false" unless [true, false].include?(certified)
        found << "#{FLOORS} must be a whole number of 1 or more, or null" unless floors?(payload[FLOORS])
        found + EnergyFactors.problems(payload) + Limits.problems(payload) + CHOICES.filter_map do |field, values|
          "#{field} must be one of #{values.join(', ')}" unless values.include?(payload[field])
        end
      end

      def floors?(value)
        value.nil? || (value.is_a?(Integer) && value.positive?)
      end

      EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                         :export_relevance => "required", :validate => method(:problems))

      # One Segment's settings as other features read them: the stored payload when it is understood, else the
      # defaults, with whether a payload was used and the envelope's status, null only when the Segment stores
      # none: a stored null or other unreadable envelope is `unsupported`, as a record read says.
      def read(request, id)
        record = request.engine.find(SEGMENT_KIND, id)
        data = record.fetch("extension_data", {})
        envelope = data[NAMESPACE]
        installed = request.registry.catalog.extension(NAMESPACE)
        status = data.key?(NAMESPACE) ? Records::Extension.status(envelope, installed) : nil
        payload = status == "understood" ? envelope.fetch("payload") : nil
        { "id" => id, "values" => values(payload), "stored" => !payload.nil?, "extension_status" => status }
      end

      # One Segment's settings, or nil where its record or its settings cannot be read.
      def readable(request, id)
        found = read(request, id)
        found if [nil, "understood"].include?(found.fetch("extension_status"))
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)

        nil
      end

      # Whether the Segment gets a METr and WUFI-Passive case, so a check about those files covers its Zones. One that
      # cannot be read counts, since the Zones check blocks the export on it.
      def certified?(request, id)
        found = readable(request, id)
        found.nil? || found.fetch("values").fetch(CERTIFIED)
      end

      # Every field's value, from an understood payload or the defaults.
      def values(payload)
        DEFAULTS.merge(DeepCopy.call((payload || {}).slice(*FIELDS)))
      end
    end
  end
end
