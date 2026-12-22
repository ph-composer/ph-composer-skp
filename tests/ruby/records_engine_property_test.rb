# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/record_fixtures"

# Seeded randomized property test for Records::Engine + ModelOperation:
# exercises create, update, user_data, foreign extension_data preservation, delete, Undo, and Redo
# against a pure shadow model, printing the seed on failure for deterministic replay.
class RecordsEnginePropertyTest < PhComposerTestCase
  include RecordFixtures

  DEFAULT_SEED = 20261218
  STEPS = 60
  FOREIGN_EXT = {
    "schema_version" => 7,
    "payload" => { "score" => 0.5, "notes" => ["a"] },
    "references" => [],
    "export_relevance" => "required"
  }.freeze

  def setup
    super
    @seed = Integer(ENV.fetch("PHC_PROP_SEED", DEFAULT_SEED))
    reset_state!(@seed)
  end

  def test_randomized_crud_user_data_and_undo_redo_match_shadow_model
    STEPS.times do |step|
      run_random_step(step)
      assert_matches_shadow!("step #{step} (seed=#{@seed})")
    end
  end

  def test_same_seed_replays_identical_ids_and_final_state
    reset_state!(42)
    20.times { |step| run_random_step(step) }
    first_shadow = deep_dup(@shadow)

    reset_state!(42)
    20.times { |step| run_random_step(step) }
    assert_equal first_shadow, @shadow
  end

  private

  def reset_state!(seed)
    @model = Sketchup::Model.new
    @id_seq = 0
    identity = lambda do |prefix|
      @id_seq += 1
      format("%<prefix>s_%<n>012d", :prefix => prefix, :n => @id_seq)
    end
    @engine = PhComposer::Records::Engine.new(@model, record_catalog, :identity => identity)
    @rng = Random.new(seed)
    @seq = 0
    @shadow = { :defs => {}, :parts => {} }
    @undo_stack = []
    @redo_stack = []
    seed_foreign_part!
  end

  def seed_foreign_part!
    def_id = "tdf_SEED00000001"
    part_id = "tpt_SEED00000001"
    store_record(@model, DEFINITION, "id" => def_id, "schema_version" => 1, "label" => "SeedDef")
    store_record(@model, PART,
                 "id" => part_id, "schema_version" => 1, "label" => "SeedPart",
                 "length_mm" => 500.0, "definition_id" => def_id,
                 "extension_data" => { "other.vendor" => deep_dup(FOREIGN_EXT) })
    @shadow[:defs][def_id] = { "values" => { "label" => "SeedDef" }, "user_data" => {}, "foreign" => false }
    @shadow[:parts][part_id] = {
      "values" => { "label" => "SeedPart", "length_mm" => 500.0, "definition_id" => def_id },
      "user_data" => {}, "foreign" => true
    }
  end

  def run_random_step(step)
    case pick_action
    when :create_def then op_create_def(step)
    when :create_part then op_create_part(step)
    when :update_part then op_update_part
    when :update_user_data then op_update_user_data(step)
    when :delete_part then op_delete_part
    when :delete_def then op_delete_def
    when :undo then op_undo
    when :redo then op_redo
    end
  end

  def pick_action
    actions = [:create_def]
    actions << :create_part unless @shadow[:defs].empty?
    actions.concat(%i[update_part update_user_data delete_part]) unless @shadow[:parts].empty?
    actions << :delete_def if unreferenced_def_ids.any?
    actions << :undo unless @undo_stack.empty?
    actions << :redo unless @redo_stack.empty?
    actions[@rng.rand(actions.length)]
  end

  def next_label(prefix)
    @seq += 1
    "#{prefix}_#{@seq}"
  end

  def push_history
    @undo_stack << deep_dup(@shadow)
    @redo_stack.clear
  end

  def commit_changes(name, changes)
    PhComposer::ModelOperation.perform(@model, name) { @engine.apply(changes) }
  end

  def op_create_def(step)
    push_history
    changes = PhComposer::Records::ChangeSet.new
    label = next_label("Def")
    user_data = step.even? ? { "note" => "s#{step}" } : {}
    id = @engine.propose_create("test.fixture.definition", changes,
                                :values => { "label" => label }, :user_data => user_data)
    commit_changes("CreateDef", changes)
    @shadow[:defs][id] = { "values" => { "label" => label }, "user_data" => user_data, "foreign" => false }
  end

  def op_create_part(step)
    push_history
    def_id = @shadow[:defs].keys.sort[@rng.rand(@shadow[:defs].size)]
    values = { "label" => next_label("Part"), "length_mm" => 100.0 + @rng.rand(900), "definition_id" => def_id }
    user_data = { "tag" => "t#{step}" }
    changes = PhComposer::Records::ChangeSet.new
    id = @engine.propose_create("test.fixture.part", changes, :values => values, :user_data => user_data)
    commit_changes("CreatePart", changes)
    @shadow[:parts][id] = { "values" => values, "user_data" => user_data, "foreign" => false }
  end

  def op_update_part
    push_history
    id = @shadow[:parts].keys.sort[@rng.rand(@shadow[:parts].size)]
    new_len = 200.0 + @rng.rand(1500)
    changes = PhComposer::Records::ChangeSet.new
    @engine.propose_update("test.fixture.part", id, changes, :values => { "length_mm" => new_len },
                                                             :expected_values => @shadow[:parts][id]["values"])
    commit_changes("UpdatePart", changes)
    @shadow[:parts][id]["values"]["length_mm"] = new_len
  end

  def op_update_user_data(step)
    push_history
    id = @shadow[:parts].keys.sort[@rng.rand(@shadow[:parts].size)]
    prev_user_data = @shadow[:parts][id]["user_data"]
    prev_ext = @shadow[:parts][id]["foreign"] ? { "other.vendor" => deep_dup(FOREIGN_EXT) } : {}
    next_user_data = { "tag" => "u#{step}", "count" => @rng.rand(50) }
    changes = PhComposer::Records::ChangeSet.new
    @engine.propose_metadata_update(
      "test.fixture.part", id, changes,
      { "reference" => {}, "user_data" => next_user_data,
        "expected_metadata" => { "user_data" => prev_user_data, "extension_data" => prev_ext } }
    )
    commit_changes("UpdateMetadata", changes)
    @shadow[:parts][id]["user_data"] = next_user_data
  end

  def op_delete_part
    push_history
    id = @shadow[:parts].keys.sort[@rng.rand(@shadow[:parts].size)]
    changes = PhComposer::Records::ChangeSet.new
    @engine.propose_delete("test.fixture.part", id, changes)
    commit_changes("DeletePart", changes)
    @shadow[:parts].delete(id)
  end

  def op_delete_def
    push_history
    id = unreferenced_def_ids[@rng.rand(unreferenced_def_ids.length)]
    changes = PhComposer::Records::ChangeSet.new
    @engine.propose_delete("test.fixture.definition", id, changes)
    commit_changes("DeleteDef", changes)
    @shadow[:defs].delete(id)
  end

  def op_undo
    assert @model.undo, "expected Model#undo to succeed (seed=#{@seed})"
    @redo_stack << deep_dup(@shadow)
    @shadow = @undo_stack.pop
  end

  def op_redo
    assert @model.redo, "expected Model#redo to succeed (seed=#{@seed})"
    @undo_stack << deep_dup(@shadow)
    @shadow = @redo_stack.pop
  end

  def unreferenced_def_ids
    used = @shadow[:parts].values.map { |entry| entry["values"].fetch("definition_id") }
    @shadow[:defs].keys.sort - used
  end

  def assert_matches_shadow!(context)
    assert_kind_matches!("test.fixture.definition", @shadow[:defs], context)
    assert_kind_matches!("test.fixture.part", @shadow[:parts], context)
  end

  def assert_kind_matches!(kind_id, expected_map, context)
    actual_ids = @engine.ids(kind_id).sort
    assert_equal expected_map.keys.sort, actual_ids, "#{context}: #{kind_id} IDs mismatch"
    actual_ids.each do |id|
      stored = @engine.find(kind_id, id)
      view = @engine.view(kind_id, stored)
      assert_equal expected_map[id]["values"], view.fetch("values"), "#{context}: #{kind_id} #{id} values"
      assert_equal expected_map[id]["user_data"], view.fetch("user_data"), "#{context}: #{kind_id} #{id} user_data"
      if expected_map[id]["foreign"]
        assert_equal FOREIGN_EXT, stored.dig("extension_data", "other.vendor"),
                     "#{context}: #{kind_id} #{id} foreign extension_data"
      end
    end
  end

  def deep_dup(obj)
    PhComposer::DeepCopy.call(obj)
  end
end
