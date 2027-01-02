# frozen_string_literal: true

require_relative "building_versions"
require_relative "occurrence_path"

module PhComposer
  # Which part of a SketchUp Model one read, record operation or export sees:
  # - `active`: the active Building Version (or the whole Model root when the file has no versions yet).
  # - `version`: one named Building Version, for extension/agent reads and exports.
  # - `file`: the whole file, for shared-Type usage checks, Window Type redraws and version management.
  # - `outside`: the root outside every Building Version in a versioned file (reads no building geometry).
  class Scope
    Root = Struct.new(:entities, :path, :transform, :shared, :locked, keyword_init: true)

    attr_reader :model, :kind, :state, :entry

    # Accepts either a Scope (returned as-is) or a Sketchup::Model (coerced to Scope.active).
    def self.coerce(model_or_scope)
      model_or_scope.is_a?(self) ? model_or_scope : active(model_or_scope)
    end

    def self.active(model)
      model_state = BuildingVersions.state(model)
      return new(model, :kind => :active, :state => :root, :versioned => false) if model_state.nil?

      active_id = model_state["active_id"]
      return new(model, :kind => :active, :state => :missing, :versioned => true) if active_id.nil?

      matches = BuildingVersions.index(model).select { |entry| entry.id == active_id }
      if matches.length > 1
        return new(model, :kind => :active, :state => :ambiguous, :versioned => true, :version_id => active_id)
      end
      if matches.empty?
        return new(model, :kind => :active, :state => :missing, :versioned => true, :version_id => active_id)
      end

      for_entry(model, matches.first, :kind => :active)
    rescue CodedError
      new(model, :kind => :active, :state => :unreadable, :versioned => true)
    end

    def self.version(model, version_id)
      matches = BuildingVersions.index(model).select { |entry| entry.id == version_id }
      if matches.empty?
        raise CodedError.new("target.not_found", "There is no Building Version with id #{version_id}.")
      end
      if matches.length > 1
        raise CodedError.new("target.ambiguous", "Building Version #{version_id} occurs more than once.")
      end

      for_entry(model, matches.first, :kind => :version)
    end

    def self.file(model)
      versioned = begin
        !BuildingVersions.state(model).nil?
      rescue CodedError
        true
      end
      new(model, :kind => :file, :state => :file, :versioned => versioned)
    end

    def self.for_entry(model, entry, kind: :version)
      state = case entry.state
              when "group" then :group
              when "component" then :component
              else :unreadable
              end
      new(model, :kind => kind, :state => state, :entry => entry, :versioned => true,
                 :version_id => entry.id, :version_name => entry.name)
    end

    def self.for_path(model, path)
      model_state = begin
        BuildingVersions.state(model)
      rescue CodedError
        :unreadable
      end
      return new(model, :kind => :active, :state => :root, :versioned => false) if model_state.nil?

      entry = BuildingVersions.entry_for_path(model, path)
      entry ? for_entry(model, entry) : outside(model)
    end

    def self.for_entity(model, entity)
      model_state = begin
        BuildingVersions.state(model)
      rescue CodedError
        :unreadable
      end
      return new(model, :kind => :active, :state => :root, :versioned => false) if model_state.nil?

      entry = BuildingVersions.containing_entry(model, entity)
      entry ? for_entry(model, entry) : outside(model)
    end

    def self.outside(model)
      new(model, :kind => :outside, :state => :outside, :versioned => true)
    end

    # One resolver lambda mapping any root-to-entity path to its owning Scope with a single BuildingVersions walk.
    def self.path_resolver(model)
      model_state = begin
        BuildingVersions.state(model)
      rescue CodedError
        :unreadable
      end
      if model_state.nil?
        root = new(model, :kind => :active, :state => :root, :versioned => false)
        return ->(_path) { root }
      end

      prefixed = BuildingVersions.index(model).map { |entry| [entry.path, for_entry(model, entry)] }
      outside_scope = outside(model)
      lambda do |path|
        return outside_scope unless path.is_a?(Array) && !path.empty?

        match = prefixed.find { |prefix, _scope| prefix.length <= path.length && path[0, prefix.length] == prefix }
        match ? match.last : outside_scope
      end
    end

    # One Scope per version in a versioned Model, or [Scope.active(model)] in an unversioned one.
    def self.all_version_scopes(model)
      model_state = begin
        BuildingVersions.state(model)
      rescue CodedError
        :unreadable
      end
      return [new(model, :kind => :active, :state => :root, :versioned => false)] if model_state.nil?

      BuildingVersions.index(model).map { |entry| for_entry(model, entry) }
    end

    def initialize(model, kind:, state:, versioned:, entry: nil, version_id: nil, version_name: nil,
                   allow_version_lock: false)
      @model = model
      @kind = kind
      @state = state
      @versioned = versioned
      @entry = entry
      @version_id = version_id
      @version_name = version_name
      @allow_version_lock = allow_version_lock == true
      freeze
    end

    def versioned?
      @versioned
    end

    def file?
      @kind == :file
    end

    def readable?
      @state == :root || @state == :group || @state == :component || @state == :file
    end

    def writable?
      @state == :root || (@state == :group && !locked?) || @state == :file
    end

    def locked?
      @state == :group && !@entry.nil? && (@entry.locked_flag? == true || @entry.locked_above == true)
    end

    def allow_version_lock?
      @allow_version_lock
    end

    # Authorizes bypassing a valid, unlocked-above Building Group's own native SketchUp lock only for
    # explicit file-wide `:model`-home Type updates; never for component, unreadable or locked-flagged versions.
    def allowing_version_lock
      return self if @allow_version_lock || !writable_unlocked_version_group?

      self.class.new(@model, :kind => @kind, :state => @state, :versioned => @versioned, :entry => @entry,
                             :version_id => @version_id, :version_name => @version_name, :allow_version_lock => true)
    end

    def exempt_version_entity?(entity)
      @allow_version_lock && @state == :group && !@entry.nil? && entity.equal?(@entry.entity)
    end

    def group
      @entry&.group? ? @entry.entity : nil
    end

    def version_id
      @version_id || @entry&.id
    end

    def version_name
      @version_name || @entry&.name
    end

    # The SketchUp object holding records of `kind` when reading, or nil when no Building Group is active.
    def read_holder_for(record_kind)
      return @model if record_kind.home == :model
      return @model unless @versioned
      raise InternalError, "File scope cannot resolve a single version's record holder." if file?

      case @state
      when :root then @model
      when :group, :component then @entry.entity
      else nil
      end
    end

    # The SketchUp object holding records of `kind` when writing, refusing read-only or missing states.
    def write_holder_for(record_kind)
      return @model if record_kind.home == :model
      raise InternalError, "File scope cannot write a version-owned record kind." if file?

      require_writable!
      @state == :root ? @model : @entry.entity
    end

    def require_writable!
      raise InternalError, "File scope cannot write a single Building Version." if file?
      return self if @state == :root || (@state == :group && !locked?)

      refuse_unwritable!
    end

    # Refuses explicit-path building mutations that land outside the active writable Building Version.
    def check_building_path!(path)
      require_writable!
      return self unless @versioned

      prefix = @entry.path
      return self if path.is_a?(Array) && path.length > prefix.length && path[0, prefix.length] == prefix

      raise CodedError.new("target.not_found", "That occurrence is not in the active Building Version.")
    end

    # Whether a resolved root-to-entity chain stays inside this Scope without crossing another version boundary.
    def contains_entities?(entities)
      return false unless entities.is_a?(Array) && !entities.empty?
      return true if file?
      return entities.none? { |entity| BuildingVersions.version_entity?(entity) } unless @versioned
      return false unless (@state == :group || @state == :component) && @entry

      prefix = @entry.path
      entities.length > prefix.length &&
        entities[0, prefix.length].map(&:persistent_id) == prefix &&
        entities[prefix.length - 1].equal?(@entry.entity) &&
        entities.none? { |entity| !entity.equal?(@entry.entity) && BuildingVersions.version_entity?(entity) }
    end

    def check_building_entities!(entities, mutable: false)
      require_writable! if mutable
      return self if contains_entities?(entities)

      raise CodedError.new("target.not_found", "That occurrence is not in the active Building Version.")
    end

    # Why a resolved entity chain refuses a site-wide operation such as Shading as `[code, message]`,
    # or nil when permitted (site-root outside every version or inside this valid Building Group).
    def site_path_refusal(entities)
      marked = entities.select { |entity| BuildingVersions.version_entity?(entity) }
      return nil if marked.empty?

      if marked.length > 1
        extra = marked.find { |entity| !(@state == :group && @entry && entity.equal?(@entry.entity)) }
        return version_entity_refusal(extra) || ["target.not_found", "That entity belongs to another Building Version."]
      end

      version_entity = marked.first
      if @state == :group && @entry && version_entity.equal?(@entry.entity)
        return locked? ? locked_refusal_pair : nil
      end

      version_entity_refusal(version_entity) ||
        (file? ? nil : active_scope_site_refusal) ||
        ["target.not_found", "That entity belongs to an inactive Building Version."]
    end

    # Validates a resolved entity chain for site-wide operations such as Shading, raising on any refusal.
    def check_site_path!(entities)
      refusal = site_path_refusal(entities)
      return self unless refusal

      raise CodedError.new(refusal.first, "#{refusal.last} Nothing was written.")
    end

    # The container roots building-scoped geometry walks start from, keeping root-to-leaf paths intact.
    def building_roots
      case @state
      when :root, :file
        [Root.new(:entities => @model.entities, :path => [], :transform => Geom::Transformation.new,
                  :shared => false, :locked => false)]
      when :group, :component
        own_locked = @entry.entity.respond_to?(:locked?) && @entry.entity.locked? && !@allow_version_lock
        locked = @entry.locked_above || (@entry.locked_flag? == true) || own_locked
        [Root.new(:entities => OccurrencePath.contents(@entry.entity), :path => @entry.path.dup,
                  :transform => @entry.transform,
                  :shared => @entry.shared_above || @entry.component? || OccurrencePath.shared?(@entry.entity),
                  :locked => locked)]
      else
        []
      end
    end

    # The Model root for site-wide walks such as Shading.
    def site_root
      [Root.new(:entities => @model.entities, :path => [], :transform => Geom::Transformation.new,
                :shared => false, :locked => false)]
    end

    # Whether a site-wide walk starting at the Model root should descend into `entity`. None enters a container
    # every walk passes by (Records::EntityStore.skips_walk?) or, outside Zones and marked Shading containers
    # (`inside_record`), one on an excluded SketchUp tag holding no record.
    def enter_site_container?(entity, inside_record: false)
      return false if ExcludedTags.passed_by?(@model, entity, :inside_record => inside_record)
      return true if !@versioned || file?
      return !@entry.nil? && entity.equal?(@entry.entity) if BuildingVersions.version_entity?(entity)

      true
    end

    # Whether a walk that reads only records passes `container` by: it holds none at any depth
    # (Records::RecordFree). A walk that reads geometry without a record must not ask below a container that
    # carries one, as the export snapshot does not.
    def record_free?(container)
      Records::RecordFree.for(@model).skip?(container)
    end

    # Whether an export walk still outside the scoped Building Group should skip `entity` and its subtree.
    def skip_outside_version?(entity)
      return true if ExcludedTags.passed_by?(@model, entity)
      return false if !@versioned || file?
      return false if @entry && entity.equal?(@entry.entity)

      BuildingVersions.version_entity?(entity) || Records::EntityStore.stops_version_walk?(entity)
    end

    def same_version?(other)
      return false unless other.is_a?(Scope) && @model.equal?(other.model) && @state == other.state

      @entry.nil? ? other.entry.nil? : (!other.entry.nil? && @entry.entity.equal?(other.entry.entity))
    end

    def cache_key
      [@kind, @state, version_id, @entry&.entity&.persistent_id, @allow_version_lock]
    end

    def ==(other)
      other.is_a?(Scope) && @model.equal?(other.model) && cache_key == other.cache_key
    end
    alias eql? ==

    def hash
      [@model.object_id, cache_key].hash
    end

    private

    def writable_unlocked_version_group?
      @state == :group && !@entry.nil? && !@entry.locked_above && !@entry.locked_flag?
    end

    def version_entity_refusal(entity)
      case BuildingVersions.entry_state(entity)
      when "component"
        ["target.wrong_kind", "That Building Version is a component and is read-only."]
      when "unreadable"
        ["record.unreadable", "That Building Version record cannot be read."]
      end
    end

    def active_scope_site_refusal
      return nil if @state == :root || (@state == :group && !locked?)

      unwritable_pair
    end

    def locked_refusal_pair
      if @entry&.locked_above && !@entry.locked_flag?
        return ["target.locked",
                "Building Version \"#{version_name}\" is inside a locked Group. Unlock that Group before editing it."]
      end

      ["target.locked",
       "Building Version \"#{version_name}\" is locked. Unlock it in Manage versions before editing it."]
    end

    def unwritable_pair
      return locked_refusal_pair if locked?

      case @state
      when :component
        label = version_name ? "\"#{version_name}\"" : version_id
        ["target.wrong_kind", "Building Version #{label} is a component and is read-only."]
      when :unreadable
        ["record.unreadable", "The active Building Version record cannot be read."]
      when :ambiguous
        ["target.ambiguous", "Building Version #{version_id} occurs more than once."]
      else
        ["target.not_found", "No Building Version is active. Take Undo or Rebuild, or pick another version."]
      end
    end

    def refuse_unwritable!
      code, message = unwritable_pair
      raise CodedError.new(code, "#{message} Nothing was written.")
    end
  end
end
