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
    DEFAULT_FIRST_NAME = "Building"

    OutsideEntry = Struct.new(:entity, :path, :transform, :locked, :shared, :component_wrapped, keyword_init: true)

    # Rollback verification scope covering the Model's Building Versions state dictionary, every indexed
    # Building Version's flags/visibility/record/name, the active edit path, optional direct child lists of
    # mutated parent containers (without descending into Zones or inactive versions), optional direct
    # `ph_composer.*` dictionaries on specific container entities (such as a native copy), and (on
    # first-version creation) any `:version`-home catalog dictionaries sitting on the Model before migration.
    class MutationScope
      def initialize(catalog: nil, parent_paths: [], dictionary_paths: [])
        @catalog = catalog
        @parent_paths = normalize_paths(parent_paths)
        @dictionary_paths = normalize_paths(dictionary_paths)
      end

      def path
        ["ph_composer.building_versions.state"]
      end

      def capture(model)
        state_attr = model.attribute_dictionary(MODEL_DICTIONARY)&.[](MODEL_KEY)
        versions = BuildingVersions.index(model).map do |entry|
          entity = entry.entity
          [entry.path, entry.state, entity.get_attribute(VERSION_DICTIONARY, VERSION_STORE.key),
           entity.respond_to?(:name) ? entity.name : nil,
           entity.respond_to?(:hidden?) ? entity.hidden? : nil,
           entity.respond_to?(:locked?) ? entity.locked? : nil]
        end
        payload = { "state" => state_attr, "versions" => versions,
                    "edit_path" => Array(model.active_path).map(&:persistent_id) }
        lookup = OccurrencePath::Lookup.new(model) unless @parent_paths.empty? && @dictionary_paths.empty?
        payload["parent_children"] = parent_children(model, lookup) unless @parent_paths.empty?
        payload["entity_dictionaries"] = entity_dictionaries(model, lookup) unless @dictionary_paths.empty?
        payload["model_version_records"] = model_version_records(model) if @catalog
        CanonicalJson.digest(payload)
      end

      def unchanged?(model, before)
        capture(model) == before
      rescue StandardError
        false
      end

      private

      def normalize_paths(paths)
        Array(paths).map { |item| Array(item).map { |id| Integer(id) }.freeze }.uniq.freeze
      end

      def parent_children(model, lookup)
        @parent_paths.map do |parent_path|
          entities = parent_entities(model, parent_path, lookup)
          rows = entities.to_a.map { |entity| [entity.persistent_id, entity.class.name] }.sort_by(&:first)
          [parent_path, rows]
        end
      end

      def parent_entities(model, parent_path, lookup)
        return OccurrencePath.root_entities(model) if parent_path.empty?

        parent = OccurrencePath.entity_at(model, parent_path, :lookup => lookup)
        unless parent.is_a?(Sketchup::Group)
          raise CodedError.new("target.not_found", "Parent #{parent_path.inspect} no longer resolves.")
        end

        parent.entities
      end

      def entity_dictionaries(model, lookup)
        @dictionary_paths.map do |entity_path|
          entity = OccurrencePath.entity_at(model, entity_path, :lookup => lookup)
          raise CodedError.new("target.not_found", "Entity #{entity_path.inspect} no longer resolves.") unless entity

          [entity_path, ph_dictionaries(entity)]
        end
      end

      def ph_dictionaries(entity)
        Array(entity.attribute_dictionaries)
          .select { |dict| dict.name.start_with?("ph_composer.") }
          .sort_by(&:name)
          .to_h do |dict|
            values = {}
            dict.each { |key, value| values[key.to_s] = value }
            [dict.name, values]
          end
      end

      def model_version_records(model)
        @catalog.kinds.select { |kind| kind.home == :version }.sort_by(&:id).map do |kind|
          dict_name = kind.store.dictionary
          dict = model.attribute_dictionary(dict_name)
          [dict_name, dict ? dict.to_a.sort_by(&:first) : nil]
        end
      end
    end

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

    # Whether `entity` is a version's container and `names`, the extension's dictionaries on it, are all the version's
    # own: its record and those of the `catalog` kinds it keeps (`migrate_model_version_records`). A mark a user put
    # on the container is not, nor is any dictionary no installed kind names.
    def only_version_records?(entity, names, catalog)
      return false unless version_entity?(entity)

      kept = catalog.kinds.select { |kind| kind.home == :version }.map { |kind| kind.store.dictionary }
      (names - kept - [VERSION_DICTIONARY]).empty?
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
      walk(model.entities, [], Geom::Transformation.new, found, :locked => false, :shared => false, :hidden => false,
                                                                :free => Records::RecordFree.for(model))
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

    # `free` (Records::RecordFree) says which Groups hold no record, and so no version.
    def walk(entities, path, transform, found, locked:, shared:, hidden:, free:)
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
        next if Records::EntityStore.stops_version_walk?(entity) || free.skip?(entity)

        walk(entity.entities, path + [entity.persistent_id], transform * entity.transformation, found,
             :locked => locked || entity.locked?, :shared => shared || shared?(entity),
             :hidden => hidden || hidden?(entity), :free => free)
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
      return false unless record.is_a?(Hash) && record["schema_version"] == SCHEMA_VERSION &&
                          ID_PATTERN.match?(record["id"].to_s) &&
                          record["name"].is_a?(String) && !record["name"].strip.empty?
      return false if record.key?("copied_from_id") && !record["copied_from_id"].nil? &&
                      !(record["copied_from_id"].is_a?(String) && ID_PATTERN.match?(record["copied_from_id"]))
      return false if record.key?("existing") && ![true, false].include?(record["existing"])
      return false if record.key?("locked") && ![true, false].include?(record["locked"])
      return false if record.key?("user_data") && !record["user_data"].is_a?(Hash)
      return false if record.key?("extension_data") && !record["extension_data"].is_a?(Hash)

      true
    end

    def build_record(id:, name:, existing: false, locked: false, copied_from_id: nil, user_data: {},
                     extension_data: {})
      record = {
        "id" => id,
        "schema_version" => SCHEMA_VERSION,
        "name" => name.to_s.strip,
        "existing" => existing == true,
        "locked" => locked == true,
        "copied_from_id" => copied_from_id,
        "user_data" => DeepCopy.call(user_data),
        "extension_data" => DeepCopy.call(extension_data)
      }
      validate_record!(record)
    end

    def validate_record!(record)
      raise CodedError.new("record.unreadable", "The Building Version record is not a Hash.") unless record.is_a?(Hash)
      unless record["schema_version"] == SCHEMA_VERSION
        raise CodedError.new("record.unreadable", "Unsupported Building Version schema.")
      end
      unless ID_PATTERN.match?(record["id"].to_s)
        raise CodedError.new("record.unreadable", "The Building Version id is invalid.")
      end
      unless record["name"].is_a?(String) && !record["name"].strip.empty?
        raise CodedError.new("validation.failed", "Building Version name cannot be blank.")
      end
      unless record["copied_from_id"].nil? || ID_PATTERN.match?(record["copied_from_id"].to_s)
        raise CodedError.new("record.unreadable", "The copied_from_id is invalid.")
      end
      unless [true, false].include?(record["existing"]) && [true, false].include?(record["locked"])
        raise CodedError.new("record.unreadable", "Building Version flags must be booleans.")
      end
      if (record.key?("user_data") && !record["user_data"].is_a?(Hash)) ||
         (record.key?("extension_data") && !record["extension_data"].is_a?(Hash))
        raise CodedError.new("record.unreadable", "Building Version metadata must be objects.")
      end

      record
    end

    def write_record(group, record)
      validate_record!(record)
      VERSION_STORE.write(group, record)
    end

    def write_state(model, active_id:, order:)
      unless active_id.nil? || (active_id.is_a?(String) && ID_PATTERN.match?(active_id))
        raise CodedError.new("record.unreadable", "The Building Versions active_id is invalid.")
      end
      unless order.is_a?(Array) && order.uniq.length == order.length &&
             order.all? { |id| id.is_a?(String) && ID_PATTERN.match?(id) }
        raise CodedError.new("record.unreadable", "The Building Versions order is invalid.")
      end

      payload = { "schema_version" => SCHEMA_VERSION, "active_id" => active_id, "order" => order }
      model.set_attribute(MODEL_DICTIONARY, MODEL_KEY, CanonicalJson.generate(payload))
      payload
    end

    # Never use Model#delete_attribute (SKETCHUP_HOST_BEHAVIOR.md: returns nil without deleting).
    def delete_state(model)
      model.attribute_dictionary(MODEL_DICTIONARY, false)&.delete_key(MODEL_KEY)
    end

    def snapshot_dictionaries(entity)
      return {} unless entity.respond_to?(:attribute_dictionaries) && entity.attribute_dictionaries

      entity.attribute_dictionaries.each_with_object({}) do |dictionary, snapshot|
        next if dictionary.name.start_with?("SU_")

        snapshot[dictionary.name] = dictionary.each_with_object({}) do |(key, value), values|
          values[key] = DeepCopy.call(value)
        end
      end
    end

    def write_dictionaries(target, snapshot)
      snapshot.each do |name, values|
        values.each { |key, value| target.set_attribute(name, key, DeepCopy.call(value)) }
      end
      Records::RecordFree.record_changed(target)
    end

    def ordered_entries(model)
      entries = index(model)
      current = state(model)
      return entries unless current

      order = current.fetch("order")
      by_id = entries.each_with_index.with_object({}) do |(entry, _idx), map|
        (map[entry.id] ||= []) << entry if entry.id
      end
      ordered = []
      order.each { |id| ordered.concat(by_id.delete(id) || []) }
      entries.each { |entry| ordered << entry unless ordered.any? { |seen| seen.entity.equal?(entry.entity) } }
      ordered
    end

    # Top-down recursive Make Unique over nested Groups inside `group`. ComponentInstances stay untouched.
    # Plain Groups inside a Zone or marked Shading container stay unique even on an excluded tag.
    # Invalidates cached holder identities on entry (a freshly copied root already has new child instances)
    # and after each `make_unique`; unexcluded children still return in O(1) without rebuilding holder sets.
    def make_unique_deep(group)
      model = group.respond_to?(:model) ? group.model : nil
      ExcludedTags.invalidate_holders(model)
      made = 0
      if shared?(group)
        group.make_unique
        ExcludedTags.invalidate_holders(model)
        made += 1
      end
      root_inside = ExcludedTags.protected_container?(group)
      queue = group.entities.to_a.grep(Sketchup::Group).map { |child| [child, root_inside] }
      until queue.empty?
        child, inside_record = queue.shift
        next if passed_by?(child, :inside_record => inside_record)

        if shared?(child)
          child.make_unique
          ExcludedTags.invalidate_holders(model)
          made += 1
        end
        child_inside = inside_record || ExcludedTags.protected_container?(child)
        child.entities.to_a.grep(Sketchup::Group).each { |sub| queue << [sub, child_inside] }
      end
      made
    end

    def copy_dictionaries(source, target, skip: [])
      Array(source.attribute_dictionaries).each do |dictionary|
        name = dictionary.name
        next if name.start_with?("SU_") || skip.include?(name)

        dictionary.each { |key, value| target.set_attribute(name, key, DeepCopy.call(value)) }
      end
      Records::RecordFree.record_changed(target)
    end

    def set_untagged(model, entity)
      return unless model.respond_to?(:layers) && model.layers && entity.respond_to?(:layer=)

      untagged = model.layers[0]
      entity.layer = untagged if untagged
    end

    # The active writable Building Group matching `version_id` and `version_path`, or a descriptive refusal.
    def find_writable_entry!(model, version_id, version_path)
      entry = index(model).find { |row| row.id == version_id && row.path == version_path }
      raise CodedError.new("target.changed", "Building Version #{version_id} changed before apply.") unless entry
      unless entry.group?
        raise CodedError.new("target.wrong_kind", "Building Version #{version_id} is not an editable Group.")
      end
      if entry.locked_flag? || entry.locked_above || (entry.entity.respond_to?(:locked?) && entry.entity.locked?)
        raise CodedError.new("target.locked", "Building Version \"#{entry.name}\" is locked.")
      end
      if entry.shared_above || shared?(entry.entity)
        raise CodedError.new("target.shared_definition",
                             "Building Version \"#{entry.name}\" shares its definition; make it unique first.")
      end

      entry
    end

    # Whether any Group or ComponentInstance in or nested inside `entities` carries a Building Version mark.
    def contains_version_entity?(entities)
      queue = Array(entities).dup
      until queue.empty?
        entity = queue.shift
        return true if version_entity?(entity)
        next if ExcludedTags.passed_by?(entity.respond_to?(:model) ? entity.model : nil, entity)

        contents = OccurrencePath.contents(entity)
        queue.concat(contents.to_a) if contents
      end
      false
    end

    # Moves every `:version`-home catalog kind dictionary currently sitting on `model` onto `target_group`.
    def migrate_model_version_records(model, target_group, catalog)
      catalog.kinds.each do |kind|
        next unless kind.home == :version

        dict_name = kind.store.dictionary
        source_dict = model.attribute_dictionary(dict_name)
        next unless source_dict

        keys = []
        source_dict.each do |key, value|
          target_group.set_attribute(dict_name, key, DeepCopy.call(value))
          keys << key
        end
        keys.each { |key| source_dict.delete_key(key) }
      end
    end

    # Re-places `source_group` into `target_group` keeping records and interior persistent ids (measured in
    # context/SKETCHUP_HOST_BEHAVIOR.md, "Re-placing a Group's definition": place -> copy dicts -> erase -> name).
    def adopt_group(target_group, target_transform, source_group, source_world_transform)
      re_place_group(target_group.entities, target_transform, source_group, source_world_transform)
    end

    def re_place_group(target_entities, target_transform, source_group, source_world_transform)
      local = target_transform.inverse * source_world_transform
      placed = target_entities.add_instance(source_group.definition, local)
      copy_dictionaries(source_group, placed)
      placed.layer = source_group.layer if source_group.respond_to?(:layer) && placed.respond_to?(:layer=)
      placed.hidden = source_group.hidden? if source_group.respond_to?(:hidden?) && placed.respond_to?(:hidden=)
      name = source_group.respond_to?(:name) ? source_group.name.to_s : ""
      erase_entity(source_group)
      placed.name = name if placed.respond_to?(:name=) && !name.empty?
      placed
    end

    def apply_visibility(model, active_entry, entries = index(model))
      entries.each do |entry|
        next unless entry.group?

        entity = entry.entity
        if active_entry && entity.equal?(active_entry.entity)
          entity.hidden = false if entity.respond_to?(:hidden=)
          entity.locked = (entry.locked_flag? == true) if entity.respond_to?(:locked=)
        else
          entity.hidden = true if entity.respond_to?(:hidden=)
          entity.locked = true if entity.respond_to?(:locked=)
        end
      end
    end

    def visibility_agrees?(model)
      model_state = begin
        state(model)
      rescue CodedError
        nil
      end
      return true unless model_state

      entries = index(model)
      active_id = model_state["active_id"]
      entries.all? do |entry|
        next true unless entry.group?

        entity = entry.entity
        if active_id && entry.id == active_id
          !entry.hidden && entity.locked? == (entry.locked_flag? == true)
        else
          entity.hidden? && entity.locked?
        end
      end
    end

    def hidden_agrees?(model, active_entry = nil, entries = nil)
      model_state = begin
        state(model)
      rescue CodedError
        nil
      end
      return true unless model_state

      entries ||= index(model)
      active_id = model_state["active_id"]
      active_entry ||= entries.find { |entry| entry.group? && entry.id == active_id } if active_id
      return true unless active_entry

      entries.all? do |entry|
        next true unless entry.group?

        entry.entity.equal?(active_entry.entity) ? !any_entity_hidden?(model, entry.path) : entry.entity.hidden?
      end
    end

    def any_entity_hidden?(model, path)
      Array(OccurrencePath.along(model, path)).any? { |entity| entity.respond_to?(:hidden?) && entity.hidden? }
    end

    def restore_hidden_visibility(model, active_entry, entries = index(model))
      open_entities = Array(model.active_path)
      Array(OccurrencePath.along(model, active_entry.path)).each do |ancestor|
        ancestor.hidden = false if ancestor.respond_to?(:hidden=) && ancestor.hidden?
      end
      entries.each do |entry|
        next unless entry.group?

        entity = entry.entity
        next unless entity.respond_to?(:hidden=) && !entity.equal?(active_entry.entity)
        next if open_entities.any? { |open| open.equal?(entity) }

        entity.hidden = true
      end
    end

    def erase_group(entity)
      erase_entity(entity)
    end

    # Walks Model root outside every Building Group for adoptable Zones/Spaces/line groups (and plain Groups
    # wrapping only adoptable geometry without loose Shading), returning `OutsideEntry` values.
    def outside_entries(model)
      found = []
      collect_outside(model.entities, [], Geom::Transformation.new, found, :locked => false, :shared => false,
                                                                           :free => Records::RecordFree.for(model))
      found
    end

    def check_outside_entries!(entries)
      if entries.any?(&:component_wrapped)
        raise CodedError.new("target.wrong_kind",
                             "An outside Zone or building group sits inside a component; " \
                             "explode that component before adopting it.")
      end
      raise CodedError.new("target.locked",
                           "Unlock outside Groups and Zones before adopting them.") if entries.any?(&:locked)
      return unless entries.any?(&:shared)

      raise CodedError.new("target.shared_definition",
                           "An outside Group or its wrapper shares its definition; " \
                           "make it unique before adopting it.")
    end

    def outside_groups(model)
      outside_entries(model).map { |entry| [entry.entity, entry.transform] }
    end

    # Counts Zones outside every Building Group, including Zones inside plain Groups.
    def outside_count(model)
      count_outside_zones(model.entities, Records::RecordFree.for(model))
    end

    def collect_outside(entities, path, transform, found, locked:, shared:, free:)
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        next if VERSION_STORE.marks?(entity) || free.skip?(entity)

        world = transform * entity.transformation
        current_path = path + [entity.persistent_id]
        step_locked = locked || (entity.respond_to?(:locked?) && entity.locked?)
        if entity.is_a?(Sketchup::ComponentInstance)
          collect_outside_component(entity, current_path, world, step_locked, found)
        else
          step_shared = shared || shared?(entity)
          collect_outside_group(entity, current_path, world, step_locked, step_shared, found, free)
        end
      end
    end
    private_class_method :collect_outside

    def collect_outside_component(entity, current_path, world, step_locked, found)
      return if entity.definition.behavior.cuts_opening?
      return unless contains_adoptable_group?(entity)

      found << OutsideEntry.new(:entity => entity, :path => current_path.freeze, :transform => world,
                                :locked => step_locked, :shared => true, :component_wrapped => true)
    end
    private_class_method :collect_outside_component

    def collect_outside_group(entity, current_path, world, step_locked, step_shared, found, free)
      if Records::EntityStore.stops_version_walk?(entity) || adoptable_wrapper?(entity)
        flags = adoptable_subtree_flags(entity)
        found << OutsideEntry.new(
          :entity => entity, :path => current_path.freeze, :transform => world,
          :locked => step_locked || flags.fetch(:locked), :shared => step_shared || flags.fetch(:shared),
          :component_wrapped => flags.fetch(:component_wrapped)
        )
      else
        collect_outside(entity.entities, current_path, world, found, :locked => step_locked, :shared => step_shared,
                                                                     :free => free)
      end
    end
    private_class_method :collect_outside_group

    def contains_adoptable_group?(root)
      queue = Array(OccurrencePath.contents(root)&.to_a)
      until queue.empty?
        child = queue.shift
        next unless child.is_a?(Sketchup::Group) || child.is_a?(Sketchup::ComponentInstance)
        next if VERSION_STORE.marks?(child) || passed_by?(child)
        next if child.is_a?(Sketchup::ComponentInstance) && child.definition.behavior.cuts_opening?
        return true if child.is_a?(Sketchup::Group) && Records::EntityStore.stops_version_walk?(child)

        contents = OccurrencePath.contents(child)
        queue.concat(contents.to_a) if contents
      end
      false
    end
    private_class_method :contains_adoptable_group?

    def adoptable_subtree_flags(root)
      flags = { :locked => false, :shared => false, :component_wrapped => false }
      queue = root.entities.to_a.map { |child| [child, Records::EntityStore.stops_version_walk?(root)] }
      until queue.empty?
        child, inside_claimed = queue.shift
        next if VERSION_STORE.marks?(child) || passed_by?(child, :inside_record => inside_claimed)
        next if child.is_a?(Sketchup::ComponentInstance) && child.definition.behavior.cuts_opening?

        claimed = child.is_a?(Sketchup::Group) && Records::EntityStore.stops_version_walk?(child)

        if child.is_a?(Sketchup::ComponentInstance) && contains_adoptable_group?(child)
          flags[:component_wrapped] = true
          flags[:shared] = true
        elsif child.is_a?(Sketchup::Group)
          flags[:locked] ||= child.locked? if !inside_claimed && (claimed || contains_adoptable_group?(child))
          flags[:shared] ||= shared?(child) if !inside_claimed && (claimed || contains_adoptable_group?(child))
          child_inside_claimed = inside_claimed || claimed
          child.entities.each { |grandchild| queue << [grandchild, child_inside_claimed] }
        end
      end
      flags
    end
    private_class_method :adoptable_subtree_flags

    def count_outside_zones(entities, free)
      count = 0
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        next if VERSION_STORE.marks?(entity) || free.skip?(entity)
        next if entity.is_a?(Sketchup::ComponentInstance) && entity.definition.behavior.cuts_opening?

        if entity.is_a?(Sketchup::Group) && Records::EntityStore.stops_version_walk?(entity)
          count += 1 if Records::EntityStore.reports_outside_version?(entity)
        else
          contents = OccurrencePath.contents(entity)
          count += count_outside_zones(contents, free) if contents
        end
      end
      count
    end
    private_class_method :count_outside_zones

    def passed_by?(child, inside_record: false)
      ExcludedTags.passed_by?(child.respond_to?(:model) ? child.model : nil, child, :inside_record => inside_record)
    end
    private_class_method :passed_by?

    def adoptable_wrapper?(group)
      return false if Records::EntityStore.envelope_excluded?([group])

      has_adoptable = false
      queue = group.entities.to_a
      until queue.empty?
        child = queue.shift
        # A wrapper holding an underlay is entered instead, so adoption moves its Zones and leaves the drawing.
        return false if VERSION_STORE.marks?(child) || passed_by?(child)
        next if child.is_a?(Sketchup::ComponentInstance) && child.definition.behavior.cuts_opening?

        if child.is_a?(Sketchup::Group) && Records::EntityStore.stops_version_walk?(child)
          has_adoptable = true
        elsif Records::EntityStore.envelope_excluded?([child])
          return false
        elsif (contents = OccurrencePath.contents(child))
          queue.concat(contents.to_a)
        end
      end
      has_adoptable
    end
    private_class_method :adoptable_wrapper?

    def erase_entity(entity)
      parent_entities = entity.parent.entities
      entity.locked = false if entity.respond_to?(:locked=) && entity.locked?
      parent_entities.erase_entities(entity)
    end
    private_class_method :erase_entity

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
