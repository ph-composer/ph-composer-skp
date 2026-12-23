# frozen_string_literal: true

require_relative '../test_helper'
require 'minitest/mock'

class SnapshotQueriesTest < PhComposerTestCase
  OBJECT = { 'type' => 'object' }.freeze
  ROOT = 'test.snapshot.root'
  CHILD = 'test.snapshot.child'
  LEAF = 'test.snapshot.leaf'

  def install_feature(&declare)
    feature = Module.new do
      define_singleton_method(:name) { 'SnapshotProbe' }
      define_singleton_method(:install) { |registry| declare.call(registry) }
    end
    PhComposer::Registry.install([feature])
    connect
  end

  def connect(capabilities = ['read'])
    session = PhComposer::Sessions.for(Sketchup.active_model)
    PhComposer::API.connect(:session_id => session.id, :capabilities => capabilities)
  end

  def register_read(scope, name, params: OBJECT, refuses: [], &handler)
    scope.query(name, :description => 'Read one synthetic projection.', :params => params, :result => OBJECT,
                      :refuses => refuses, &handler)
  end

  def sections(context)
    PhComposer::Snapshot.build(context).fetch('sections')
  end

  def install_probe(&handler)
    install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      scope.code('test.refused', :description => 'A synthetic read refusal.')
      register_read(scope, 'test.snapshot.read', :refuses => ['test.refused'], &handler)
      scope.snapshot_section('test.snapshot.first', :query => 'test.snapshot.read',
                                                    :params => { 'offset' => 3, 'limit' => 1 })
      scope.snapshot_section('test.snapshot.second', :query => 'test.snapshot.read',
                                                     :params => { 'limit' => 1, 'offset' => 3 })
      scope.snapshot_section('test.snapshot.third', :query => 'test.snapshot.read',
                                                    :params => { 'offset' => 4, 'limit' => 1 })
    end
  end

  def grouped_probe(context)
    session = PhComposer::Sessions.find(context.session_id)
    declarations = PhComposer::Registry.current.snapshot_sections.values.select do |section|
      section.name.start_with?('test.snapshot.')
    end
    [PhComposer::Snapshot::Build.new(context, declarations, session), session]
  end

  def test_identical_reads_run_once_per_build_and_sections_remain_independent
    calls = []
    context = install_probe do |request|
      calls << request.params
      { 'rows' => [request.params.fetch('offset')] }
    end
    snapshot = PhComposer::Snapshot.build(context)
    assert_equal 2, calls.length
    sections = snapshot.fetch('sections')
    first = sections.fetch('test.snapshot.first')
    second = sections.fetch('test.snapshot.second')
    first.fetch('value').fetch('rows') << 99
    assert_equal [3], second.dig('value', 'rows')
    assert_equal [4], sections.dig('test.snapshot.third', 'value', 'rows')

    next_snapshot = PhComposer::Snapshot.build(context)
    assert_equal 4, calls.length
    assert_equal [3], next_snapshot.dig('sections', 'test.snapshot.first', 'value', 'rows')
    assert_empty Sketchup.active_model.operations
  end

  def test_grouped_reads_share_one_generation_and_copy_each_section_outcome
    calls = []
    now = 0.0
    context = install_probe do |request|
      calls << request.snapshot_reads.model_generation
      now += 0.050
      { 'rows' => [request.params.fetch('offset')] }
    end
    build, session = grouped_probe(context)
    validate = PhComposer::JsonSchema.method(:validate)
    validations = []
    observe_validation = ->(value, schema) do
      validations << value.fetch('rows') if value.is_a?(Hash) && value.key?('rows')
      validate.call(value, schema)
    end

    Process.stub(:clock_gettime, ->(*) { now }) do
      PhComposer::JsonSchema.stub(:validate, observe_validation) do
        refute build.advance(:budget => 0.040)
        assert_empty validations
        refute build.advance(:budget => 0.040)
        assert_equal [[3]], validations
        assert build.advance(:budget => 0.040)
      end
    end
    assert_equal [session.panel_generations.model_generation] * 2, calls

    outcomes = build.result.fetch('sections')
    outcomes.fetch('test.snapshot.first').fetch('value').fetch('rows') << 99
    assert_equal [3], outcomes.dig('test.snapshot.second', 'value', 'rows')
    assert_equal [4], outcomes.dig('test.snapshot.third', 'value', 'rows')
  ensure
    build&.close
  end

  def test_canceling_a_suspended_read_unwinds_it_and_sync_reads_do_not_yield
    now = 0.0
    calls = []
    context = install_probe do |request|
      calls << :enter
      now += 0.050
      request.snapshot_reads.checkpoint
      calls << :resume
      { 'rows' => [request.params.fetch('offset')] }
    ensure
      calls << :cleanup
    end
    build, = grouped_probe(context)

    Process.stub(:clock_gettime, ->(*) { now }) do
      refute build.advance(:budget => 0.040)
      assert_equal [:enter], calls
      build.close

      assert_equal %i[enter cleanup], calls
      assert_empty build.result.fetch('sections')
      refute build.advance(:budget => 0.040)
      assert_equal [3], sections(context).dig('test.snapshot.first', 'value', 'rows')
      assert_equal %i[enter cleanup enter resume cleanup enter resume cleanup], calls
    end
  ensure
    build&.close
  end

  def test_dependency_admission_and_result_copy_do_not_suspend_the_callers_native_iteration
    now = 0.0
    calls = []
    Sketchup.active_model.entities.add_group
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, CHILD) do |request|
        calls << :dependency
        request.snapshot_reads.checkpoint
        {}
      end
      register_read(scope, ROOT) do |request|
        request.model.entities.each do |_entity|
          calls << :iteration_enter
          now += 0.050
          request.query(CHILD)
          calls << :iteration_exit
        end
        {}
      end
      scope.snapshot_section('test.snapshot.iteration', :query => ROOT)
    end
    build, = grouped_probe(context)

    Process.stub(:clock_gettime, ->(*) { now }) do
      refute build.advance(:budget => 0.040)
      assert_equal %i[iteration_enter dependency iteration_exit], calls
      assert build.advance(:budget => 0.040)
    end
    assert_equal 'completed', build.result.dig('sections', 'test.snapshot.iteration', 'status')
  ensure
    build&.close
  end

  def test_failed_reads_share_the_outcome_without_hiding_other_sections
    calls = []
    fail_read = true
    context = install_probe do |request|
      offset = request.params.fetch('offset')
      calls << offset
      raise PhComposer::CodedError.new('test.refused', 'Synthetic read refusal.') if fail_read && offset == 3

      { 'rows' => [offset] }
    end
    outcomes = sections(context)
    assert_equal [3, 4], calls
    assert_equal 'test.refused', outcomes.dig('test.snapshot.first', 'code')
    assert_equal outcomes['test.snapshot.first'], outcomes['test.snapshot.second']
    assert_equal 'ok', outcomes.dig('test.snapshot.third', 'code')
    fail_read = false
    assert_equal [3], sections(context).dig('test.snapshot.second', 'value', 'rows')
    assert_equal [3, 4, 3, 4], calls
    assert_empty Sketchup.active_model.operations
  end

  def test_standard_sections_match_public_outcomes_and_run_each_handler_once
    context = connect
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
    PhComposer::Diagnostics.stub(:incident, 'PHC-000000') do
      expected = registry.snapshot_sections.values.to_h do |section|
        [section.name, PhComposer::API.query(:context => context, :name => section.query, :params => section.params)]
      end
      assert_equal expected, registry.stub(:queries, counted) { sections(context) }
    end
    refute_empty calls
    assert_equal({}, calls.reject { |_key, count| count == 1 })
  end

  def test_nested_and_top_level_reads_share_only_matching_canonical_params
    calls = []
    original = { 'rows' => ['original'] }
    context = install_feature do |registry|
      lower = registry.feature('test.snapshot', :contract_version => 1)
      register_read(lower, LEAF) do |request|
        calls << request.params.fetch('n')
        original
      end
      first = registry.feature('test.first', :contract_version => 1, :requires => [lower.id])
      register_read(first, 'test.first.read') do |request|
        value = request.query(LEAF, 'n' => 1, 'object' => { 'x' => 1, 'y' => 2 })
        value.fetch('rows').first.replace('changed by first')
        original.fetch('rows')[0] = 'changed in handler source'
        value
      end
      second = registry.feature('test.second', :contract_version => 1, :requires => [lower.id])
      register_read(second, 'test.second.read') do |request|
        request.query(LEAF, 'object' => { 'y' => 2, 'x' => 1 }, 'n' => 1)
      end
      first.snapshot_section('test.first.section', :query => 'test.first.read')
      second.snapshot_section('test.second.section', :query => 'test.second.read')
      lower.snapshot_section("#{LEAF}.section", :query => LEAF, :params => {
        'n' => 1, 'object' => { 'y' => 2, 'x' => 1 }
      })
      lower.snapshot_section("#{CHILD}.section", :query => LEAF, :params => {
        'n' => 1.0, 'object' => { 'y' => 2, 'x' => 1 }
      })
    end
    outcomes = sections(context)
    assert_equal [1, 1.0], calls
    assert_equal ['changed by first'], outcomes.dig('test.first.section', 'value', 'rows')
    assert_equal ['original'], outcomes.dig('test.second.section', 'value', 'rows')
    assert_equal ['original'], outcomes.dig("#{LEAF}.section", 'value', 'rows')
    assert_equal ['changed in handler source'], outcomes.dig("#{CHILD}.section", 'value', 'rows')
  end

  def test_cached_descendants_replay_when_a_dependency_is_now_an_ancestor
    context = install_cycle([LEAF, CHILD, ROOT])
    outcomes = sections(context)
    assert_equal 'leaf', outcomes.dig("#{CHILD}.section", 'value', 'answer')
    assert_equal 'operation.query_cycle', outcomes.dig("#{ROOT}.section", 'value', 'answer')
  end

  def test_rescued_cycle_result_does_not_answer_an_independent_read
    context = install_cycle([ROOT, CHILD, LEAF])
    outcomes = sections(context)
    assert_equal 'operation.query_cycle', outcomes.dig("#{ROOT}.section", 'value', 'answer')
    assert_equal 'leaf', outcomes.dig("#{CHILD}.section", 'value', 'answer')
    assert_equal 'leaf', outcomes.dig("#{LEAF}.section", 'value', 'answer')
  end

  def test_a_projected_dependency_cannot_hide_a_cycle_in_the_enclosing_read
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, ROOT) do |request|
        request.params['leaf'] ? { 'answer' => 'leaf' } : request.query(CHILD)
      end
      register_read(scope, CHILD) do |request|
        engine = request.engine.projected(nil, :writable_kinds => [], :refusal_code => 'proposal.foreign_write')
        request.with(:engine => engine).query(ROOT, 'leaf' => true)
      rescue PhComposer::CodedError => error
        { 'answer' => error.code }
      end
      [CHILD, ROOT].each { |name| scope.snapshot_section("#{name}.section", :query => name) }
    end
    outcomes = sections(context)
    assert_equal 'leaf', outcomes.dig("#{CHILD}.section", 'value', 'answer')
    assert_equal 'operation.query_cycle', outcomes.dig("#{ROOT}.section", 'value', 'answer')
  end

  def test_a_standalone_read_cannot_answer_a_later_query_with_a_primed_memo
    outcomes = sections(install_memo([LEAF, ROOT]))
    assert_equal 'unprimed', outcomes.dig("#{LEAF}.section", 'value', 'hint')
    assert_equal 'primed', outcomes.dig("#{ROOT}.section", 'value', 'hint')
  end

  def test_a_primed_memo_result_cannot_answer_a_later_standalone_read
    outcomes = sections(install_memo([ROOT, LEAF]))
    assert_equal 'primed', outcomes.dig("#{ROOT}.section", 'value', 'hint')
    assert_equal 'unprimed', outcomes.dig("#{LEAF}.section", 'value', 'hint')
  end

  def install_memo(order)
    install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, ROOT) do |request|
        request.memo(:hint) { 'primed' }
        request.query(LEAF)
      end
      register_read(scope, LEAF) { |request| { 'hint' => request.memo(:hint) { 'unprimed' } } }
      order.each { |name| scope.snapshot_section("#{name}.section", :query => name) }
    end
  end

  def install_cycle(order)
    install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, ROOT) do |request|
        request.params['leaf'] ? { 'answer' => 'leaf' } : request.query(CHILD)
      end
      register_read(scope, CHILD) { |request| request.query(LEAF) }
      register_read(scope, LEAF) do |request|
        request.query(ROOT, 'leaf' => true)
      rescue PhComposer::CodedError => error
        { 'answer' => error.code }
      end
      order.each { |name| scope.snapshot_section("#{name}.section", :query => name) }
    end
  end

  def test_nested_result_failures_keep_each_boundary_message
    messages = []
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, LEAF) { [] }
      register_read(scope, CHILD) do |request|
        request.query(LEAF)
      rescue PhComposer::InternalError => error
        { 'message' => error.message }
      end
      scope.snapshot_section("#{CHILD}.section", :query => CHILD)
      scope.snapshot_section("#{LEAF}.section", :query => LEAF)
      scope.snapshot_section("#{ROOT}.section", :query => LEAF)
    end
    incident = lambda do |_event, error, _fields|
      messages << error.message
      'PHC-000000'
    end
    outcomes = PhComposer::Diagnostics.stub(:incident, incident) { sections(context) }
    assert_equal "#{LEAF} returned a result outside its schema.", outcomes.dig("#{CHILD}.section", 'value', 'message')
    assert_match(/\A#{Regexp.escape(LEAF)} returned a result outside its schema: .+/, messages.fetch(0))
    assert_equal 1, messages.length
    assert_equal 'operation.failed', outcomes.dig("#{LEAF}.section", 'code')
    assert_equal outcomes["#{LEAF}.section"], outcomes["#{ROOT}.section"]
  end

  def test_a_refused_nested_read_does_not_answer_the_next_caller
    attempts = 0
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      scope.code('test.refused', :description => 'A synthetic read refusal.')
      register_read(scope, LEAF, :refuses => ['test.refused']) do
        attempts += 1
        raise PhComposer::CodedError.new('test.refused', 'Try again.') if attempts == 1

        { 'rows' => [attempts] }
      end
      register_read(scope, CHILD, :refuses => ['test.refused']) { |request| request.query(LEAF) }
      register_read(scope, ROOT) { |request| request.query(LEAF) }
      [CHILD, ROOT, LEAF].each { |name| scope.snapshot_section("#{name}.section", :query => name) }
    end
    outcomes = sections(context)
    assert_equal 'test.refused', outcomes.dig("#{CHILD}.section", 'code')
    assert_equal [2], outcomes.dig("#{ROOT}.section", 'value', 'rows')
    assert_equal [2], outcomes.dig("#{LEAF}.section", 'value', 'rows')
    assert_equal 2, attempts
  end

  def test_busy_and_ungranted_builds_keep_dispatch_admission
    calls = []
    context = install_probe { |request| { 'offset' => (calls << request.params['offset']).last } }
    session = PhComposer::Sessions.find(context.session_id)
    assert_equal 'ok', sections(context).dig('test.snapshot.first', 'code')
    session.exclusive do
      assert_equal 'session.busy', sections(context).dig('test.snapshot.first', 'code')
    end
    assert_equal 'request.capability_denied', sections(connect(['view'])).dig('test.snapshot.first', 'code')
    assert_equal 'ok', sections(context).dig('test.snapshot.first', 'code')
    assert_equal [3, 4, 3, 4], calls
  end

  def test_a_warm_dependency_still_checks_owners_and_params
    calls = []
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      params = { 'type' => 'object', 'properties' => { 'count' => { 'type' => 'integer' } } }
      register_read(scope, LEAF, :params => params) { |request| { 'rows' => (calls << request.params['count']) } }
      scope.snapshot_section("#{LEAF}.section", :query => LEAF, :params => { 'count' => 1 })
      register_read(scope, ROOT) { |request| request.query(LEAF, 'count' => 'wrong') }
      scope.snapshot_section("#{ROOT}.section", :query => ROOT)
      stranger = registry.feature('test.stranger', :contract_version => 1)
      register_read(stranger, 'test.stranger.read', :refuses => ['operation.dependency_missing']) do |request|
        request.query(LEAF, 'count' => 1)
      end
      stranger.snapshot_section('test.stranger.section', :query => 'test.stranger.read')
    end
    outcomes = sections(context)
    assert_equal 'operation.dependency_missing', outcomes.dig('test.stranger.section', 'code')
    assert_equal 'params.invalid', outcomes.dig("#{ROOT}.section", 'code')
    assert_equal [1], calls
  end

  def test_only_plain_queries_in_the_build_share_results
    calls = 0
    retained = nil
    context = install_feature do |registry|
      scope = registry.feature('test.snapshot', :contract_version => 1)
      register_read(scope, LEAF) { { 'run' => (calls += 1) } }
      register_read(scope, ROOT) do |request|
        retained = request
        proposal = PhComposer::Operations::Proposal.new
        engine = request.engine.projected(proposal, :writable_kinds => [], :refusal_code => 'proposal.foreign_write')
        {
          'plain' => request.query(LEAF),
          'proposal' => request.with(:proposal => proposal).query(LEAF),
          'projected' => request.with(:engine => engine).query(LEAF),
          'public' => PhComposer::API.query(:context => context, :name => LEAF).fetch('value'),
          'plain_again' => request.query(LEAF)
        }
      end
      scope.snapshot_section("#{ROOT}.section", :query => ROOT)
    end
    assert_equal({
      'plain' => { 'run' => 1 }, 'proposal' => { 'run' => 2 }, 'projected' => { 'run' => 3 },
      'public' => { 'run' => 4 }, 'plain_again' => { 'run' => 1 }
    }, sections(context).dig("#{ROOT}.section", 'value'))
    assert_equal({ 'run' => 5 }, retained.query(LEAF))
  end
end
