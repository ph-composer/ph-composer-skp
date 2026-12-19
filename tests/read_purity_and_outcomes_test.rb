# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/host_state_probe"
require_relative "support/multifamily_fixtures"
require_relative "support/test_feature"

# Every public query and preview leaves the Model, its operations, the selection, the edit path, the camera
# and the dialogs as it found them, on valid and invalid input alike; and every outcome pairs its status and
# effect as context/CONTRACTS.md, "Outcomes and codes", allows.
class ReadPurityAndOutcomesTest < PhComposerTestCase
  include MultifamilyFixtures

  API = PhComposer::API
  NOTHING_WRITTEN = PhComposer::Outcome::NOTHING_WRITTEN
  OBJECT = { "type" => "object" }.freeze
  # The contract table: the effects each status allows.
  EFFECTS = {
    "completed" => %w[committed none], "refused" => %w[none], "failed" => %w[rolled_back unknown none],
    "busy" => %w[none], "pending" => %w[none], "cancelled" => %w[none]
  }.freeze
  # Params no declaration accepts: an unknown key, and a value that is not an object.
  INVALID_PARAMS = [{ "unexpected" => [] }, []].freeze
  # Built-in reads whose refusal message carries the mutation suffix the contract keeps off reads, because
  # their handlers write it into the message. Remove each entry when its handler is fixed.
  READ_SUFFIX_ALLOWLIST = [
    "preview ph_composer.climate.climate.clear climate.not_found",
    "preview ph_composer.climate.climate.replace_station climate.not_found",
    "preview ph_composer.climate.climate.restore_original climate.not_found",
    "preview ph_composer.climate.climate.save_values climate.not_found",
    "preview ph_composer.climate.site.apply_to_sketchup climate.site_not_set",
    "preview ph_composer.spaces.create space.context_required",
    "preview ph_composer.spaces.create space.nothing_to_create",
    "preview ph_composer.spaces.draw target.not_found",
    "preview ph_composer.zones.options.manage target.changed",
    "preview ph_composer.zones.options.merge target.not_found",
    "preview ph_composer.zones.options.remove target.not_found",
    "preview ph_composer.zones.options.update target.not_found",
    "query ph_composer.climate.site.apply_to_sketchup_preview climate.site_not_set",
    "query ph_composer.zones.faces.selection selection.invalid",
    "query ph_composer.zones.selection selection.invalid"
  ].freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def teardown
    RecordFixtures::FailingStore.writes_before_failure = nil
    super
  end

  # ---------------------------------------------------------------- built-in reads

  def test_every_public_query_and_preview_leaves_the_host_unchanged
    each_host_state do |state|
      current = nil
      effects = HostStateProbe.observe do |calls|
        each_public_read do |kind, name, params|
          read(kind, name, params)
          current ||= "#{kind} #{name} #{params.inspect[0, 60]}" unless calls.empty?
        end
        PhComposer::Snapshot.build(@context) unless current
      end
      assert_empty effects, "With #{state}, #{current || 'snapshot'} touched the host"
    end
  end

  # The standard sections answer what the public queries answer, each handler once, over a populated Model.
  def test_populated_standard_sections_match_public_outcomes_and_run_each_handler_once
    populate
    registry = PhComposer::Registry.current
    calls = Hash.new(0)
    counted = registry.queries.transform_values do |declaration|
      handler = declaration.handler
      declaration.dup.tap do |query|
        query.handler = lambda do |request|
          calls[[declaration.name, PhComposer::CanonicalJson.generate(request.params)]] += 1
          handler.call(request)
        end
      end
    end
    expected = nil
    built = PhComposer::Diagnostics.stub(:incident, "PHC-000000") do
      expected = registry.snapshot_sections.values.to_h do |section|
        [section.name, API.query(:context => @context, :name => section.query, :params => section.params)]
      end
      registry.stub(:queries, counted) { PhComposer::Snapshot.build(@context).fetch("sections") }
    end
    assert_equal expected, built
    assert_equal({}, calls.reject { |_key, count| count == 1 })
    # Every section answers, the Face selection refusing because a Zone Group, not a Face, is selected.
    refused = built.reject { |_name, outcome| outcome["status"] == "completed" }
    assert_equal({ "ph_composer.zones.faces.selected" => "selection.invalid" }, refused.transform_values { _1["code"] })
  end

  def test_the_probe_sees_transient_changes_and_ignores_caches
    populate
    changes = HostStateProbe.observe do
      group = @model.entities.grep(Sketchup::Group).last
      group.name = "Renamed"
      group.locked = true
      @model.attribute_dictionary("probe", true)
      @model.start_operation("Probe")
      @model.set_attribute("probe", "key", 1)
      @model.abort_operation
      @model.selection.clear
      @model.active_path = nil
      @model.active_view.camera.set(Geom::Point3d.new(1, 1, 1), Geom::Point3d.new(0, 0, 0), nil)
      UI.messagebox("Probe")
    end
    writers = %w[name= locked= attribute_dictionary start_operation set_attribute abort_operation clear
                 active_path= set messagebox]
    writers.each do |name|
      assert_includes changes.map { |method| method.split("#").last }, name
    end
    assert_empty HostStateProbe.observe { @session.feature_state(:read_purity_probe) { {} }[:cached] = "value" }
  end

  def test_every_public_read_answers_an_allowed_pair_and_never_fails
    outcomes = Hash.new(0)
    suffixed = []
    each_host_state do |state|
      each_public_read do |kind, name, params|
        outcome = read(kind, name, params)
        label = "#{kind} #{name} #{params.inspect[0, 60]} with #{state}"
        assert_empty PhComposer::JsonSchema.validate(outcome, PhComposer::Outcome::SCHEMA), label
        assert_includes EFFECTS.fetch(outcome.fetch("status")), outcome.fetch("effect"), label
        assert_equal "none", outcome.fetch("effect"), label
        refute_equal "failed", outcome.fetch("status"), "#{label} failed: #{outcome['detail'].inspect}"
        outcomes[[kind, outcome.fetch("status")]] += 1
        next unless outcome.fetch("message").include?(NOTHING_WRITTEN)

        suffixed << "#{kind} #{name} #{outcome.fetch('code')}"
      end
    end
    suffixed.uniq!
    assert_empty suffixed - READ_SUFFIX_ALLOWLIST, "a refused read does not say Nothing was written"
    assert_empty READ_SUFFIX_ALLOWLIST - suffixed, "remove fixed reads from READ_SUFFIX_ALLOWLIST"
    # Both kinds reached handlers that completed, not only admission refusals.
    assert_operator outcomes[[:query, "completed"]], :>, 0
    assert_operator outcomes[[:preview, "completed"]], :>, 0
  end

  # ---------------------------------------------------------------- outcomes at dispatch

  def test_a_coded_refusal_keeps_its_code_and_the_suffix_only_on_a_mutation
    context = install_probe
    %w[coded library].each do |failure|
      read = API.query(:context => context, :name => "test.outcome.read", :params => { "fail" => failure })
      preview = API.preview(:context => context, :name => "test.outcome.change", :params => { "fail" => failure })
      change = change(context, "fail" => failure)

      [read, preview].each do |outcome|
        assert_equal ["refused", "test.refused", "none", "Refused."],
                     outcome.values_at("status", "code", "effect", "message"), failure
      end
      assert_equal ["refused", "test.refused", "none", "Refused. #{NOTHING_WRITTEN}"],
                   change.values_at("status", "code", "effect", "message"), failure
    end
  end

  def test_a_refused_mutation_that_already_says_so_says_it_once
    context = install_probe
    said = change(context, "fail" => "said")

    assert_equal "Refused. #{NOTHING_WRITTEN}", said.fetch("message")
    assert_equal 1, said.fetch("message").scan(NOTHING_WRITTEN).length
  end

  def test_a_plain_user_error_is_a_validation_refusal
    context = install_probe
    read = API.query(:context => context, :name => "test.outcome.read", :params => { "fail" => "user" })
    preview = API.preview(:context => context, :name => "test.outcome.change", :params => { "fail" => "user" })
    change = change(context, "fail" => "user")

    [read, preview].each do |outcome|
      assert_equal %w[refused validation.failed none Unusable.],
                   outcome.values_at("status", "code", "effect", "message")
    end
    assert_equal ["refused", "validation.failed", "none", "Unusable. #{NOTHING_WRITTEN}"],
                 change.values_at("status", "code", "effect", "message")
  end

  def test_an_unexpected_error_fails_with_no_effect_and_never_shows_its_message
    context = install_probe
    read, preview, change = PhComposer::Diagnostics.stub(:incident, "PHC-000000") do
      [API.query(:context => context, :name => "test.outcome.read", :params => { "fail" => "internal" }),
       API.preview(:context => context, :name => "test.outcome.change", :params => { "fail" => "internal" }),
       change(context, "fail" => "internal")]
    end

    [read, preview, change].each do |outcome|
      assert_equal %w[failed operation.failed none], outcome.values_at("status", "code", "effect")
      assert_equal({ "incident" => "PHC-000000", "error_class" => "RuntimeError" }, outcome.fetch("detail"))
      refute_includes outcome.fetch("message"), "/Users/"
    end
    refute_includes read.fetch("message"), NOTHING_WRITTEN
    refute_includes preview.fetch("message"), NOTHING_WRITTEN
    assert_equal 1, change.fetch("message").scan(NOTHING_WRITTEN).length
  end

  def test_a_library_error_is_a_coded_error_at_the_boundary
    assert_operator PhComposer::Library::Error, :<, PhComposer::CodedError
    context = install_probe
    outcome = change(context, "fail" => "library")

    refute_includes %w[validation.failed operation.failed], outcome.fetch("code")
    assert_equal "test.refused", outcome.fetch("code")
  end

  # A verified rollback says no changes were retained; an unverified one claims neither that nor that nothing
  # was written (api_test.rb proves the status, code and effect of both).
  def test_only_a_verified_rollback_gives_assurance
    PhComposer::Registry.install([TestFeature])
    context = API.connect(:session_id => @session.id)
    rolled_back = failed_update(context, 2)
    @model.define_singleton_method(:abort_operation) { true }
    unknown = failed_update(context, 4)

    assert_equal %w[failed rolled_back], rolled_back.values_at("status", "effect")
    assert_equal PhComposer::Outcome::ROLLED_BACK, rolled_back.fetch("message")
    refute_includes rolled_back.fetch("message"), NOTHING_WRITTEN
    assert_equal %w[failed unknown], unknown.values_at("status", "effect")
    assert_equal PhComposer::Outcome::UNVERIFIED, unknown.fetch("message")
    refute_includes unknown.fetch("message"), NOTHING_WRITTEN
    refute_includes unknown.fetch("message"), "No changes were retained"
  end

  private

  # The synthetic apartment block with an Assembly and a Material, a Zone selected, the first Zone open for
  # editing and a camera on the view, so a read that touched any of them would show.
  def populate
    apartment_block
    material = { "name" => "Wool", "category" => "insulation", "conductivity_w_mk" => 0.04 }
    assembly = { "name" => "Wall", "type" => "Wall", "exterior_condition" => "Outdoors" }
    completed(invoke("ph_composer.assemblies.materials.create", "values" => material))
    completed(invoke("ph_composer.assemblies.assemblies.create", "values" => assembly))
    groups = @model.entities.grep(Sketchup::Group)
    @model.selection.add(groups.last)
    @model.active_path = [groups.first]
    camera = FramingCamera.attach(@model.active_view).camera
    camera.set(Geom::Point3d.new(-500, -500, 300), Geom::Point3d.new(0, 0, 0), Geom::Vector3d.new(0, 0, 1))
    UI.run_timers
    refute_empty @model.selection.to_a
  end

  # The populated Model with a Zone selected and open, then with nothing selected or open, so a read that
  # refuses for want of a selection is swept as well as one that answers it.
  def each_host_state
    populate
    yield "a Zone selected and open"
    @model.selection.clear
    @model.active_path = nil
    UI.run_timers
    yield "nothing selected or open"
  end

  def each_public_read
    registry = PhComposer::Registry.current
    { :query => registry.queries, :preview => registry.actions }.each do |kind, declarations|
      declarations.each_value do |declaration|
        [*declaration.examples, {}, *INVALID_PARAMS].each { |params| yield kind, declaration.name, params }
      end
    end
  end

  def read(kind, name, params)
    return API.query(:context => @context, :name => name, :params => params) if kind == :query

    API.preview(:context => @context, :name => name, :params => params)
  end

  # One query and one action whose handler fails as `fail` names.
  def install_probe
    feature = Module.new do
      define_singleton_method(:name) { "OutcomeProbe" }
      define_singleton_method(:install) do |registry|
        scope = registry.feature("test.outcome", :contract_version => 1)
        scope.code("test.refused", :description => "A synthetic refusal.")
        params = { "type" => "object", "properties" => { "fail" => { "type" => "string" } } }
        fail_as = lambda do |request|
          case request.params["fail"]
          when "coded" then raise PhComposer::CodedError.new("test.refused", "Refused.")
          when "said" then raise PhComposer::CodedError.new("test.refused", "Refused. Nothing was written.")
          when "library" then raise PhComposer::Library::Error.new("test.refused", "Refused.")
          when "user" then raise PhComposer::UserError, "Unusable."
          when "internal" then raise "Could not read /Users/example/Client Model"
          end
          {}
        end
        scope.query("test.outcome.read", :description => "Fail as asked.", :params => params, :result => OBJECT,
                                         :refuses => %w[test.refused validation.failed], &fail_as)
        scope.action("test.outcome.change", :description => "Fail as asked.", :params => params,
                                            :result => OBJECT, :refuses => %w[test.refused validation.failed],
                                            :undo_name => "Probe", :side_effects => "None.") do |request, _proposal|
          fail_as.call(request)
        end
      end
    end
    PhComposer::Registry.install([feature])
    API.connect(:session_id => @session.id)
  end

  def change(context, params)
    API.invoke(:context => context, :name => "test.outcome.change", :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end

  # Creates two parts and edits both, the store failing after the first write.
  def failed_update(context, sequence)
    request = ->(number) { { "sequence" => number, "expected_revision" => @session.revision } }
    created = API.invoke(:context => context, :name => "test.fixture.create", :request => request.call(sequence - 1),
                         :params => { "parts" => Array.new(2) { { "label" => "Sill", "length_mm" => 1200.0 } } })
    edits = created.dig("value", "part_ids").map { |id| { "id" => id, "values" => { "length_mm" => 400.0 } } }
    RecordFixtures::FailingStore.writes_before_failure = 1
    API.invoke(:context => context, :name => "test.fixture.update_parts", :params => { "edits" => edits },
               :request => request.call(sequence))
  ensure
    RecordFixtures::FailingStore.writes_before_failure = nil
  end
end
