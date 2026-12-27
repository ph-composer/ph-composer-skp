# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/test_feature"

class RegistryTest < PhComposerTestCase
  Registry = PhComposer::Registry
  OBJECT = { "type" => "object" }.freeze

  # A feature assembled from a block, so each test states only the declarations it is about.
  def feature(name = "Probe", &install)
    Module.new do
      define_singleton_method(:install) { |registry| install.call(registry) }
      define_singleton_method(:name) { name }
    end
  end

  def refused(*features)
    error = assert_raises(PhComposer::RegistrationError) { Registry.install(features) }
    error.diagnostics
  end

  def test_registration_can_reuse_same_batch_or_installed_dependency_record_descriptor
    live = Registry.new
    first = Registry::Staging.new(live)
    scope = first.feature("probe", :contract_version => 1)
    target = PhComposer::Records::ReferenceTarget.new(
      :id => "probe.entity", :label => "Synthetic", :records => ->(_model) { [] }, :validate => ->(_record) { [] },
      :occurrence => { "type" => "object", "properties" => { "path" => { "type" => "array" } } }
    )
    scope.reference_target(target)
    assert_same target.descriptor, first.record_descriptor("probe.entity")
    assert_nil first.record_descriptor("probe.missing")
    live.reference_targets[target.id] = target
    second = Registry::Staging.new(live)
    assert_same target.descriptor, second.record_descriptor("probe.entity")
    assert_empty second.declared_reference_targets
  end

  # Registration checks the schema subset's values, not only its keywords.
  def test_malformed_schema_values_and_inconsistent_required_refuse
    bad = [
      { "type" => "object", "properties" => { "n" => { "type" => "integer", "minimum" => "one" } } },
      { "type" => "object", "properties" => { "n" => { "type" => "array", "minItems" => -1 } } },
      { "type" => "object", "properties" => { "n" => { "type" => "string", "enum" => [] } } },
      { "type" => "object", "additionalProperties" => false, "required" => ["missing"], "properties" => {} },
      { "type" => "object", "properties" => { "n" => { "type" => "number", "minimum" => 5, "maximum" => 1 } } },
      { "type" => "object", "properties" => { "n" => { "type" => "array", "minItems" => 3, "maxItems" => 1 } } },
      { "type" => "object", "properties" => { "n" => { "type" => "string", "enum" => [1] } } }
    ]
    bad.each_with_index do |params, index|
      diagnostics = refused(feature do |registry|
        registry.feature("probe.schema", :contract_version => 1)
                .query("probe.schema.read#{index}", :description => "Probe.", :params => params, :result => OBJECT,
                                                    :examples => [{}], :refuses => []) { {} }
      end)
      assert_equal ["registration.schema_invalid"], diagnostics.map(&:code).uniq, params.inspect
    end
  end

  def test_an_operation_needs_a_description_a_callable_handler_and_valid_examples
    params = { "type" => "object", "additionalProperties" => false, "required" => ["n"],
               "properties" => { "n" => { "type" => "integer" } } }
    cases = {
      "no description" => lambda do |scope|
        scope.query("probe.ops.a", :description => " ", :params => OBJECT, :result => OBJECT, :refuses => []) { {} }
      end,
      "no example" => lambda do |scope|
        scope.query("probe.ops.b", :description => "B.", :params => params, :result => OBJECT, :refuses => []) { {} }
      end,
      "invalid example" => lambda do |scope|
        scope.query("probe.ops.c", :description => "C.", :params => params, :result => OBJECT,
                                   :examples => [{ "n" => "one" }], :refuses => []) { {} }
      end,
      "not callable" => lambda do |scope|
        scope.query("probe.ops.d", :description => "D.", :params => OBJECT, :result => OBJECT, :refuses => []) { {} }
        scope.instance_variable_get(:@staging).declared_queries.last.handler = "not callable"
      end
    }
    cases.each do |label, declare|
      diagnostics = refused(feature { |registry| declare.call(registry.feature("probe.ops", :contract_version => 1)) })
      assert_equal ["registration.schema_invalid"], diagnostics.map(&:code).uniq, label
    end
  end

  def test_participants_and_menu_items_need_callable_handlers
    %i[declared_proposal_participants declared_menu_items].each do |collection|
      diagnostics = refused(feature do |registry|
        scope = registry.feature("probe.calls", :contract_version => 1)
        scope.proposal_participant("probe.calls.participant", **participant_contract) { |*_args| {} }
        scope.menu_item("probe.calls.item", :label => "Item", :menu => "Probe") { |_session| nil }
        scope.instance_variable_get(:@staging).public_send(collection).last.handler = "not callable"
      end)
      assert_equal ["registration.schema_invalid"], diagnostics.map(&:code).uniq, collection.to_s
    end
  end

  def test_an_operation_whose_params_accept_nothing_needs_no_example
    Registry.install([feature do |registry|
      registry.feature("probe.empty", :contract_version => 1)
              .query("probe.empty.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                         :refuses => []) { {} }
    end])

    assert Registry.installed?("probe.empty")
  end

  def test_snapshot_aliases_own_their_names_and_reject_collisions
    source = +"probe.snapshot.section"
    old = +"probe.snapshot.old"
    declare = lambda do |aliases|
      feature do |registry|
        scope = registry.feature("probe.snapshot", :contract_version => 1)
        scope.query("probe.snapshot.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                           :refuses => []) { {} }
        scope.snapshot_section(source, :query => "probe.snapshot.read", :dependencies => [:model], :aliases => aliases)
      end
    end
    refused(declare.call([source]))
    refused(declare.call([old, old]))
    Registry.install([declare.call([old])])
    linked = Registry.current.snapshot_sections.fetch(old)
    source.replace("probe.snapshot.other")
    old.replace("probe.snapshot.changed")
    assert_equal "probe.snapshot.section", linked.alias_of
    assert_equal "probe.snapshot.old", linked.name
    assert_predicate linked.alias_of, :frozen?
  end

  def test_snapshot_dependencies_refuse_bad_declarations_and_preserve_legacy_registration
    declare = lambda do |dependencies, tracked_only = false|
      feature do |registry|
        scope = registry.feature("probe.snapshot", :contract_version => 1)
        scope.query("probe.snapshot.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                           :refuses => []) { {} }
        options = dependencies.nil? ? {} : { :dependencies => dependencies }
        scope.snapshot_section("probe.snapshot.section", :query => "probe.snapshot.read",
                                                         :tracked_only => tracked_only, **options)
        scope.snapshot_section("probe.snapshot.always", :query => "probe.snapshot.read", :dependencies => :always)
      end
    end

    [:selection, [:always], [:camera], %i[model model], ["selection"]].each do |dependencies|
      error = refused(declare.call(dependencies)).first
      assert_equal ["registration.schema_invalid", "probe.snapshot.section"], [error.code, error.subject]
    end
    assert_equal "registration.schema_invalid", refused(declare.call([:model], "true")).first.code
    Registry.install([declare.call(nil)])
    sections = Registry.current.snapshot_sections
    assert_nil sections.fetch("probe.snapshot.section").dependencies
    assert_equal :always, sections.fetch("probe.snapshot.always").dependencies
    warnings = PhComposer::Diagnostics.tail.filter_map do |line|
      record = JSON.parse(line)
      record.fetch("operation") if record.fetch("event") == "snapshot_section_dependencies_undeclared"
    end
    assert_equal ["probe.snapshot.section"], warnings
  end

  def test_a_long_legacy_snapshot_section_logs_a_bounded_name
    name = "probe.snapshot.#{'section' * 20}"
    Registry.install([feature do |registry|
      scope = registry.feature("probe.snapshot", :contract_version => 1)
      scope.query("probe.snapshot.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                         :refuses => []) { {} }
      scope.snapshot_section(name, :query => "probe.snapshot.read")
    end])
    assert_nil Registry.current.snapshot_sections.fetch(name).dependencies
    warning = PhComposer::Diagnostics.tail.map { |line| JSON.parse(line) }.find do |record|
      record["event"] == "snapshot_section_dependencies_undeclared"
    end
    operation = warning.fetch("operation")
    assert_match PhComposer::Diagnostics::NAME, operation
    assert operation.start_with?("probe.snapshot.")
    assert_equal Digest::SHA256.hexdigest(name)[0, 16], operation.split(".").last
  end

  def test_snapshot_row_splices_require_a_declared_top_level_result_array
    declare = lambda do |field|
      feature do |registry|
        scope = registry.feature("probe.rows", :contract_version => 1)
        shape = PhComposer::SchemaShapes.object({ "rows" => PhComposer::SchemaShapes.list({ "type" => "integer" }) })
        scope.query("probe.rows.read", :description => "Read.", :params => OBJECT, :result => shape,
                                       :refuses => []) { { "rows" => [1] } }
        scope.snapshot_section("probe.rows.section", :query => "probe.rows.read", :dependencies => [:model],
                                                     :row_field => field)
      end
    end
    assert_equal "registration.schema_invalid", refused(declare.call("missing")).first.code
    Registry.install([declare.call("rows")])
    assert_equal "rows", Registry.current.snapshot_sections.fetch("probe.rows.section").row_field
  end

  def test_dynamic_context_menu_entries_are_rebuilt_for_current_session
    labels = ["First"]
    called = []
    Registry.install([feature do |registry|
      registry.feature("probe.menu", :contract_version => 1)
              .menu_entries("probe.menu.current", :menu => "Probe") do |read|
        labels.map do |label|
          PhComposer::Declarations::MenuEntry.new(:label => label, :handler => ->(current) { called << current })
        end.tap { assert_same PhComposer::Sessions.current, read.session }
      end
    end])
    refute PhComposer::Commands.install_feature_menus(UI::Menu.new("Global")).key?("Probe")
    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)
    first = menus.fetch("Probe").entries.first
    assert_equal "First", first.first
    first.last.call
    assert_equal [PhComposer::Sessions.current], called
    labels.replace(["Second", "Third"])
    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)
    assert_equal %w[Second Third], menus.fetch("Probe").entries.map(&:first)
    Sketchup.active_model = Sketchup::Model.new
    first.last.call
    assert_equal 1, called.length, "a catalog entry belongs to the session that built it"
  end

  def test_a_context_menu_tests_an_entry_provider_once
    tests = 0
    counted = ->(_read) { (tests += 1).positive? }
    Registry.install([feature do |registry|
      registry.feature("probe.menu", :contract_version => 1)
              .menu_entries("probe.menu.counted", :menu => "Probe", :available => counted) do
        [PhComposer::Declarations::MenuEntry.new(:label => "Counted", :handler => ->(_current) {})]
      end
    end])
    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)
    assert_equal [["Counted", 1]], [[menus.fetch("Probe").entries.first.first, tests]]
  end

  def test_a_raising_menu_test_or_provider_omits_only_its_own_item
    Registry.install([feature do |registry|
      scope = registry.feature("probe.menu", :contract_version => 1)
      scope.menu_item("probe.menu.kept", :label => "Kept", :menu => "Probe") { |_session| nil }
      scope.menu_item("probe.menu.test", :label => "Test", :menu => "Probe",
                                         :available => ->(_read) { raise "broken test" }) { |_session| nil }
      scope.menu_entries("probe.menu.provider", :menu => "Probe") { |_read| raise "broken provider" }
    end])
    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)
    assert_equal ["Kept"], menus.fetch("Probe").entries.map(&:first)
  end

  def test_a_code_is_a_described_noun_condition_and_one_feature_owns_each_noun
    diagnostics = refused(feature do |registry|
      one = registry.feature("probe.one", :contract_version => 1)
      one.code("probe.taken", :description => "First.")
      one.code("Probe", :description => "Not a code.")
      one.code("probe.taken", :description => "Again.")
      one.code("target.mine", :description => "A foundation noun.")
      registry.feature("probe.two", :contract_version => 1).code("probe.other", :description => "Same noun.")
    end)
    assert_equal %w[registration.schema_invalid registration.duplicate_id registration.schema_invalid
                    registration.duplicate_id], diagnostics.map(&:code)
    assert_equal "probe.one", diagnostics.last.dependency
  end

  def test_refuses_names_a_declared_or_foundation_code_once_and_not_a_common_one
    declare = lambda do |refuses|
      feature do |registry|
        scope = registry.feature("probe.refuses", :contract_version => 1)
        scope.code("probe.refused", :description => "A declared refusal.")
        scope.query("probe.refuses.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                          :refuses => refuses) { {} }
      end
    end
    Registry.install([declare.call(%w[probe.refused target.not_found library.row_semantic_invalid])])
    assert_equal %w[probe.refused target.not_found library.row_semantic_invalid],
                 Registry.current.queries.fetch("probe.refuses.read").refuses

    { "an undeclared code" => %w[probe.unheard], "a repeat" => %w[target.not_found target.not_found],
      "a common code" => %w[session.busy], "a dispatch-only code" => %w[access.user_required] }
      .each do |label, refuses|
      Registry.reset
      diagnostics = refused(declare.call(refuses))
      assert_equal ["registration.schema_invalid"], diagnostics.map(&:code), label
      assert_includes diagnostics.first.message, "probe.refuses.read", label
      assert_includes diagnostics.first.message, refuses.first, label
    end
  end

  # A feature's code reaches only operations of that feature or one requiring it.
  def test_refuses_names_another_features_code_only_through_a_requirement
    owner = feature do |registry|
      registry.feature("probe.owner", :contract_version => 1).code("probe.gone", :description => "Gone.")
    end
    reader = lambda do |requires|
      feature do |registry|
        registry.feature("probe.reader", :contract_version => 1, :requires => requires)
                .query("probe.reader.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                            :refuses => %w[probe.gone]) { {} }
      end
    end
    diagnostics = refused(owner, reader.call([]))
    assert_equal ["probe.reader.read refuses lists probe.gone, which belongs to probe.owner; probe.reader must " \
                  "require it."], diagnostics.map(&:message)
    Registry.reset
    Registry.install([owner, reader.call(["probe.owner"])])
    assert_equal %w[probe.gone], Registry.current.queries.fetch("probe.reader.read").refuses
  end

  # Every operation says what it refuses with; `[]` is the explicit "nothing beyond the common sets".
  def test_an_operation_without_refuses_is_refused
    diagnostics = refused(feature do |registry|
      registry.feature("probe.silent", :contract_version => 1)
              .query("probe.silent.read", :description => "Read.", :params => OBJECT, :result => OBJECT) { {} }
    end)
    assert_equal ["probe.silent.read needs refuses, a list of codes."], diagnostics.map(&:message)

    Registry.reset
    diagnostics = refused(feature do |registry|
      scope = registry.feature("probe.silent", :contract_version => 1)
      scope.query("probe.silent.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                       :refuses => []) { {} }
      scope.instance_variable_get(:@staging).declared_queries.last.refuses = nil
    end)
    assert_equal ["probe.silent.read needs refuses, a list of codes."], diagnostics.map(&:message)
  end

  def test_dynamic_context_menu_provider_and_entries_are_validated
    diagnostics = refused(feature do |registry|
      registry.feature("probe.menu", :contract_version => 1).menu_entries("probe.menu.missing", :menu => "Probe")
    end)
    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code)
    Registry.install([feature do |registry|
      registry.feature("probe.menu", :contract_version => 1)
              .menu_entries("probe.menu.invalid", :menu => "Probe") { |_read| ["invalid entry"] }
    end])
    assert_raises(PhComposer::InternalError) do
      PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)
    end
  end

  def test_published_declarations_are_frozen
    Registry.install([feature do |registry|
      registry.feature("probe.frozen", :contract_version => 1)
              .query("probe.frozen.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                          :refuses => []) { {} }
    end])
    query = Registry.current.queries.fetch("probe.frozen.read")

    assert_raises(FrozenError) { query.result = { "type" => "array" } }
    assert_raises(FrozenError) { query.params["type"] = "array" }
    assert_raises(FrozenError) { query.refuses << "target.not_found" }
  end

  def test_reference_target_requires_callable_provider_and_pure_validator
    target = PhComposer::Records::ReferenceTarget.new(:id => "outside.feature.object", :label => "Object",
                                                      :records => nil, :validate => nil)
    diagnostics = refused(feature do |registry|
      registry.feature("outside.feature", :contract_version => 1).reference_target(target)
    end)

    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code)
    refute Registry.installed?("outside.feature")
    refute Registry.current.reference_targets.key?(target.id)
  end

  def test_a_core_reference_to_an_unregistered_kind_refuses_the_target
    target = PhComposer::Records::ReferenceTarget.new(
      :id => "outside.feature.object", :label => "Object", :records => ->(_model) { [] },
      :validate => ->(_record) { [] },
      :references => [PhComposer::Records::Reference.new(:key => "owner_id", :target_kind => "missing.feature.kind",
                                                         :cardinality => "one", :required => false)]
    )
    diagnostics = refused(feature do |registry|
      registry.feature("outside.feature", :contract_version => 1).reference_target(target)
    end)

    assert_equal [["registration.missing_dependency", "missing.feature.kind"]],
                 diagnostics.map { |diagnostic| [diagnostic.code, diagnostic.dependency] }
  end

  def test_unregistered_reference_target_refuses_the_extension_batch
    extension = PhComposer::Records::Extension.new(
      :namespace => "outside.feature.links", :schema_version => 1,
      :references => [{ "path" => "$.entity", "target_kind" => "missing.feature.object", "cardinality" => "one" }]
    )
    diagnostics = refused(feature do |registry|
      registry.feature("outside.feature", :contract_version => 1).extension(extension)
    end)

    assert_equal ["registration.missing_dependency"], diagnostics.map(&:code)
    refute Registry.installed?("outside.feature")
  end

  def test_a_valid_feature_publishes_every_declaration
    Registry.install([TestFeature])

    assert Registry.installed?("test.fixture")
    assert Registry.current.actions.key?("test.fixture.update_parts")
    assert Registry.current.record_kinds.key?("test.fixture.part")
    assert_equal "test.fixture", Registry.current.owner_of("test.fixture.review")
  end

  def test_a_duplicate_name_names_both_owners_and_publishes_nothing_from_the_batch
    diagnostics = refused(
      feature { |r| r.feature("probe.one", :contract_version => 1).query("probe.one.read", **read) { {} } },
      feature { |r| r.feature("probe.two", :contract_version => 1).query("probe.one.read", **read) { {} } }
    )

    codes = diagnostics.map(&:code)
    assert_includes codes, "registration.duplicate_id"
    duplicate = diagnostics.find { |diagnostic| diagnostic.code == "registration.duplicate_id" }
    assert_equal ["probe.two", "probe.one"], [duplicate.owner, duplicate.dependency]
    refute Registry.installed?("probe.one")
    refute Registry.current.queries.key?("probe.one.read")
  end

  def test_a_record_kind_claimed_by_two_features_names_both
    kind = PhComposer::Records::RecordKind.new(:id => "probe.one.kind", :label => "Kind", :schema_version => 1,
                                               :id_prefix => "pok", :fields => [])
    diagnostics = refused(
      feature { |r| r.feature("probe.one", :contract_version => 1).record_kind(kind) },
      feature { |r| r.feature("probe.two", :contract_version => 1).record_kind(kind) }
    )

    duplicate = diagnostics.find { |diagnostic| diagnostic.code == "registration.duplicate_id" }
    assert_equal "probe.one.kind is declared by both probe.one and probe.two.", duplicate.message
  end

  def test_a_refused_kind_does_not_register_its_dictionary
    kind = PhComposer::Records::RecordKind.new(:id => "probe.bad.kind", :label => "Bad", :schema_version => 1,
                                               :id_prefix => "pbk", :fields => [])
    refused(feature { |r| r.feature("probe.bad", :contract_version => 2).record_kind(kind) })

    refute_includes PhComposer::Dictionaries.names, kind.store.dictionary
  end

  def test_a_second_install_of_the_same_feature_is_refused_and_adds_no_observer
    Registry.install([TestFeature, subscriber])
    count = Registry.current.subscriptions.length

    diagnostics = refused(subscriber)

    assert_includes diagnostics.map(&:code), "registration.duplicate_id"
    assert_equal count, Registry.current.subscriptions.length
  end

  def test_a_published_host_event_subscription_receives_session_events
    received = []
    Registry.install([subscriber(received)])

    PhComposer::Sessions.current.host_event(:selection_changed)

    assert_equal [:selection_changed], received
  end

  def test_a_feature_can_publish_a_named_proposal_participant
    handler = ->(_request, _proposal) { {} }
    participant = feature("Participant") do |registry|
      registry.feature("test.participant", :contract_version => 1)
              .proposal_participant("test.participant.retire", **participant_contract, &handler)
    end

    Registry.install([participant])

    declaration = Registry.current.proposal_participants.fetch("test.participant.retire")
    assert_equal "test.participant", declaration.owner
    assert_same handler, declaration.handler
  end

  def test_missing_dependencies_cycles_and_contract_majors_are_diagnosed
    diagnostics = refused(
      feature { |r| r.feature("probe.alpha", :contract_version => 1, :requires => ["probe.beta"]) },
      feature { |r| r.feature("probe.beta", :contract_version => 1, :requires => ["probe.alpha"]) },
      feature { |r| r.feature("probe.gamma", :contract_version => 1, :requires => ["probe.absent"]) },
      feature { |r| r.feature("probe.delta", :contract_version => 2) }
    )

    by_code = diagnostics.group_by(&:code)
    assert_equal ["probe.alpha"], by_code.fetch("registration.cycle").map(&:owner)
    assert_equal ["probe.absent"], by_code.fetch("registration.missing_dependency").map(&:dependency)
    assert_equal ["probe.delta"], by_code.fetch("registration.contract_major").map(&:owner)
  end

  def test_names_must_sit_under_their_feature
    diagnostics = refused(feature { |r|
                            r.feature("probe.one", :contract_version => 1).query("other.read", **read) {
                              {}
                            }
                          })

    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code)
  end

  # Every identifier is at most Registry::ID_MAX_BYTES, so a discover row always fits one agent reply.
  def test_an_identifier_at_the_cap_installs_and_one_byte_longer_refuses_the_batch
    cap = Registry::ID_MAX_BYTES
    long_id = "probe.#{'f' * (cap - 6)}"
    name = "probe.one.#{'r' * (cap - 10)}"
    code = "probe_#{'c' * (cap - 14)}.missing"
    Registry.install([feature { |r| r.feature(long_id, :contract_version => 1) },
                      feature do |r|
                        scope = r.feature("probe.one", :contract_version => 1)
                        scope.code(code, :description => "At the cap.")
                        scope.query(name, **read) { {} }
                      end])
    assert_equal [cap, cap, cap], [long_id, name, code].map(&:bytesize)
    assert Registry.installed?(long_id)

    Registry.reset
    diagnostics = refused(feature { |r| r.feature("#{long_id}g", :contract_version => 1) },
                          feature do |r|
                            scope = r.feature("probe.two", :contract_version => 1)
                            scope.code("probe_#{'c' * (cap - 13)}.missing", :description => "Over the cap.")
                            scope.query("probe.two.#{'r' * (cap - 9)}", **read) { {} }
                          end)
    assert_equal ["registration.schema_invalid"] * 3, diagnostics.map(&:code)
    assert(diagnostics.all? { |item| item.message.end_with?("#{cap + 1} bytes; an identifier is at most #{cap}.") })
    refute Registry.installed?("probe.two")
  end

  def test_a_part_must_name_an_array_of_objects_with_a_map_under_a_declared_parent
    member = PhComposer::SchemaShapes.object({ "id" => { "type" => "string" },
                                               "user_data" => { "type" => "object" } }, :optional => ["user_data"])
    rows = PhComposer::Records::Field.new(:key => "rows", :schema => { "type" => "array", "items" => member },
                                          :required => true)
    tag = PhComposer::SchemaShapes.object({ "id" => { "type" => "string" } })
    tags = PhComposer::Records::Field.new(:key => "tags", :schema => { "type" => "array", "items" => tag },
                                          :required => true)
    part = ->(path) { PhComposer::Records::Part.new(:label => "Row", :path => path) }
    kind = PhComposer::Records::RecordKind.new(
      :id => "probe.parts.kind", :label => "Kind", :schema_version => 1, :id_prefix => "ppk", :fields => [rows, tags],
      :parts => [part.call("rows"), part.call("rows[].cells[]"), part.call("missing[]"), part.call("tags[]")]
    )
    diagnostics = refused(feature { |r| r.feature("probe.parts", :contract_version => 1).record_kind(kind) })

    messages = diagnostics.map(&:message)
    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code).uniq
    assert_equal ["probe.parts.kind: part path must be dotted array fields, each ending in [].",
                  "probe.parts.kind: part rows[].cells[] needs its parent rows[] declared as a part.",
                  "probe.parts.kind: part missing[] must name an array of objects in the values schema.",
                  "probe.parts.kind: part tags[] members must declare id and user_data."], messages
    refute Registry.installed?("probe.parts")
  end

  # A part needs a required string id to be addressable and an optional object map to be writable.
  def test_a_part_must_require_a_string_id_and_take_an_optional_object_map
    shapes = {
      "wrong_types" => PhComposer::SchemaShapes.object({ "id" => { "type" => "integer" },
                                                         "user_data" => { "type" => "string" } },
                                                       :optional => ["user_data"]),
      "optional_id" => PhComposer::SchemaShapes.object({ "id" => { "type" => "string" },
                                                         "user_data" => { "type" => "object" } },
                                                       :optional => %w[id user_data]),
      "required_map" => PhComposer::SchemaShapes.object({ "id" => { "type" => "string" },
                                                          "user_data" => { "type" => "object" } })
    }
    fields = shapes.map do |key, member|
      PhComposer::Records::Field.new(:key => key, :schema => { "type" => "array", "items" => member },
                                     :required => true)
    end
    kind = PhComposer::Records::RecordKind.new(
      :id => "probe.typed.kind", :label => "Kind", :schema_version => 1, :id_prefix => "ptk", :fields => fields,
      :parts => shapes.keys.map { |key| PhComposer::Records::Part.new(:label => "Row", :path => "#{key}[]") }
    )
    diagnostics = refused(feature { |r| r.feature("probe.typed", :contract_version => 1).record_kind(kind) })

    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code).uniq
    assert_equal ["probe.typed.kind: part wrong_types[] members must require a string id.",
                  "probe.typed.kind: part wrong_types[] members must take user_data as an optional object.",
                  "probe.typed.kind: part optional_id[] members must require a string id.",
                  "probe.typed.kind: part required_map[] members must take user_data as an optional object."],
                 diagnostics.map(&:message)
    refute Registry.installed?("probe.typed")
  end

  def test_a_metadata_follow_up_must_be_callable
    name = PhComposer::Records::Field.new(:key => "name", :schema => { "type" => "string" }, :required => true)
    kind = PhComposer::Records::RecordKind.new(:id => "probe.follow.kind", :label => "Kind", :schema_version => 1,
                                               :id_prefix => "pfk", :fields => [name],
                                               :metadata_follow_up => "rewrite copies")
    diagnostics = refused(feature { |r| r.feature("probe.follow", :contract_version => 1).record_kind(kind) })

    assert_equal [["registration.schema_invalid", "probe.follow.kind: metadata_follow_up must be callable."]],
                 diagnostics.map { |diagnostic| [diagnostic.code, diagnostic.message] }
    refute Registry.installed?("probe.follow")
  end

  def test_schemas_confirmation_references_sections_and_host_events_are_checked
    kind = PhComposer::Records::RecordKind.new(
      :id => "probe.one.part", :label => "Part", :schema_version => 1, :id_prefix => "prp",
      :fields => [PhComposer::Records::Reference.new(:key => "other_id", :target_kind => "probe.absent.kind",
                                                     :cardinality => "one")]
    )
    diagnostics = refused(feature do |r|
      scope = r.feature("probe.one", :contract_version => 1)
      scope.record_kind(kind)
      scope.query("probe.one.bad", :description => "", :params => { "type" => "text" }, :result => OBJECT,
                                   :refuses => []) { {} }
      scope.action("probe.one.ask", :description => "", :params => OBJECT, :result => OBJECT, :undo_name => "Ask",
                                    :side_effects => "", :confirmation => "always", :refuses => []) { {} }
      scope.snapshot_section("probe.one.view", :query => "probe.one.absent")
      scope.on_host_event(:model_closed) { nil }
    end)

    messages = diagnostics.map(&:message).join("\n")
    assert_match(/probe.one.bad params: \$ has unknown type "text"/, messages)
    assert_match(/probe.one.bad params must be an object/, messages)
    assert_match(/only "none" is supported/, messages)
    assert_match(/refers to record kind probe.absent.kind/, messages)
    assert_match(/projects query probe.one.absent/, messages)
    assert_match(/subscribes to :model_closed, which needs a known host event/, messages)
  end

  def test_an_install_that_raises_is_a_diagnostic_not_a_crash
    diagnostics = refused(feature("Broken") { |_r| raise ArgumentError, "typo" })

    assert_equal ["Broken could not install: typo"], diagnostics.map(&:message)
  end

  # The native menus are a contribution seam like the others: an outside feature declares an item
  # and it reaches SketchUp's own menus, and the viewport context menu, with no line in `shell/`.
  def test_an_outside_feature_reaches_the_native_menus_without_a_line_in_shell
    reached = []
    Registry.install([feature do |registry|
      registry.feature("outside.probe", :contract_version => 1)
              .menu_item("outside.probe.go", :label => "Go", :menu => "Probe", :extensions_menu => true,
                                             :state => ->(_session) { MF_CHECKED }) { |session| reached << session }
    end])
    PhComposer::Commands.install
    menu = PhComposer::Commands.feature_menus.fetch("Probe")

    menu.entries.find { |entry| entry.is_a?(Array) && entry.first == "Go" }.last.call

    assert_equal [PhComposer::Sessions.current], reached
    assert_equal MF_CHECKED, menu.validation_procs.values.first.call
  end

  # The Extensions menu cannot ask `available`, so it carries only the items that ask for it, and the Setup
  # items in one submenu of their own, a separated group per submenu name. A right-click offers every item.
  def test_an_item_is_on_the_extensions_menu_only_when_it_asks
    never = ->(_read) { false }
    Registry.install([feature do |registry|
      scope = registry.feature("outside.probe", :contract_version => 1)
      scope.menu_item("outside.probe.here", :label => "Here", :menu => "Probe") { |_session| nil }
      scope.menu_item("outside.probe.bar", :label => "Bar", :menu => "Probe", :extensions_menu => true) { |_s| nil }
      scope.menu_item("outside.probe.first", :label => "First", :menu => "Probe setup", :available => never,
                                             :extensions_menu => :setup) { |_session| nil }
      scope.menu_item("outside.probe.second", :label => "Second", :menu => "Other setup", :available => never,
                                              :extensions_menu => :setup) { |_session| nil }
    end])
    labels = ->(menu) { menu.entries.map { |entry| entry.is_a?(Array) ? entry.first : entry } }

    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Extensions"))
    contextual = PhComposer::Commands.install_feature_menus(UI::Menu.new("Context"), :contextual => true)

    assert_equal [%w[Probe Setup], ["Bar"], ["First", :separator, "Second"]],
                 [menus.keys.last(2), labels.call(menus.fetch("Probe")), labels.call(menus.fetch("Setup")).last(3)]
    assert_equal %w[Here Bar], labels.call(contextual.fetch("Probe"))
  end

  def test_a_menu_item_placement_is_false_true_or_setup
    [:toolbar, nil].each do |placement|
      diagnostics = refused(feature do |registry|
        registry.feature("outside.probe", :contract_version => 1)
                .menu_item("outside.probe.go", :label => "Go", :menu => "Probe",
                                               :extensions_menu => placement) { |_session| nil }
      end)

      assert_equal [%w[registration.schema_invalid outside.probe.go]], diagnostics.map { |d| [d.code, d.subject] }
    end
  end

  # What a first-time user meets in Extensions > PH-Composer: entry points, palettes, tools and Setup.
  def test_the_built_in_extensions_menu_holds_only_what_works_without_a_selection
    Registry.install([])
    menus = PhComposer::Commands.install_feature_menus(UI::Menu.new("Extensions"))
    labels = lambda do |name|
      items = menus.fetch(name).entries.reject { |entry| entry.is_a?(UI::Menu) }
      items.map { |entry| entry.is_a?(Array) ? entry.first : entry }
    end

    assert_equal [PhComposer::EXTENSION_NAME, "Set Face Type", "Set Face Boundary", "Place Windows", "Thermal bridge",
                  "Setup"], menus.keys
    assert_equal ["Make Zone", "CAD Underlays…"], labels.call(PhComposer::EXTENSION_NAME)
    assert_equal ["Place Window…", "Stop Place"], labels.call("Place Windows")
    assert_equal ["Add Library File…", "Add Library Folder…", "Approve Export Destination…", "Approve Library File…",
                  "Approve Library Folder…", :separator, "Agent Access…", :separator,
                  "Climate Data on This Computer…"], labels.call("Setup")
  end

  # SketchUp's UI::Menu only adds items; the stub's `entries` reader exists for tests to inspect.
  def test_the_extensions_menu_is_built_without_reading_a_menu_back
    Registry.install([])
    menus = without_menu_reader { PhComposer::Commands.install_feature_menus(UI::Menu.new("Extensions")) }

    assert_includes menus.keys, "Setup"
  end

  def test_a_feature_submenu_named_setup_is_the_setup_submenu
    Registry.install([feature do |registry|
      registry.feature("outside.probe", :contract_version => 1)
              .menu_item("outside.probe.go", :label => "Go", :menu => "Setup", :extensions_menu => true) { |_s| nil }
    end])
    root = UI::Menu.new("Extensions")
    menus = without_menu_reader { PhComposer::Commands.install_feature_menus(root) }

    assert_equal 1, root.entries.count { |entry| entry.is_a?(UI::Menu) && entry.name == "Setup" }
    labels = menus.fetch("Setup").entries.first(3).map { |entry| entry.is_a?(Array) ? entry.first : entry }
    assert_equal ["Go", :separator, "Add Library File…"], labels
  end

  # SketchUp can only add at a menu's end (context/SKETCHUP_HOST_BEHAVIOR.md, "Menus"), so a later extension's
  # items end the submenus they name, and its new submenus and own items follow Send Feedback.
  def test_extensions_menu_items_installed_later_are_added_to_the_live_menu
    PhComposer::Commands.install
    before = extensions_menu
    UI.build_context_menu
    reached = []

    without_menu_reader do
      install_menu_items("outside.late", reached, ["Mine", "Late menu", true], ["Snap", "Place Windows", true],
                         ["Here", "Late menu", false], ["Direct", PhComposer::EXTENSION_NAME, true],
                         ["Data", "Late setup", :setup], ["Keys", "Other setup", :setup],
                         ["Folder", "Late setup", :setup])
      install_menu_items("outside.later", reached, ["Ours", "Late menu", true], ["More", "Other setup", :setup],
                         ["Tidy", "Setup", true])
    end

    after = extensions_menu
    assert_equal before.fetch(:root) + [:separator, "Late menu", "Direct"], after.fetch(:root)
    assert_equal %w[Mine Ours], after.fetch("Late menu")
    assert_equal before.fetch("Place Windows") + ["Snap"], after.fetch("Place Windows")
    assert_equal before.fetch("Setup") + [:separator, "Data", "Folder", :separator, "Keys", "More", :separator, "Tidy"],
                 after.fetch("Setup")
    menu = PhComposer::Commands.feature_menus.fetch("Late menu")
    menu.entries.first.last.call
    assert_equal ["Mine"], reached
    assert_equal MF_CHECKED, menu.validation_procs.fetch(0).call
  end

  # A name first declared by another item puts its Setup group earlier than its own order would.
  def test_a_late_setup_group_is_separated_from_the_group_the_menu_really_ends_with
    install_menu_items("outside.early", [], ["Early", "Place Windows", :setup])
    PhComposer::Commands.install

    install_menu_items("outside.late", [], ["Next", "Place Windows", :setup])

    assert_equal ["Climate Data on This Computer…", :separator, "Next"], extensions_menu.fetch("Setup").last(3)
  end

  # `compose` publishes every feature again into a new registry while the menu stays as it was built.
  def test_installing_the_features_again_adds_nothing_to_the_extensions_menu
    PhComposer::Commands.install
    install_menu_items("outside.late", [], ["Mine", "Late menu", true], ["Data", "Late setup", :setup])
    before = extensions_menu

    PhComposer.compose

    assert Registry.current.menu_items.key?("outside.late.mine")
    assert_equal before, extensions_menu
  end

  # The feature is already published when the menu is updated, so a refused item reaches the log alone, and
  # the submenu made for it is the one its siblings use.
  def test_a_late_extensions_menu_item_sketchup_refuses_costs_only_itself
    PhComposer::Commands.install
    root = UI.menu("Extensions").entries.grep(UI::Menu).first
    root.define_singleton_method(:add_submenu) do |name|
      super(name).tap do |menu|
        menu.define_singleton_method(:add_item) do |label, &block|
          raise NotImplementedError if label == "Broken"

          super(label, &block)
        end
      end
    end

    install_menu_items("outside.late", [], ["Broken", "Late menu", true], ["Mine", "Late menu", true])

    assert Registry.installed?("outside.late")
    assert_equal 1, extensions_menu.fetch(:root).count("Late menu")
    assert_equal ["Mine"], extensions_menu.fetch("Late menu")
    assert_includes PhComposer::Diagnostics.tail.join, "outside.late.broken"
  end

  # A view command is registered, described and dispatched like a query, and an outside feature
  # declares one the same way a built-in does.
  def test_an_outside_feature_registers_a_view_command_and_it_is_described_as_one
    Registry.install([feature do |registry|
      registry.feature("outside.probe", :contract_version => 1)
              .view_command("outside.probe.look", :description => "Look.", :params => OBJECT,
                                                  :result => OBJECT, :refuses => []) { |_request| {} }
    end])

    assert Registry.current.view_commands.key?("outside.probe.look")
    assert_equal "outside.probe", Registry.current.owner_of("outside.probe.look")
    assert_equal "view_command", PhComposer::API.describe(:name => "outside.probe.look").fetch("kind")
    assert_includes PhComposer::API.discover.fetch("view_commands").map { |one| one.fetch("name") },
                    "outside.probe.look"
  end

  def test_a_view_command_with_no_handler_refuses_the_whole_batch
    probe = feature do |registry|
      registry.feature("outside.probe", :contract_version => 1)
              .view_command("outside.probe.look", :description => "Look.", :params => OBJECT, :result => OBJECT,
                                                  :refuses => [])
    end

    error = assert_raises(PhComposer::RegistrationError) { Registry.install([probe]) }

    assert_includes error.diagnostics.map(&:code), "registration.schema_invalid"
    refute Registry.current.view_commands.key?("outside.probe.look")
  end

  def test_a_menu_item_without_a_submenu_name_refuses_the_whole_batch
    probe = feature do |registry|
      registry.feature("outside.probe", :contract_version => 1)
              .menu_item("outside.probe.go", :label => "Go", :menu => nil) { |_session| nil }
    end

    error = assert_raises(PhComposer::RegistrationError) { Registry.install([probe]) }

    assert_includes error.diagnostics.map(&:code), "registration.schema_invalid"
    refute Registry.current.menu_items.key?("outside.probe.go")
  end

  def test_a_store_dictionary_outside_the_prefix_refuses_the_batch_and_publishes_nothing
    store = CountingStore.new("outside.records")
    before = published
    diagnostics = refused(kind_feature("probe.store", store))

    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code)
    assert_match(/probe\.store\.kind store dictionary "outside\.records"/, diagnostics.first.message)
    refute Registry.installed?("probe.store")
    assert_equal before, published
    assert_nil Registry.current.owner_of("probe.store.kind")
    assert_equal({ :dictionary => 1 }, store.calls, "the getter is read once and nothing else is called")
  end

  def test_a_store_missing_any_engine_method_is_named
    %i[dictionary ids read write delete].each do |method|
      store = CountingStore.new("ph_composer.records.probe", without: method)
      diagnostics = refused(kind_feature("probe.store", store))
      assert_equal 1, diagnostics.length, method.to_s
      assert_match(/store must answer #{method}\./, diagnostics.first.message)
    end
  end

  def test_a_store_dictionary_getter_that_raises_is_a_diagnostic
    store = CountingStore.new(nil) { raise ArgumentError, "no name" }
    diagnostics = refused(kind_feature("probe.store", store))
    assert_equal ["registration.schema_invalid"], diagnostics.map(&:code)
    assert_match(/store dictionary raised ArgumentError/, diagnostics.first.message)
  end

  def test_a_kind_may_keep_a_legacy_dictionary_name_under_the_prefix
    Registry.install([kind_feature("probe.legacy", CountingStore.new("ph_composer.face_assignment.legacy"))])
    assert_includes PhComposer::Dictionaries.names, "ph_composer.face_assignment.legacy"
  end

  def test_one_bad_kind_publishes_nothing_of_any_feature_or_subscription_in_the_batch
    received = []
    good = feature("Good") do |registry|
      scope = registry.feature("probe.good", :contract_version => 1)
      scope.query("probe.good.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                     :refuses => []) { {} }
      scope.on_host_event(:selection_changed) { |_session| received << :selection_changed }
    end
    before = published
    refused(good, kind_feature("probe.bad", CountingStore.new("outside.records"), "Bad"))

    assert_equal before, published
    PhComposer::Sessions.current.host_event(:selection_changed)
    assert_empty received
  end

  def test_a_dictionary_getter_that_changes_its_answer_publishes_the_admitted_name
    answers = %w[ph_composer.records.admitted outside.records]
    store = CountingStore.new(nil) { answers.shift || "outside.records" }
    Registry.install([kind_feature("probe.changing", store)])
    assert_includes PhComposer::Dictionaries.names, "ph_composer.records.admitted"
    refute_includes PhComposer::Dictionaries.names, "outside.records"
    assert_equal 1, store.calls[:dictionary]
    assert_equal "probe.changing", Registry.current.owner_of("probe.changing.kind")
  end

  def test_an_install_from_inside_an_install_is_refused_and_the_next_install_succeeds
    before = published
    nested = kind_feature("probe.nested", CountingStore.new("ph_composer.records.nested"), "Nested")
    store = CountingStore.new(nil) do
      Registry.install([nested])
      "ph_composer.records.outer"
    end
    error = assert_raises(PhComposer::InternalError) { Registry.install([kind_feature("probe.outer", store)]) }
    assert_match(/while another install was running/, error.message)
    assert_equal before, published

    Registry.install([nested])
    assert Registry.installed?("probe.nested")
  end

  def test_snapshot_and_restore_preserve_every_table_and_isolate_later_installs
    Registry.reset
    PhComposer.compose
    composed = Registry.current
    expected_ivars = (Registry::HASH_TABLES + Registry::ARRAY_TABLES + [:@unsubscribers]).sort
    assert_equal expected_ivars, composed.instance_variables.sort

    before_hashes = Registry::HASH_TABLES.to_h { |ivar| [ivar, composed.instance_variable_get(ivar).dup] }
    before_arrays = Registry::ARRAY_TABLES.to_h { |ivar| [ivar, composed.instance_variable_get(ivar).dup] }
    snap = Registry.snapshot
    Registry.install([TestFeature])
    assert Registry.installed?("test.fixture")

    restored = Registry.restore(snap)
    refute Registry.installed?("test.fixture")
    before_hashes.each do |ivar, expected|
      assert_equal expected, restored.instance_variable_get(ivar), ivar.to_s
    end
    before_arrays.each do |ivar, expected|
      assert_equal expected, restored.instance_variable_get(ivar), ivar.to_s
    end

    # A second install + restore proves restored tables are mutable copies isolated from the snapshot.
    Registry.install([TestFeature])
    assert Registry.installed?("test.fixture")
    Registry.restore(snap)
    refute Registry.installed?("test.fixture")
  end

  def test_snapshot_preserves_admitted_dictionaries_toolbar_items_and_rejects_bad_snapshot_safely
    answers = %w[ph_composer.records.snap_admitted outside.records]
    store = CountingStore.new(nil) { answers.shift || "outside.records" }
    events = []
    toolbar_feature = feature("SnapToolbar") do |r|
      scope = r.feature("probe.snap_toolbar", :contract_version => 1)
      scope.record_kind(stored_kind("probe.snap_toolbar.kind", store))
      scope.toolbar_item("probe.snap_toolbar.btn", :label => "Snap", :tooltip => "Snap", :status_bar_text => "Snap",
                                                   :icon_mac => "/tmp/s.pdf", :icon_win => "/tmp/s.svg") { nil }
      scope.on_host_event(:selection_changed) { events << :fired }
    end

    Registry.install([toolbar_feature])
    snap = Registry.snapshot
    assert_equal 1, store.calls[:dictionary], "snapshot reuses the admitted dictionary without re-reading the store"

    assert_raises(ArgumentError) { Registry.restore("not a snapshot") }
    PhComposer::Sessions.current.host_event(:selection_changed)
    assert_equal [:fired], events, "a rejected restore leaves live subscriptions intact"

    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install
    Registry.restore(snap)
    assert_equal 1, store.calls[:dictionary]
    assert PhComposer::Commands.toolbar_commands.key?("probe.snap_toolbar.btn")
  end

  def test_restore_rewires_snapshot_subscriptions_drops_extra_handlers_and_refuses_mid_install
    base_events = []
    extra_events = []
    base_feature = feature("BaseSub") do |r|
      r.feature("probe.base_sub", :contract_version => 1).on_host_event(:selection_changed) { base_events << :base }
    end
    extra_feature = feature("ExtraSub") do |r|
      r.feature("probe.extra_sub", :contract_version => 1).on_host_event(:selection_changed) { extra_events << :extra }
    end

    Registry.install([base_feature])
    snap = Registry.snapshot
    Registry.install([extra_feature])
    Registry.restore(snap)

    PhComposer::Sessions.current.host_event(:selection_changed)
    assert_equal [:base], base_events
    assert_empty extra_events

    store = CountingStore.new(nil) do
      Registry.restore(snap)
      "ph_composer.records.outer"
    end
    error = assert_raises(PhComposer::InternalError) { Registry.install([kind_feature("probe.restore_nested", store)]) }
    assert_match(/while an install was running/, error.message)
  end

  def test_reset_for_test_restores_baseline_edit_context_boundaries_and_drops_extra_ones
    PhComposer::EditContext.boundary(:probe_extra) { |_model, _from, _to| nil }
    assert PhComposer::EditContext.boundaries.key?(:probe_extra)

    PhComposer.reset_for_test

    assert PhComposer::EditContext.boundaries.key?(:spaces)
    refute PhComposer::EditContext.boundaries.key?(:probe_extra)
  end

  private

  def read
    { :description => "Read.", :params => OBJECT, :result => OBJECT, :refuses => [] }
  end

  def participant_contract
    { :description => "Probe.", :params => OBJECT, :result => OBJECT, :refuses => [] }
  end

  def subscriber(received = [])
    @subscriber ||= feature("Subscriber") do |r|
      r.feature("probe.subscriber", :contract_version => 1).on_host_event(:selection_changed) do |_session|
        received << :selection_changed
      end
    end
  end

  # A store the engine could call: every method counts its calls, and `dictionary` answers `name`.
  class CountingStore
    attr_reader :calls

    def initialize(name, without: nil, &getter)
      @name = name
      @getter = getter
      @calls = Hash.new(0)
      singleton_class.send(:undef_method, without) if without
    end

    def dictionary
      @calls[:dictionary] += 1
      @getter ? @getter.call : @name
    end

    %i[ids read write delete].each do |method|
      define_method(method) { |*_args| @calls[method] += 1 }
    end
  end

  def stored_kind(id, store)
    PhComposer::Records::RecordKind.new(:id => id, :label => "Kind", :schema_version => 1, :id_prefix => "prb",
                                        :fields => [], :store => store)
  end

  def kind_feature(feature_id, store, name = "Probe")
    feature(name) do |registry|
      scope = registry.feature(feature_id, :contract_version => 1)
      scope.record_kind(stored_kind("#{feature_id}.kind", store))
      scope.query("#{feature_id}.read", :description => "Read.", :params => OBJECT, :result => OBJECT,
                                        :refuses => []) { {} }
    end
  end

  def published
    current = Registry.current
    [current.features.keys, current.queries.keys, current.record_kinds.keys, PhComposer::Dictionaries.names.dup,
     current.subscriptions.length]
  end

  # What Extensions > PH-Composer holds: its own entries under :root, and each submenu's under its name.
  def extensions_menu
    labels = lambda do |menu|
      menu.entries.map do |entry|
        case entry
        when UI::Menu then entry.name
        when UI::Command then entry.menu_text
        when Array then entry.first
        else entry
        end
      end
    end
    root = UI.menu("Extensions").entries.grep(UI::Menu).first
    root.entries.grep(UI::Menu).to_h { |menu| [menu.name, labels.call(menu)] }.merge(:root => labels.call(root))
  end

  # An outside feature with one checked item per [label, menu, placement], and an entries provider.
  def install_menu_items(id, reached, *items)
    Registry.install([feature do |registry|
      scope = registry.feature(id, :contract_version => 1)
      items.each do |label, menu, placement|
        scope.menu_item("#{id}.#{label.downcase}", :label => label, :menu => menu, :extensions_menu => placement,
                                                   :state => ->(_session) { MF_CHECKED }) { |_s| reached << label }
      end
      scope.menu_entries("#{id}.entries", :menu => "Late menu") { |_read| [] }
    end])
  end

  # Hides the stub's `entries` reader, which SketchUp's UI::Menu does not have, while the menus are built.
  def without_menu_reader
    UI::Menu.send(:alias_method, :recorded_entries, :entries)
    UI::Menu.send(:undef_method, :entries)
    yield
  ensure
    UI::Menu.send(:alias_method, :entries, :recorded_entries)
    UI::Menu.send(:remove_method, :recorded_entries)
  end
end
