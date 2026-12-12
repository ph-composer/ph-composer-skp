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

    def writable?
      @state == :root || @state == :group || @state == :file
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
      return self if @state == :root || @state == :group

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

    # Validates a resolved entity chain for site-wide operations such as Shading: allows shared site-root
    # entities outside every version or entities inside this writable version, while refusing inactive,
    # component or unreadable versions.
    def check_site_path!(entities)
      version_entity = entities.find { |entity| BuildingVersions.version_entity?(entity) }
      return self unless version_entity
      if version_entity.is_a?(Sketchup::ComponentInstance)
        raise CodedError.new("target.wrong_kind",
                             "That Building Version is a component and is read-only. Nothing was written.")
      end

      entry = BuildingVersions.index(@model).find { |item| item.entity.equal?(version_entity) }
      if entry.nil? || entry.unreadable?
        raise CodedError.new("record.unreadable",
                             "That Building Version record cannot be read. Nothing was written.")
      end
      return self if @state == :group && @entry && version_entity.equal?(@entry.entity)

      refuse_unwritable! unless @state == :root || @state == :group || @state == :file
      raise CodedError.new("target.not_found", "That entity belongs to an inactive Building Version.")
    end

    # The container roots building-scoped geometry walks start from, keeping root-to-leaf paths intact.
    def building_roots
      case @state
      when :root, :file
        [Root.new(:entities => @model.entities, :path => [], :transform => Geom::Transformation.new,
                  :shared => false, :locked => false)]
      when :group, :component
        locked = @entry.locked_above || (@entry.locked_flag? == true)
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

    # Whether a site-wide walk starting at the Model root should descend into `entity`.
    def enter_site_container?(entity)
      return true if !@versioned || file?
      return !@entry.nil? && entity.equal?(@entry.entity) if BuildingVersions.version_entity?(entity)

      true
    end

    # Whether an export walk still outside the scoped Building Group should skip `entity` and its subtree.
    def skip_outside_version?(entity)
      return false if !@versioned || file?
      return false if @entry && entity.equal?(@entry.entity)

      BuildingVersions.version_entity?(entity) || Records::EntityStore.stops_version_walk?(entity)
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

    def refuse_unwritable!
      case @state
      when :component
        label = version_name ? "\"#{version_name}\"" : version_id
        raise CodedError.new("target.wrong_kind",
                             "Building Version #{label} is a component and is read-only. Nothing was written.")
      when :unreadable
        raise CodedError.new("record.unreadable",
                             "The active Building Version record cannot be read. Nothing was written.")
      when :ambiguous
        raise CodedError.new("target.ambiguous",
                             "Building Version #{version_id} occurs more than once. Nothing was written.")
      else
        raise CodedError.new("target.not_found", "No Building Version is active. Nothing was written.")
      end
    end
  end
end
