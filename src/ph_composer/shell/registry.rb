# frozen_string_literal: true
# rbs_inline: enabled

require "digest"

module PhComposer
  # Every capability the extension offers, registered through one explicit entrypoint
  # (context/CONTRACTS.md, "Registration"). A feature is a module with `install(registry)`; the
  # composition root lists the features and calls `Registry.install`. Built-in and outside features
  # use the same calls.
  #
  #   def self.install(registry)
  #     feature = registry.feature("example.foundation", contract_version: 1)
  #     feature.record_kind(PART)
  #     feature.action("example.foundation.update_parts", description: "...", params: {...}, ...) { ... }
  #   end
  #
  # `install` only declares. Nothing is available, and no observer is attached, until the whole batch
  # validates; one problem refuses the batch and publishes nothing.
  class Registry
    ID_PATTERN = /\A[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+\z/.freeze #: Regexp
    # The longest identifier registration admits, in bytes, which are also characters: every identifier is
    # ASCII. A feature id, declared name, wire kind or code longer than this is refused, so the largest
    # discover row and its page fit one agent reply (context/AGENT_INTERFACE.md, "Discover before acting").
    ID_MAX_BYTES = 1024 #: Integer

    # Every table Registry publishes into, shared by initialize, snapshot and restore so a new
    # contribution table cannot be missed on test reset.
    HASH_TABLES = %i[
      @features @queries @actions @view_commands @setup_commands @file_exports @record_kinds @reference_targets
      @extensions @snapshot_sections @export_contributors @reference_retargeters @transition_contributors
      @proposal_participants @library_providers @library_kinds @library_file_formats @colour_modes @colour_readouts
      @menu_items @toolbar_items @codes @owners
    ].freeze #: Array[Symbol]
    ARRAY_TABLES = %i[@subscriptions @installed_batches @dictionaries].freeze #: Array[Symbol]
    Snapshot = Data.define(
      :hashes, #: Hash[Symbol, Hash[untyped, untyped]]
      :arrays, #: Hash[Symbol, Array[untyped]]
      :toolbar_items #: Array[untyped]
    )

    attr_reader :features #: Hash[String, untyped]
    attr_reader :queries #: Hash[String, untyped]
    attr_reader :actions #: Hash[String, untyped]
    attr_reader :view_commands #: Hash[String, untyped]
    attr_reader :setup_commands #: Hash[String, untyped]
    attr_reader :file_exports #: Hash[String, untyped]
    attr_reader :record_kinds #: Hash[String, Records::RecordKind]
    attr_reader :reference_targets #: Hash[String, Records::ReferenceTarget]
    attr_reader :extensions #: Hash[String, Records::Extension]
    attr_reader :snapshot_sections #: Hash[String, untyped]

    # Compatibility names are discoverable and queryable, but the panel sends each inventory once.
    # @rbs () -> Array[untyped]
    def panel_sections
      snapshot_sections.values.reject(&:alias_of)
    end

    attr_reader :export_contributors #: Hash[String, untyped]
    attr_reader :reference_retargeters #: Hash[String, untyped]
    attr_reader :transition_contributors #: Hash[String, untyped]
    attr_reader :proposal_participants #: Hash[String, untyped]
    attr_reader :library_providers #: Hash[String, untyped]
    attr_reader :library_kinds #: Hash[String, untyped]
    attr_reader :library_file_formats #: Hash[String, untyped]
    attr_reader :colour_modes #: Hash[String, untyped]
    attr_reader :colour_readouts #: Hash[String, untyped]
    attr_reader :menu_items #: Hash[String, untyped]
    attr_reader :toolbar_items #: Hash[String, untyped]
    attr_reader :codes #: Hash[String, untyped]
    attr_reader :subscriptions #: Array[untyped]
    # Each batch `Registry.install` published, in order, so a new composition can install again what
    # another extension added (extension.rb, `compose`).
    attr_reader :installed_batches #: Array[Array[untyped]]

    # @rbs!
    #   @unsubscribers: Array[Proc]
    #   @owners: Hash[String, String]
    #   @features: Hash[String, untyped]
    #   @queries: Hash[String, untyped]
    #   @actions: Hash[String, untyped]
    #   @view_commands: Hash[String, untyped]
    #   @setup_commands: Hash[String, untyped]
    #   @file_exports: Hash[String, untyped]
    #   @record_kinds: Hash[String, Records::RecordKind]
    #   @reference_targets: Hash[String, Records::ReferenceTarget]
    #   @extensions: Hash[String, Records::Extension]
    #   @snapshot_sections: Hash[String, untyped]
    #   @export_contributors: Hash[String, untyped]
    #   @reference_retargeters: Hash[String, untyped]
    #   @transition_contributors: Hash[String, untyped]
    #   @proposal_participants: Hash[String, untyped]
    #   @library_providers: Hash[String, untyped]
    #   @library_kinds: Hash[String, untyped]
    #   @library_file_formats: Hash[String, untyped]
    #   @colour_modes: Hash[String, untyped]
    #   @colour_readouts: Hash[String, untyped]
    #   @menu_items: Hash[String, untyped]
    #   @toolbar_items: Hash[String, untyped]
    #   @codes: Hash[String, untyped]
    #   @subscriptions: Array[untyped]
    #   @installed_batches: Array[Array[untyped]]
    #   @dictionaries: Array[String]

    class << self
      # @rbs @current: Registry?

      # @rbs @installing: bool?

      # @rbs () -> Registry
      def current
        @current ||= new
      end

      # Validates the features' declarations together with everything already published, then
      # publishes them, or raises RegistrationError and publishes nothing. An install started from
      # inside another (an `install` or a store that installs while it is read) is refused.
      #
      # @rbs (Array[untyped] features) -> Array[Array[untyped]]
      def install(features)
        raise InternalError, "Registry.install was called while another install was running." if @installing

        begin
          @installing = true
          staged = current.stage(features)
          diagnostics = staged.diagnostics
          raise RegistrationError, diagnostics unless diagnostics.empty?

          current.publish(staged)
          batches = (current.installed_batches << features.dup.freeze)
          if defined?(Commands)
            Commands.append_toolbar_items(staged.declared_toolbar_items)
            Commands.append_colour_by(staged.declared_colour_modes, staged.declared_colour_readouts)
            Commands.append_extensions_items(staged.declared_menu_items)
          end
          ColourBy.start_readouts(staged.declared_colour_readouts) if defined?(ColourBy)
          batches
        ensure
          @installing = false
        end
      end

      # @rbs (String feature_id) -> bool
      def installed?(feature_id)
        current.features.key?(feature_id)
      end

      # @rbs () -> Registry
      def reset
        raise InternalError, "Registry.reset was called while an install was running." if @installing

        current.unsubscribe_all
        @current = new
      end

      # @rbs () -> Snapshot
      def snapshot
        current.snapshot
      end

      # Replaces the live registry with a fresh copy of a frozen snapshot, re-registering its
      # admitted dictionaries and host-event subscriptions without re-validating every declaration.
      #
      # @rbs (Snapshot snapshot) -> Registry
      def restore(snapshot)
        raise InternalError, "Registry.restore was called while an install was running." if @installing
        raise ArgumentError, "Expected a Registry::Snapshot, got #{snapshot.class}." unless snapshot.is_a?(Snapshot)

        snapshot.arrays.fetch(:@dictionaries).each { |name| Dictionaries.register(name) }
        current.unsubscribe_all
        @current = new.restore_from(snapshot)
        Commands.append_toolbar_items(snapshot.toolbar_items) if defined?(Commands) && !snapshot.toolbar_items.empty?
        @current || raise(InternalError, "Registry.restore cleared @current.")
      end
    end

    # @rbs () -> void
    def initialize
      HASH_TABLES.each do |name|
        empty_hash = {} #: Hash[untyped, untyped]
        instance_variable_set(name, empty_hash)
      end
      ARRAY_TABLES.each do |name|
        empty_array = [] #: Array[untyped]
        instance_variable_set(name, empty_array)
      end
      @unsubscribers = []
    end

    # @rbs () -> Snapshot
    def snapshot
      hashes = {} #: Hash[Symbol, Hash[untyped, untyped]]
      HASH_TABLES.each { |name| hashes[name] = instance_variable_get(name).dup.freeze }
      arrays = {} #: Hash[Symbol, Array[untyped]]
      ARRAY_TABLES.each { |name| arrays[name] = instance_variable_get(name).dup.freeze }
      Snapshot.new(:hashes => hashes.freeze, :arrays => arrays.freeze, :toolbar_items => @toolbar_items.values.freeze)
    end

    # @rbs (Snapshot snapshot) -> self
    def restore_from(snapshot)
      snapshot.hashes.each { |name, map| instance_variable_set(name, map.dup) }
      snapshot.arrays.each { |name, list| instance_variable_set(name, list.dup) }
      @subscriptions.each do |subscription|
        @unsubscribers << Sessions.on_host_event(subscription.kind, &subscription.handler)
      end
      self
    end

    # @rbs () -> Records::Catalog
    def catalog
      Records::Catalog.new(:kinds => record_kinds.values, :extensions => extensions.values,
                           :reference_targets => reference_targets.values)
    end

    # The feature, query, action, record kind, extension or snapshot section that owns `name`.
    #
    # @rbs (String name) -> String?
    def owner_of(name)
      @owners[name]
    end

    # Runs each feature's `install` against a staging area and returns it with its diagnostics.
    #
    # @rbs (Array[untyped] features) -> Staging
    def stage(features)
      staging = Staging.new(self)
      features.each do |feature|
        feature.install(staging)
      rescue *CONTRIBUTED_ERRORS => error
        staging.fail(feature.name, "registration.schema_invalid", "#{feature.name} could not install: #{error.message}")
      end
      staging
    end

    # Publishes a validated batch in two steps. `prepare` does everything that could fail and writes
    # nothing live; `commit` then only assigns into the maps and appends, so a batch cannot be left
    # half published. Validation has already admitted each store's dictionary and each subscription's
    # event kind, so neither `Dictionaries.register` nor `Sessions.on_host_event` can refuse here.
    #
    # @rbs (Staging staging) -> self
    def publish(staging)
      commit(staging, prepare(staging))
      self
    end

    # @rbs () -> void
    def unsubscribe_all
      @unsubscribers.each(&:call)
      @unsubscribers = []
    end

    private

    Prepared = Data.define(
      :dictionaries, #: Array[String]
      :owners #: Hash[String, String]
    )

    # The batch's declarations made final, the dictionary name each kind was admitted with, and the
    # owner index, all as the registry's own frozen values.
    #
    # @rbs (Staging staging) -> Prepared
    def prepare(staging)
      staging.declared_structs.each { |declaration| own(declaration) }
      owners = {} #: Hash[String, String]
      staging.owners.each { |name, owner| owners[DeepCopy.frozen(name)] = DeepCopy.frozen(owner) }
      Prepared.new(:dictionaries => staging.declared_record_kinds.map { |kind| admitted_dictionary(staging, kind) },
                   :owners => owners)
    rescue *CONTRIBUTED_ERRORS => error
      raise InternalError, "Registration could not prepare the batch: #{error.class}: #{error.message}"
    end

    # The name validation admitted, so a getter that answers differently later cannot reach publishing.
    # A batch published without validation (a test's direct `publish`) is checked here instead.
    #
    # @rbs (Staging staging, Records::RecordKind kind) -> String
    def admitted_dictionary(staging, kind)
      staging.admitted_dictionaries.fetch(kind) do
        name = kind.store.dictionary
        raise InternalError, "#{kind.id} store dictionary #{name.inspect} is not admitted." \
          unless Dictionaries.valid_name?(name)

        DeepCopy.frozen(name)
      end
    end

    # @rbs (Staging staging, Prepared prepared) -> untyped
    def commit(staging, prepared)
      staging.declared_features.each { |feature| @features[feature.id] = feature }
      publish_each(staging.declared_queries, @queries, :name)
      publish_each(staging.declared_actions, @actions, :name)
      publish_each(staging.declared_view_commands, @view_commands, :name)
      publish_each(staging.declared_setup_commands, @setup_commands, :name)
      publish_each(staging.declared_file_exports, @file_exports, :name)
      publish_each(staging.declared_record_kinds, @record_kinds, :id)
      prepared.dictionaries.each do |name|
        Dictionaries.register(name)
        @dictionaries << name unless @dictionaries.include?(name)
      end
      publish_each(staging.declared_reference_targets, @reference_targets, :id)
      publish_each(staging.declared_extensions, @extensions, :namespace)
      publish_each(staging.declared_snapshot_sections, @snapshot_sections, :name)
      staging.declared_snapshot_sections.each do |section|
        next if section.dependencies

        Diagnostics.log("snapshot_section_dependencies_undeclared",
                        "operation" => diagnostic_section_name(section.name), "severity" => "warning")
      end
      publish_each(staging.declared_export_contributors, @export_contributors, :name)
      publish_each(staging.declared_reference_retargeters, @reference_retargeters, :name)
      publish_each(staging.declared_transition_contributors, @transition_contributors, :name)
      publish_each(staging.declared_proposal_participants, @proposal_participants, :name)
      publish_each(staging.declared_library_providers, @library_providers, :name)
      publish_each(staging.declared_library_kinds, @library_kinds, :name)
      publish_each(staging.declared_library_file_formats, @library_file_formats, :name)
      publish_each(staging.declared_colour_modes, @colour_modes, :name)
      publish_each(staging.declared_colour_readouts, @colour_readouts, :name)
      publish_each(staging.declared_menu_items, @menu_items, :name)
      publish_each(staging.declared_toolbar_items, @toolbar_items, :name)
      publish_each(staging.declared_codes, @codes, :code)
      prepared.owners.each { |name, owner| @owners[name] = owner }
      staging.declared_subscriptions.each do |subscription|
        @subscriptions << subscription
        @unsubscribers << Sessions.on_host_event(subscription.kind, &subscription.handler)
      end
    end

    # @rbs (String name) -> String
    def diagnostic_section_name(name)
      return name if Diagnostics::NAME.match?(name)

      "#{name[0, 79].to_s.delete_suffix('.')}.#{Digest::SHA256.hexdigest(name)[0, 16]}"
    end

    # The value members of each declaration: what validation, discovery and dispatch read. Publishing
    # replaces each with a deep-frozen copy and freezes the declaration, so neither a builder the
    # contributor kept nor anything a reader is handed can change a published declaration. Every other
    # member is behaviour (a handler, validator, factory, projection or callback) and is kept by
    # identity, never copied or frozen. The record classes (core/records) detach their own values when
    # they are built.
    VALUE_MEMBERS = {
      Declarations::Feature => %i[id contract_version requires],
      Declarations::Query => %i[name owner description params result examples refuses participants response
                                while_busy],
      Declarations::Action => %i[name owner description params result examples refuses undo_name side_effects
                                 confirmation participants transitions preconditions user_only],
      Declarations::ViewCommand => %i[name owner description params result examples refuses side_effects
                                      preconditions],
      Declarations::SetupCommand => %i[name owner description params result examples refuses preconditions],
      Declarations::FileExport => %i[name owner description params result examples refuses preconditions],
      Declarations::SnapshotSection => %i[name owner query params dependencies row_field tracked_only alias_of],
      Declarations::ExportContributor => %i[name owner section_version result preflight user_data_keys requires
                                            entity_projections],
      Declarations::ColourMode => %i[name owner label entity_kind group stroke],
      Declarations::ColourReadout => %i[name owner label selection on_by_default record_kinds],
      Declarations::MenuItem => %i[name owner label menu separator_after],
      Declarations::ToolbarItem => %i[name owner label tooltip status_bar_text icon_mac icon_win separator_after
                                      requires_session],
      Declarations::ReferenceRetargeter => %i[name owner target_kind],
      Declarations::TransitionContributor => %i[name owner transition refuses],
      Declarations::ProposalParticipant => %i[name owner description params result examples refuses participants],
      Declarations::LibraryProvider => %i[name owner contract_version kinds lifecycle refuses],
      Declarations::LibraryKind => %i[name owner contract_version record_kind],
      Declarations::LibraryFileFormat => %i[name owner contract_version label],
      Declarations::HostEventSubscription => %i[owner kind],
      Declarations::Code => %i[code owner description]
    }.freeze #: Hash[untyped, Array[Symbol]]
    LIBRARY_ADAPTER_VALUES = %i[wire_kind wire_version fingerprint_version wire_schema mapped_schema
                                fingerprint_fields].freeze #: Array[Symbol]
    LIBRARY_CALLBACK_VALUES = %i[params result refuses examples].freeze #: Array[Symbol]
    LIBRARY_CALLBACKS = %i[local_read create replace assign].freeze #: Array[Symbol]

    # @rbs (untyped declaration) -> untyped
    def own(declaration)
      return declaration if declaration.frozen?

      owned_values(declaration, VALUE_MEMBERS.fetch(declaration.class))
      declaration.approval = owned_approval(declaration.approval) if declaration.respond_to?(:approval=)
      declaration.adapter = owned_adapter(declaration.adapter) if declaration.is_a?(Declarations::LibraryKind)
      declaration.freeze
    end

    # @rbs (untyped struct, Array[Symbol] members) -> untyped
    def owned_values(struct, members)
      members.each { |member| struct[member] = DeepCopy.frozen(struct[member]) unless struct[member].nil? }
      struct
    end

    # @rbs (untyped approval) -> untyped
    def owned_approval(approval)
      approval && owned_values(approval.dup, Declarations::Approval.members).freeze
    end

    # The adapter struct is the contributor's, so it is copied; its methods and callback handlers are
    # behaviour and are kept.
    #
    # @rbs (untyped adapter) -> untyped
    def owned_adapter(adapter)
      return adapter unless adapter.is_a?(Declarations::LibraryAdapter)

      adapter = owned_values(adapter.dup, LIBRARY_ADAPTER_VALUES)
      LIBRARY_CALLBACKS.each do |method|
        callback = adapter[method]
        adapter[method] = owned_values(callback.dup, LIBRARY_CALLBACK_VALUES).freeze if callback
      end
      dependencies = adapter.dependencies
      if dependencies.is_a?(Declarations::LibraryDependencies)
        adapter.dependencies = owned_values(dependencies.dup, [:kinds]).freeze
      end
      adapter.freeze
    end

    # @rbs (Array[untyped] declarations, Hash[String, untyped] target, Symbol key) -> Array[untyped]
    def publish_each(declarations, target, key)
      declarations.each { |declaration| target[declaration.public_send(key)] = declaration }
    end

    # Collects one batch's declarations and checks them against each other and the live registry.
    class Staging
      # @rbs!
      #   @live: Registry
      #   @failures: Array[untyped]

      attr_reader :declared_features #: Array[untyped]
      attr_reader :declared_queries #: Array[untyped]
      attr_reader :declared_actions #: Array[untyped]
      attr_reader :declared_view_commands #: Array[untyped]
      attr_reader :declared_setup_commands #: Array[untyped]
      attr_reader :declared_file_exports #: Array[untyped]
      attr_reader :declared_record_kinds #: Array[Records::RecordKind]
      attr_reader :declared_reference_targets #: Array[Records::ReferenceTarget]
      attr_reader :declared_extensions #: Array[Records::Extension]
      attr_reader :declared_snapshot_sections #: Array[untyped]
      attr_reader :declared_export_contributors #: Array[untyped]
      attr_reader :declared_reference_retargeters #: Array[untyped]
      attr_reader :declared_transition_contributors #: Array[untyped]
      attr_reader :declared_proposal_participants #: Array[untyped]
      attr_reader :declared_library_providers #: Array[untyped]
      attr_reader :declared_library_kinds #: Array[untyped]
      attr_reader :declared_library_file_formats #: Array[untyped]
      attr_reader :declared_colour_modes #: Array[untyped]
      attr_reader :declared_colour_readouts #: Array[untyped]
      attr_reader :declared_menu_items #: Array[untyped]
      attr_reader :declared_toolbar_items #: Array[untyped]
      attr_reader :declared_codes #: Array[untyped]
      attr_reader :declared_subscriptions #: Array[untyped]
      attr_reader :owners #: Hash[String, String]
      attr_reader :named #: Array[[String, String]]
      attr_reader :admitted_dictionaries #: Hash[Records::RecordKind, String]

      # @rbs (Registry live) -> void
      def initialize(live)
        @live = live
        @declared_features = []
        @declared_queries = []
        @declared_actions = []
        @declared_view_commands = []
        @declared_setup_commands = []
        @declared_file_exports = []
        @declared_record_kinds = []
        @declared_reference_targets = []
        @declared_extensions = []
        @declared_snapshot_sections = []
        @declared_export_contributors = []
        @declared_reference_retargeters = []
        @declared_transition_contributors = []
        @declared_proposal_participants = []
        @declared_library_providers = []
        @declared_library_kinds = []
        @declared_library_file_formats = []
        @declared_colour_modes = []
        @declared_colour_readouts = []
        @declared_menu_items = []
        @declared_toolbar_items = []
        @declared_codes = []
        @declared_subscriptions = []
        @owners = {}
        @named = []
        @failures = []
        admitted = {} #: Hash[Records::RecordKind, String]
        @admitted_dictionaries = admitted.compare_by_identity
      end

      # Contribution schemas may reuse a dependency's published record shape during registration.
      # Same-batch declarations take precedence; already installed dependencies remain visible.
      #
      # @rbs (String kind_id) -> Records::Descriptor?
      def record_descriptor(kind_id)
        declared = declared_record_kinds.find { |kind| kind.id == kind_id } ||
                   declared_reference_targets.find { |target| target.id == kind_id }
        declared ? declared.descriptor : @live.catalog.descriptor(kind_id)
      end

      # Declares a feature and returns the scope its other declarations are made through.
      #
      # @rbs (String id, contract_version: Integer, ?requires: Array[String]) -> FeatureScope
      def feature(id, contract_version:, requires: [])
        declaration = Declarations::Feature.new(:id => id, :contract_version => contract_version,
                                                :requires => requires)
        @declared_features << declaration
        FeatureScope.new(self, declaration)
      end

      # The owner of a name declared in this batch, or else already published.
      #
      # @rbs (String name) -> String?
      def owner_of(name)
        owners[name] || @live.owner_of(name)
      end

      # @rbs (String | Symbol owner, String code, String message) -> Array[untyped]
      def fail(owner, code, message)
        @failures << Declarations::Diagnostic.new(:code => code, :owner => owner.to_s, :subject => owner.to_s,
                                                  :message => message)
      end

      # @rbs (Symbol collection, String owner, String name, untyped declaration) -> String
      def add(collection, owner, name, declaration)
        public_send(collection) << declaration
        @named << [owner, name]
        @owners[name] ||= owner
      end

      # @rbs () -> Array[untyped]
      def diagnostics
        Validation.new(@live, self).diagnostics + IdentifierValidation.new(@live, self).diagnostics + @failures
      end

      # Every declaration struct the batch made, which publishing takes ownership of.
      #
      # @rbs () -> Array[untyped]
      def declared_structs
        declared_features + declared_operations + declared_snapshot_sections + declared_export_contributors +
          declared_reference_retargeters + declared_transition_contributors + declared_proposal_participants +
          declared_library_providers + declared_library_kinds + declared_library_file_formats +
          declared_colour_modes + declared_colour_readouts + declared_menu_items +
          declared_toolbar_items + declared_codes + declared_subscriptions
      end

      # Every operation the batch declared, of every kind a client can call.
      #
      # @rbs () -> Array[untyped]
      def declared_operations
        declared_queries + declared_actions + declared_view_commands + declared_setup_commands + declared_file_exports
      end
    end

    # The declarations one feature makes. Every name it declares must sit under the feature's id.
    class FeatureScope
      # @rbs!
      #   @staging: Staging
      #   @feature: untyped

      attr_reader :id #: String

      # @rbs (Staging staging, untyped feature) -> void
      def initialize(staging, feature)
        @staging = staging
        @feature = feature
        @id = feature.id
      end

      # @rbs (Records::RecordKind kind) -> String
      def record_kind(kind)
        @staging.add(:declared_record_kinds, id, kind.id, kind)
      end

      # @rbs (Records::ReferenceTarget target) -> String
      def reference_target(target)
        @staging.add(:declared_reference_targets, id, target.id, target)
      end

      # @rbs (Records::Extension extension) -> String
      def extension(extension)
        @staging.add(:declared_extensions, id, extension.namespace, extension)
      end

      # Every operation names `refuses:`. It defaults to nil only so validation can name each operation
      # that omits it, rather than one Ruby error ending the feature's install.
      #
      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       ?refuses: untyped, ?examples: Array[Hash[String, untyped]], ?participants: Array[String],
      #       ?response: untyped, ?while_busy: bool) ?{ (*untyped) -> untyped } -> String
      def query(name, description:, params:, result:, refuses: nil, examples: [], participants: [], response: nil,
                while_busy: false, &handler)
        declaration = Declarations::Query.new(
          :name => name, :owner => id, :description => description, :params => params, :result => result,
          :examples => examples, :refuses => refuses, :participants => participants, :handler => handler,
          :response => response, :while_busy => while_busy
        )
        @staging.add(:declared_queries, id, name, declaration)
      end

      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       undo_name: String, side_effects: untyped, ?examples: Array[Hash[String, untyped]], ?refuses: untyped,
      #       ?confirmation: String, ?participants: Array[String], ?transitions: Array[String],
      #       ?preconditions: Array[untyped], ?user_only: bool) ?{ (*untyped) -> untyped } -> String
      def action(name, description:, params:, result:, undo_name:, side_effects:, examples: [],
                 refuses: nil, confirmation: "none", participants: [], transitions: [], preconditions: [],
                 user_only: false, &handler)
        declaration = Declarations::Action.new(
          :name => name, :owner => id, :description => description, :params => params, :result => result,
          :examples => examples, :refuses => refuses, :undo_name => undo_name, :side_effects => side_effects,
          :confirmation => confirmation, :participants => participants, :transitions => transitions,
          :handler => handler, :preconditions => preconditions, :user_only => user_only
        )
        @staging.add(:declared_actions, id, name, declaration)
      end

      # One viewport-state command: it changes what the host shows and never the Model, so it takes
      # no `undo_name` and no sequence number. A handler that would write a record wants `action`.
      #
      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       ?refuses: untyped, ?examples: Array[Hash[String, untyped]], ?side_effects: untyped,
      #       ?preconditions: Array[untyped], ?capability: String) ?{ (*untyped) -> untyped } -> String
      def view_command(name, description:, params:, result:, refuses: nil, examples: [], side_effects: nil,
                       preconditions: [], capability: "view", &handler)
        unless CallerRegistry::CAPABILITIES.include?(capability)
          raise ArgumentError, "#{name} names an unknown capability #{capability.inspect}."
        end

        declaration = Declarations::ViewCommand.new(
          :name => name, :owner => id, :description => description, :params => params, :result => result,
          :examples => examples, :refuses => refuses, :handler => handler, :side_effects => side_effects,
          :preconditions => preconditions, :capability => capability
        )
        @staging.add(:declared_view_commands, id, name, declaration)
      end

      # One session- or machine-state command: it never touches the Model, so it takes no `undo_name`
      # and no sequence number, and it changes nothing the viewport shows unless a refresh follows.
      #
      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       ?refuses: untyped, ?examples: Array[Hash[String, untyped]], ?approval: untyped,
      #       ?precondition: untyped, ?preconditions: Array[untyped]) ?{ (*untyped) -> untyped } -> String
      def setup_command(name, description:, params:, result:, refuses: nil, examples: [], approval: nil,
                        precondition: nil, preconditions: [], &handler)
        declaration = Declarations::SetupCommand.new(
          :name => name, :owner => id, :description => description,
          :params => ApprovedLocations.with_param(params, approval), :result => result,
          :examples => examples, :refuses => refuses, :approval => approval, :precondition => precondition,
          :handler => handler, :preconditions => preconditions
        )
        @staging.add(:declared_setup_commands, id, name, declaration)
      end

      # @rbs (String name, query: String, ?params: Hash[String, untyped], ?dependencies: Array[String]?,
      #       ?row_field: String?, ?tracked_only: bool, ?aliases: Array[String]) -> String
      def snapshot_section(name, query:, params: {}, dependencies: nil, row_field: nil, tracked_only: false,
                           aliases: [])
        declaration = Declarations::SnapshotSection.new(:name => name, :owner => id, :query => query, :params => params,
                                                        :dependencies => dependencies, :row_field => row_field,
                                                        :tracked_only => tracked_only)
        @staging.add(:declared_snapshot_sections, id, name, declaration)
        aliases.each do |other|
          copy = declaration.dup
          copy.name = other
          copy.alias_of = name
          @staging.add(:declared_snapshot_sections, id, other, copy)
        end
        name
      end

      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       ?refuses: untyped, ?examples: Array[Hash[String, untyped]], ?approval: untyped,
      #       ?precondition: untyped, ?preconditions: Array[untyped]) ?{ (*untyped) -> untyped } -> String
      def file_export(name, description:, params:, result:, refuses: nil, examples: [], approval: nil,
                      precondition: nil, preconditions: [], &handler)
        declaration = Declarations::FileExport.new(
          :name => name, :owner => id, :description => description,
          :params => ApprovedLocations.with_param(params, approval), :result => result,
          :examples => examples, :refuses => refuses, :approval => approval, :precondition => precondition,
          :handler => handler, :preconditions => preconditions
        )
        @staging.add(:declared_file_exports, id, name, declaration)
      end

      # Adds a section to the export extraction and declares the result fields its translation adds.
      #
      # @rbs (String name, section_version: Integer, ?result: Hash[String, untyped], ?report: untyped,
      #       ?preflight: untyped, ?user_data_keys: Array[String], ?requires: Array[String], ?projection: untyped,
      #       ?entity_projections: Array[untyped]) ?{ (*untyped) -> untyped } -> String
      def export_contributor(name, section_version:, result: {}, report: nil, preflight: nil, user_data_keys: [],
                             requires: [], projection: nil, entity_projections: [], &contract)
        declaration = Declarations::ExportContributor.new(
          :name => name, :owner => id, :section_version => section_version, :contract => contract,
          :result => result, :report => report, :preflight => preflight,
          :user_data_keys => user_data_keys, :requires => requires, :projection => projection,
          :entity_projections => entity_projections
        )
        @staging.add(:declared_export_contributors, id, name, declaration)
      end

      # One Colour-by mode. The projection receives a read request: it reads this feature's entities,
      # and another feature's values only through `read.query` of a declared dependency. `stroke` widens
      # the mode's derived lines.
      #
      # @rbs (String name, label: String, entity_kind: String, colours: untyped, ?sort: untyped,
      #       ?group: untyped, ?stroke: untyped) ?{ (*untyped) -> untyped } -> String
      def colour_mode(name, label:, entity_kind:, colours:, sort: nil, group: nil, stroke: nil, &projection)
        declaration = Declarations::ColourMode.new(
          :name => name, :owner => id, :label => label, :entity_kind => entity_kind, :colours => colours,
          :sort => sort, :group => group, :stroke => stroke, :projection => projection
        )
        @staging.add(:declared_colour_modes, id, name, declaration)
      end

      # One Colour-by readout: a pure projection returning ColourBy::Readout text for the viewport, on or
      # off per Model session and shown with any mode or none. `selection: true` gives the projection
      # `read.selection` and rebuilds it when the selection changes. `on_by_default: true` starts it on in
      # every Model session, those already open included. Only supply record_kinds when every record
      # dependency is known.
      #
      # @rbs (String name, label: String, ?selection: bool, ?on_by_default: bool,
      #       ?record_kinds: Array[String]?) ?{ (*untyped) -> untyped } -> String
      def colour_readout(name, label:, selection: false, on_by_default: false, record_kinds: nil, &projection)
        declaration = Declarations::ColourReadout.new(:name => name, :owner => id, :label => label,
                                                      :selection => selection, :on_by_default => on_by_default,
                                                      :record_kinds => record_kinds, :projection => projection)
        @staging.add(:declared_colour_readouts, id, name, declaration)
      end

      # One native menu item under the named submenu. The handler receives the current ModelSession.
      # `in_setup: true` also lists it in the panel's Setup view, under its submenu name, with `summary`'s
      # line of current state (SetupEntries). Every item is offered on a right-click when `available` allows;
      # `extensions_menu: true` also puts it in the Extensions menu under its submenu, and `:setup` in that
      # menu's Setup submenu. The Extensions menu cannot ask `available`, so it holds what works from there.
      #
      # @rbs (String name, label: String, menu: Symbol | String, ?separator_after: bool, ?state: untyped,
      #       ?available: untyped, ?in_setup: bool, ?summary: untyped, ?extensions_menu: bool)
      #   ?{ (*untyped) -> untyped } -> String
      def menu_item(name, label:, menu:, separator_after: false, state: nil, available: nil, in_setup: false,
                    summary: nil, extensions_menu: false, &handler)
        declaration = Declarations::MenuItem.new(
          :name => name, :owner => id, :label => label, :menu => menu,
          :separator_after => separator_after, :state => state, :available => available, :handler => handler,
          :in_setup => in_setup, :summary => summary, :extensions_menu => extensions_menu
        )
        @staging.add(:declared_menu_items, id, name, declaration)
      end

      # Current context-menu entries supplied when it opens, rather than a catalog snapshot captured
      # at extension install. The provider returns Declarations::MenuEntry values for this session.
      #
      # @rbs (String name, menu: Symbol | String, ?available: untyped) ?{ (*untyped) -> untyped } -> String
      def menu_entries(name, menu:, available: nil, &entries)
        declaration = Declarations::MenuItem.new(:name => name, :owner => id, :menu => menu,
                                                 :available => available, :entries => entries)
        @staging.add(:declared_menu_items, id, name, declaration)
      end

      # One button on the PH-Composer SketchUp toolbar. `icon_mac` (PDF or SVG) and `icon_win` (SVG) are paths
      # to vector icon files. By default the handler receives the current ModelSession.
      #
      # @rbs (String name, label: String, icon_mac: String, icon_win: String, ?tooltip: String?,
      #       ?status_bar_text: String?, ?separator_after: bool, ?requires_session: bool, ?state: untyped)
      #   ?{ (*untyped) -> untyped } -> String
      def toolbar_item(name, label:, icon_mac:, icon_win:, tooltip: nil, status_bar_text: nil,
                       separator_after: false, requires_session: true, state: nil, &handler)
        declaration = Declarations::ToolbarItem.new(
          :name => name, :owner => id, :label => label, :tooltip => tooltip, :status_bar_text => status_bar_text,
          :icon_mac => icon_mac, :icon_win => icon_win, :separator_after => separator_after,
          :requires_session => requires_session, :handler => handler, :state => state
        )
        @staging.add(:declared_toolbar_items, id, name, declaration)
      end

      # @rbs (String name, target_kind: String) ?{ (*untyped) -> untyped } -> String
      def reference_retargeter(name, target_kind:, &handler)
        declaration = Declarations::ReferenceRetargeter.new(:name => name, :owner => id,
                                                            :target_kind => target_kind, :handler => handler)
        @staging.add(:declared_reference_retargeters, id, name, declaration)
      end

      # Runs when the feature that owns `transition` emits it (HandlerRequest#contribute_transition).
      #
      # @rbs (String name, transition: String, ?refuses: Array[String]) ?{ (*untyped) -> untyped } -> String
      def transition_contributor(name, transition:, refuses: [], &handler)
        declaration = Declarations::TransitionContributor.new(:name => name, :owner => id, :transition => transition,
                                                              :refuses => refuses, :handler => handler)
        @staging.add(:declared_transition_contributors, id, name, declaration)
      end

      # A participant is declared as an operation is; `participants` names the ones its handler calls.
      #
      # @rbs (String name, description: String, params: Hash[String, untyped], result: Hash[String, untyped],
      #       ?refuses: untyped, ?examples: Array[Hash[String, untyped]], ?participants: Array[String])
      #   ?{ (*untyped) -> untyped } -> String
      def proposal_participant(name, description:, params:, result:, refuses: nil, examples: [], participants: [],
                               &handler)
        declaration = Declarations::ProposalParticipant.new(
          :name => name, :owner => id, :description => description, :params => params, :result => result,
          :examples => examples, :refuses => refuses, :participants => participants, :handler => handler
        )
        @staging.add(:declared_proposal_participants, id, name, declaration)
      end

      # Version 2 adds `lifecycle:`, `connection:` and `refuses:` (Declarations::LibraryProvider).
      #
      # @rbs (String name, contract_version: Integer, kinds: Array[String], ?lifecycle: untyped,
      #       ?connection: untyped, ?refuses: untyped) ?{ (*untyped) -> untyped } -> String
      def library_provider(name, contract_version:, kinds:, lifecycle: nil, connection: nil, refuses: nil, &factory)
        declaration = Declarations::LibraryProvider.new(:name => name, :owner => id,
                                                        :contract_version => contract_version, :kinds => kinds,
                                                        :factory => factory, :lifecycle => lifecycle,
                                                        :connection => connection, :refuses => refuses)
        @staging.add(:declared_library_providers, id, name, declaration)
      end

      # @rbs (String name, contract_version: Integer, record_kind: String, adapter: untyped) -> String
      def library_kind(name, contract_version:, record_kind:, adapter:)
        declaration = Declarations::LibraryKind.new(:name => name, :owner => id,
                                                    :contract_version => contract_version, :record_kind => record_kind,
                                                    :adapter => adapter)
        @staging.add(:declared_library_kinds, id, name, declaration)
      end

      # A file format the file provider reads besides the library envelope (Declarations::LibraryFileFormat).
      #
      # @rbs (String name, contract_version: Integer, label: String, detect: untyped, read: untyped) -> String
      def library_file_format(name, contract_version:, label:, detect:, read:)
        declaration = Declarations::LibraryFileFormat.new(:name => name, :owner => id,
                                                          :contract_version => contract_version, :label => label,
                                                          :detect => detect, :read => read)
        @staging.add(:declared_library_file_formats, id, name, declaration)
      end

      # Declares one code this feature raises under its own noun, such as `window.unhosted`. Codes are not
      # names under the feature id; one feature owns each noun.
      #
      # @rbs (String code, description: String) -> Array[untyped]
      def code(code, description:)
        @staging.declared_codes << Declarations::Code.new(:code => code, :owner => id, :description => description)
      end

      # Subscribes to a session host event once the batch publishes (session/sessions.rb HOST_EVENTS).
      #
      # @rbs (Symbol kind) ?{ (*untyped) -> void } -> Array[untyped]
      def on_host_event(kind, &handler)
        @staging.declared_subscriptions << Declarations::HostEventSubscription.new(:owner => id, :kind => kind,
                                                                                   :handler => handler)
      end
    end
  end
end
