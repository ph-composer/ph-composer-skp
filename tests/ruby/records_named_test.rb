# frozen_string_literal: true

require_relative "../test_helper"

# Engine#named, the read a unique-name check takes: the records of a kind holding a name, as a change set leaves
# them, checked as `find` checks them, with the stored ones read once per change set.
class RecordsNamedTest < PhComposerTestCase
  R = PhComposer::Records

  # A store that counts its reads, to show the stored records are read once per change set.
  class CountingStore < R::DictionaryStore
    attr_accessor :reads

    def read(model, id)
      self.reads = reads.to_i + 1
      super
    end
  end

  NAMED = R::RecordKind.new(
    :id => "test.named.item", :label => "Test item", :schema_version => 1, :id_prefix => "tni",
    :store => CountingStore.new("test.named.item"),
    :fields => [R::Field.new(:key => "name", :schema => { "type" => "string", "minLength" => 1 }, :required => true)]
  )

  def setup
    super
    @model = Sketchup::Model.new
    @engine = R::Engine.new(@model, R::Catalog.new(:kinds => [NAMED], :extensions => []))
    NAMED.store.reads = 0
  end

  def stored(id, name)
    NAMED.store.write(@model, { "id" => id, "schema_version" => 1, "name" => name })
    id
  end

  def named(name, change_set = nil)
    @engine.named(NAMED.id, name, :change_set => change_set).map { |row| row.fetch("id") }.sort
  end

  def test_stored_names_match_without_outer_space_or_case
    first = stored("tni_AAAAAAAAAAAA", "Mineral Wool")
    stored("tni_BBBBBBBBBBBB", "Board")

    assert_equal [first], named("  mineral wool ")
    assert_empty named("Wool")
    error = assert_raises(PhComposer::CodedError) do
      R::Names.unique!("MINERAL WOOL", @engine.named(NAMED.id, "MINERAL WOOL"))
    end
    assert_equal "validation.failed", error.code
    R::Names.unique!("Mineral wool", @engine.named(NAMED.id, "Mineral wool"), :except => first)
  end

  def test_through_a_change_set_a_staged_name_is_taken_and_a_renamed_or_deleted_one_is_free
    renamed = stored("tni_AAAAAAAAAAAA", "First")
    deleted = stored("tni_BBBBBBBBBBBB", "Second")
    changes = R::ChangeSet.new
    created = @engine.propose_create(NAMED.id, changes, :values => { "name" => "Third" })

    assert_equal [created], named("third", changes)
    @engine.propose_update(NAMED.id, renamed, changes, :values => { "name" => "Fourth" })
    @engine.propose_delete(NAMED.id, deleted, changes)

    assert_empty named("First", changes)
    assert_empty named("Second", changes)
    assert_equal [renamed], named("fourth", changes)
    assert_equal [renamed], named("First"), "with no change set, the stored records alone"
  end

  def test_a_restaged_write_moves_its_name
    changes = R::ChangeSet.new
    created = @engine.propose_create(NAMED.id, changes, :values => { "name" => "Draft" })
    assert_equal [created], named("draft", changes)

    changes.restage(NAMED.id, created, :after => changes.find(NAMED.id, created).after.merge("name" => "Final"))

    assert_empty named("draft", changes)
    assert_equal [created], named("final", changes)
  end

  def test_a_projection_reads_names_through_its_change_set
    stored("tni_AAAAAAAAAAAA", "First")
    changes = R::ChangeSet.new
    projected = @engine.projected(changes, :writable_kinds => [NAMED.id], :refusal_code => "proposal.foreign_write")
    created = projected.propose_create(NAMED.id, changes, :values => { "name" => "Second" })

    assert_equal [created], projected.named(NAMED.id, "second").map { |row| row.fetch("id") }
    assert_equal 1, projected.named(NAMED.id, "first").length
    assert_raises(PhComposer::InternalError) { projected.named(NAMED.id, "first", :change_set => R::ChangeSet.new) }
  end

  def test_skip_unreadable_leaves_an_unreadable_record_out
    NAMED.store.write(@model, { "id" => "tni_AAAAAAAAAAAA", "schema_version" => 1, "name" => "" })
    stored("tni_BBBBBBBBBBBB", "Kept")
    changes = R::ChangeSet.new
    changes.put(NAMED.id, :before => nil, :after => { "id" => "tni_CCCCCCCCCCCC", "schema_version" => 1 })

    assert_equal ["tni_BBBBBBBBBBBB"],
                 @engine.named(NAMED.id, "kept", :change_set => changes, :skip_unreadable => true).map { |row|
                   row.fetch("id")
                 }
    assert_equal "record.unreadable", assert_raises(PhComposer::CodedError) { named("kept", changes) }.code
  end

  def test_an_unreadable_record_refuses_unless_the_change_set_stages_it_again
    broken = "tni_AAAAAAAAAAAA"
    NAMED.store.write(@model, { "id" => broken, "schema_version" => 1, "name" => "" })
    changes = R::ChangeSet.new

    error = assert_raises(PhComposer::CodedError) { named("Anything", changes) }
    assert_equal "record.unreadable", error.code
    changes.put(NAMED.id, :before => @engine.raw_read(NAMED.id, broken),
                          :after => { "id" => broken, "schema_version" => 1, "name" => "Mended" })

    assert_equal [broken], named("mended", changes)
  end

  def test_the_stored_records_are_read_once_for_every_name_checked_through_one_change_set
    10.times { |index| stored(format("tni_%012d", index), "Item #{index}") }
    changes = R::ChangeSet.new

    10.times do |index|
      R::Names.unique!("New #{index}", @engine.named(NAMED.id, "New #{index}", :change_set => changes))
      @engine.propose_create(NAMED.id, changes, :values => { "name" => "New #{index}" })
    end

    assert_equal 10, NAMED.store.reads
    assert_equal 1, named("new 3", changes).length
    assert_equal 10, NAMED.store.reads
  end
end
