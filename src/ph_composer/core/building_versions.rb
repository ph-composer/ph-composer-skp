# frozen_string_literal: true

require "json"
require_relative "dictionaries"
require_relative "records/entity_store"
require_relative "records/identity"

module PhComposer
  # Core index of Building Groups in a Model (context/CONTRACTS.md). Walks from the Model root through
  # plain Groups and stops at the first Group carrying a version, Zone or claiming record. A version
  # record on a ComponentInstance is listed read-only with state "component". The version record never
  # claims its Group, so Make Zone and other authoring commands work inside it.
  module BuildingVersions
    MODEL_DICTIONARY = Dictionaries.register("ph_composer.building_versions")
    MODEL_KEY = "record"
    VERSION_DICTIONARY = "ph_composer.building_version"
    # Never claim the Group: claiming it would block Make Zone inside the Building Group.
    VERSION_STORE = Records::EntityStore.new(VERSION_DICTIONARY, :key => "record", :claims_entity => false,
                                                                 :stops_version_walk => false)
    ID_PREFIX = "bvr"
    ID_PATTERN = Records::Identity.pattern(ID_PREFIX)
    SCHEMA_VERSION = 1

    Entry = Struct.new(:entity, :path, :transform, :record, :state, :locked_above, :shared_above, :hidden,
                       keyword_init: true) do
      def id
        record && record["id"]
      end

      def name
        record && record["name"]
      end

      def group?
        state == "group"
      end

      def component?
        state == "component"
      end

      def unreadable?
        state == "unreadable"
      end

      def existing?
        record && record["existing"] == true
      end

      def locked_flag?
        record && record["locked"] == true
      end

      def copied_from_id
        record && record["copied_from_id"]
      end
    end

    module_function

    def version_entity?(entity)
      (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) && VERSION_STORE.marks?(entity)
    end

    def entry_state(entity)
      read_entry_record(entity).last
    end

    def locked_entity?(entity)
      return false unless version_entity?(entity)

      record, = read_entry_record(entity)
      record&.fetch("locked", false) == true
    end

    # The Model's own building-versions record (`{"schema_version" => 1, "active_id" => ..., "order" => [...]}`),
    # or nil when the Model has never carried one. Reads without creating a dictionary.
    def state(model)
      text = model.attribute_dictionary(MODEL_DICTIONARY)&.[](MODEL_KEY)
      return nil if text.nil?
      unless text.is_a?(String)
        raise CodedError.new("record.unreadable", "The Building Versions state record is unreadable.")
      end

      parsed = JSON.parse(text)
      active_id = parsed["active_id"] if parsed.is_a?(Hash)
      order = parsed["order"] if parsed.is_a?(Hash)
      valid_active = parsed.is_a?(Hash) && parsed.key?("active_id") &&
                     (active_id.nil? || (active_id.is_a?(String) && ID_PATTERN.match?(active_id)))
      valid_order = order.is_a?(Array) && order.all? { |id| id.is_a?(String) && ID_PATTERN.match?(id) }
      unless parsed.is_a?(Hash) && parsed["schema_version"] == SCHEMA_VERSION && valid_active && valid_order
        raise CodedError.new("record.unreadable", "The Building Versions state record is invalid.")
      end

      parsed
    rescue JSON::ParserError
      raise CodedError.new("record.unreadable", "The Building Versions state record is not valid JSON.")
    end

    # Every Building Group or version ComponentInstance reachable from the Model root through plain Groups.
    def index(model)
      found = []
      walk(model.entities, [], Geom::Transformation.new, found, :locked => false, :shared => false, :hidden => false)
      found
    end

    # The Entry whose path is a prefix of `path`, or nil when `path` sits outside every version.
    def entry_for_path(model, path)
      return nil unless path.is_a?(Array) && !path.empty?

      index(model).find { |entry| entry.path.length <= path.length && path[0, entry.path.length] == entry.path }
    end

    # The Entry that holds `entity` (or is `entity` itself), or nil when `entity` sits outside every version.
    def containing_entry(model, entity)
      entries = index(model)
      return nil if entries.empty?
      return entries.find { |entry| entry.entity.equal?(entity) } if version_entity?(entity)

      current = entity
      while current.respond_to?(:parent)
        parent = current.parent
        break if parent.nil? || parent.equal?(model)
        break if parent.respond_to?(:entities) && parent.entities.equal?(model.entities)

        holder = single_holder(parent)
        break unless holder
        return entries.find { |entry| entry.entity.equal?(holder) } if version_entity?(holder)

        current = holder
      end
      nil
    end

    def walk(entities, path, transform, found, locked:, shared:, hidden:)
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)

        if VERSION_STORE.marks?(entity)
          record, entry_state = read_entry_record(entity)
          found << Entry.new(
            :entity => entity, :path => (path + [entity.persistent_id]).freeze,
            :transform => transform * entity.transformation, :record => record&.freeze, :state => entry_state,
            :locked_above => locked, :shared_above => shared, :hidden => hidden || hidden?(entity)
          ).freeze
          next
        end

        next unless entity.is_a?(Sketchup::Group)
        next if Records::EntityStore.stops_version_walk?(entity)

        walk(entity.entities, path + [entity.persistent_id], transform * entity.transformation, found,
             :locked => locked || entity.locked?, :shared => shared || shared?(entity),
             :hidden => hidden || hidden?(entity))
      end
    end
    private_class_method :walk

    def read_entry_record(entity)
      raw = entity.get_attribute(VERSION_DICTIONARY, VERSION_STORE.key)
      record = if raw.is_a?(String)
                 begin
                   VERSION_STORE.read(entity)
                 rescue CodedError
                   nil
                 end
               end
      valid = valid_record?(record)
      if entity.is_a?(Sketchup::ComponentInstance)
        [valid ? record : nil, "component"]
      else
        [valid ? record : nil, valid ? "group" : "unreadable"]
      end
    end
    private_class_method :read_entry_record

    def valid_record?(record)
      record.is_a?(Hash) && record["schema_version"] == SCHEMA_VERSION &&
        ID_PATTERN.match?(record["id"].to_s) && record["name"].is_a?(String) && !record["name"].strip.empty?
    end
    private_class_method :valid_record?

    def single_holder(parent)
      instances = if parent.respond_to?(:instances)
                    parent.instances
                  elsif parent.respond_to?(:entities) && parent.entities.respond_to?(:group_instances)
                    parent.entities.group_instances
                  end
      instances && instances.length == 1 ? instances.first : nil
    end
    private_class_method :single_holder

    def shared?(entity)
      definition = entity.respond_to?(:definition) ? entity.definition : nil
      definition.respond_to?(:instances) && definition.instances.length > 1
    end
    private_class_method :shared?

    def hidden?(entity)
      return true if entity.respond_to?(:hidden?) && entity.hidden?

      tag = entity.respond_to?(:layer) ? entity.layer : nil
      while tag
        return true if tag.respond_to?(:visible?) && !tag.visible?

        tag = tag.respond_to?(:folder) ? tag.folder : nil
      end
      false
    end
    private_class_method :hidden?
  end
end
