# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # One value of a foundation interface: its key in the payload, its words in a message, the Units quantity it is
    # shown in, whether it must be above 0 (else 0 or more), and what a blank exports as, or nil where a blank has
    # no default.
    Value = Struct.new(:key, :label, :quantity, :above_zero, :default, keyword_init: true)
    # One type of foundation interface: its label in the panel and the export, and its values' keys in order.
    Type = Struct.new(:label, :keys, keyword_init: true)

    # The foundation interfaces of one Building Segment: a structured extension on the Segment record
    # (context/CONTRACTS.md, "Foundation interfaces"). Zones' Save stages it like every settings section, so this
    # feature writes no record. A Segment with no payload, or one this version does not understand, has none.
    #
    # A value is a number as entered or null. A null value follows the Model where the Model gives one
    # (Suggestion), else exports its default; a null value with neither leaves its interface out of the export with a
    # warning. `resolve` is the one place that decides what an interface exports, and the read, the checks and the
    # export all call it.
    module Segment
      NAMESPACE = "#{FEATURE_ID}.segment"
      SEGMENT_KIND = Zones::Options::SEGMENT_KIND
      INTERFACES = "interfaces"
      FIELDS = [INTERFACES].freeze
      EMPTY = { INTERFACES => [] }.freeze
      # METr takes up to three foundation interfaces for each case, and PHX makes one case per Segment.
      LIMIT = 3
      # The U-value of an uninsulated floor, 1 Btu/(h ft² °F), what Phius takes for a crawlspace floor with none
      # entered (2024 Certification Guidebook, 1.4.4.4).
      UNINSULATED_FLOOR_U = 5.678

      VALUES = [
        Value.new(:key => "floor_area_m2", :label => "floor area", :quantity => "area", :above_zero => true),
        Value.new(:key => "floor_u_w_m2k", :label => "floor U-value", :quantity => "u_value", :above_zero => true),
        Value.new(:key => "exposed_perimeter_m", :label => "exposed perimeter", :quantity => "length",
                  :above_zero => true),
        Value.new(:key => "depth_below_grade_m", :label => "mean depth below grade", :quantity => "length",
                  :above_zero => false),
        Value.new(:key => "wall_u_w_m2k", :label => "basement wall U-value", :quantity => "u_value",
                  :above_zero => true),
        Value.new(:key => "crawlspace_wall_height_m", :label => "crawlspace wall height above grade",
                  :quantity => "length", :above_zero => false),
        Value.new(:key => "crawlspace_wall_u_w_m2k", :label => "crawlspace wall U-value", :quantity => "u_value",
                  :above_zero => true),
        Value.new(:key => "crawlspace_floor_u_w_m2k", :label => "crawlspace floor U-value", :quantity => "u_value",
                  :above_zero => true, :default => UNINSULATED_FLOOR_U),
        Value.new(:key => "vent_opening_m2", :label => "crawlspace vent openings", :quantity => "area",
                  :above_zero => false, :default => 0.0)
      ].to_h { |value| [value.key, value.freeze] }.freeze
      COMMON = %w[floor_area_m2 floor_u_w_m2k exposed_perimeter_m].freeze
      # Each type, in the order the panel offers them. Phius allows no unheated basement (1.4.4.4), so it has none.
      TYPES = {
        "heated_basement" => Type.new(:label => "Heated basement",
                                      :keys => (COMMON + %w[depth_below_grade_m wall_u_w_m2k]).freeze),
        "slab_on_grade" => Type.new(:label => "Slab on grade", :keys => COMMON),
        "suspended_floor" => Type.new(:label => "Suspended floor",
                                      :keys => (COMMON + %w[crawlspace_wall_height_m crawlspace_wall_u_w_m2k
                                                            crawlspace_floor_u_w_m2k vent_opening_m2]).freeze)
      }.transform_values(&:freeze).freeze
      # Where an exported value comes from: typed by the user, worked out from the Model, or a blank's default.
      ENTERED = "entered"
      MODEL = "model"
      DEFAULT = "default"

      module_function

      # Every reason `payload` is not a foundation interface payload: `interfaces` alone, a list of up to three, each
      # a type and exactly that type's values, each null or a number of its sign.
      def problems(payload)
        extra = payload.keys - FIELDS
        found = extra.empty? ? [] : ["unknown fields #{extra.sort.join(', ')}"]
        list = payload[INTERFACES]
        unless list.is_a?(Array) && list.length <= LIMIT
          return found + ["#{INTERFACES} must be a list of up to #{LIMIT} foundation interfaces"]
        end

        found + list.each_with_index.flat_map { |entry, index| interface_problems(entry, "#{INTERFACES}[#{index}]") }
      end

      def interface_problems(entry, label)
        return ["#{label} must be an object with type and values"] unless entry.is_a?(Hash)

        extra = entry.keys - %w[type values]
        found = extra.empty? ? [] : ["#{label} has unknown fields #{extra.sort.join(', ')}"]
        type = TYPES[entry["type"]]
        return found + ["#{label}.type must be one of #{TYPES.keys.join(', ')}"] unless type

        values = entry["values"]
        return found + ["#{label}.values must be an object"] unless values.is_a?(Hash)

        missing = type.keys - values.keys
        unknown = values.keys - type.keys
        found << "#{label}.values is missing #{missing.join(', ')}" unless missing.empty?
        found << "#{label}.values has keys a #{entry['type']} does not take: #{unknown.sort.join(', ')}" unless
          unknown.empty?
        found + (type.keys & values.keys).filter_map { |key| value_problem(values[key], VALUES.fetch(key), label) }
      end

      def value_problem(value, definition, label)
        return if value.nil?
        return if finite?(value) && (definition.above_zero ? value.positive? : value >= 0)

        "#{label}.values.#{definition.key} must be a number #{definition.above_zero ? 'above 0' : 'of 0 or more'}, " \
          "or null"
      end

      def finite?(value)
        value.is_a?(Numeric) && value.real? && value.to_f.finite?
      end

      EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                         :export_relevance => "required", :validate => method(:problems))

      # One Segment's interfaces as other features read them: the stored payload when it is understood, else none,
      # with whether a payload was used and the envelope's status, null only when the Segment stores none: a stored
      # null or other unreadable envelope is `unsupported`, as a record read says.
      def read(request, id)
        record = request.engine.find(SEGMENT_KIND, id)
        data = record.fetch("extension_data", {})
        installed = request.registry.catalog.extension(NAMESPACE)
        status = data.key?(NAMESPACE) ? Records::Extension.status(data[NAMESPACE], installed) : nil
        payload = status == "understood" ? data.fetch(NAMESPACE).fetch("payload") : nil
        { "id" => id, "values" => values(payload), "stored" => !payload.nil?, "extension_status" => status }
      end

      # The payload, or none, as a copy.
      def values(payload)
        DeepCopy.call(EMPTY.merge((payload || {}).slice(*FIELDS)))
      end

      # Each interface of `values` as it exports: its number in the list (from 1), its type, its name, and `resolve`.
      # `found` holds the Model's values for each interface by its place in the list (Suggestion::Found#values);
      # without it a blank takes only its default.
      def interfaces(values, found = [])
        list = values.fetch(INTERFACES)
        names = names(list.map { |entry| entry.fetch("type") })
        list.each_with_index.map do |entry, index|
          { "number" => index + 1, "type" => entry.fetch("type"), "name" => names.fetch(index) }
            .merge(resolve(entry, found[index] || {}))
        end
      end

      # What one interface exports: each of its type's values, as entered, else from the Model (`model`, by key),
      # else the default, else null; where each comes from (`ENTERED`, `MODEL` or `DEFAULT`, null for none); and the
      # keys with none, which leave it out of the export.
      def resolve(entry, model = {})
        entered = entry.fetch("values")
        found = TYPES.fetch(entry.fetch("type")).keys.to_h do |key|
          [key, source(entered[key], model[key], VALUES.fetch(key).default)]
        end
        { "values" => found.transform_values(&:first), "sources" => found.transform_values(&:last),
          "missing" => found.select { |_key, (value, _source)| value.nil? }.keys }
      end

      def source(entered, model, default)
        return [entered, ENTERED] unless entered.nil?
        return [model, MODEL] unless model.nil?
        return [default, DEFAULT] unless default.nil?

        [nil, nil]
      end

      # Each type's label, numbered where the type is in the list more than once: Slab on grade 1, Slab on grade 2.
      def names(types)
        types.each_with_index.map do |type, index|
          label = TYPES.fetch(type).label
          next label if types.count(type) == 1

          "#{label} #{types.first(index + 1).count(type)}"
        end
      end
    end
  end
end
