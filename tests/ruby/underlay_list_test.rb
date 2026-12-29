# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/agent_reads"
require_relative "../support/underlay_drawings"

# Listing the underlays of a tall building (context/CONTRACTS.md, "Underlays"): an agent reads them in pages, each
# reply through the real executor at its real limit, and the panel reads them all at once.
class UnderlayListTest < PhComposerTestCase
  include UnderlayDrawings
  include AgentReads

  A = PhComposer::AgentAccess
  LIST = "#{PREFIX}.list".freeze
  PLACED = 100

  def setup
    super
    connect_underlays
    @executor = A::Executor.new(:tools => A::Tools::TABLE)
    issued = A::Tokens.issue(:capabilities => %w[read])
    @token = A::Tokens.snapshot.fetch(A::Tokens.digest(issued.fetch("token")))
  end

  def teardown
    FileUtils.rm_rf(@folder)
    super
  end

  def test_an_agent_reads_every_underlay_of_a_tall_building_a_page_at_a_time
    ids = Array.new(PLACED) { |index| placed_underlay("A-#{200 + index} South elevation, floor #{index + 1}") }
    unreadable = edge_group("Unreadable")
    unreadable.set_attribute(STORE.dictionary, STORE.key, "{not json")

    rows = rows_of(LIST, {}, "underlays", :pages => 2)
    assert_equal ids + [nil], rows.map { |row| row.fetch("id") }
    assert rows.first(PLACED).all? { |row| row.fetch("placed") && row.fetch("source_sha256") }
    assert_equal [[unreadable.persistent_id], false], rows.last.values_at("entity_path", "readable")
    assert_equal rows, whole.fetch("underlays"), "the panel's read is the same rows, all at once"
    assert_equal ids.first(3), completed(query(LIST, "limit" => 3)).fetch("underlays").map { |row| row.fetch("id") }
  end

  # Neither has an id of its own to resume from: the cursor names the Group.
  def test_a_page_can_end_on_an_unreadable_mark_and_between_two_copies_of_one_drawing
    id = placed_underlay("Plan")
    record = STORE.read(drawing(id))
    unreadable = edge_group("Unreadable")
    unreadable.set_attribute(STORE.dictionary, STORE.key, "{not json")
    copy = edge_group("Plan copy")
    STORE.write(copy, record)

    rows = rows_of(LIST, { "limit" => 1 }, "underlays", :pages => 3)
    assert_equal [id, nil, id], rows.map { |row| row.fetch("id") }
    assert_equal [drawing(id), unreadable, copy].map { |group| [group.persistent_id] },
                 rows.map { |row| row.fetch("entity_path") }
  end

  def test_a_page_after_a_change_starts_again_and_a_bad_limit_is_refused
    3.times { |index| placed_underlay("Plan #{index}") }
    cursor = completed(query(LIST, "limit" => 2)).fetch("next_cursor")
    assert_equal "Plan 2", completed(query(LIST, "cursor" => cursor)).dig("underlays", 0, "name")
    placed_underlay("Plan 3")
    assert_equal "query.cursor_expired", query(LIST, "cursor" => cursor).fetch("code")
    assert_equal "query.limit_invalid", query(LIST, "limit" => 0).fetch("code")
  end

  private

  def whole
    completed(API.query(:context => @context, :name => "#{PREFIX}.all"))
  end

  # A drawing marked where a script left it, with its source, then placed.
  def placed_underlay(name)
    group = edge_group(name)
    id = completed(invoke("#{PREFIX}.mark", "entity_path" => [group.persistent_id],
                                            "source" => { "file_name" => "#{name}.dwg",
                                                          "source_sha256" => "a" * 64 })).fetch("id")
    completed(invoke("#{PREFIX}.place", "id" => id, "kind" => "plan", "drawing_m" => [[0, 0], [9.144, 0]],
                                        "model_m" => [[0, 0, 3.2], [9.144, 0, 3.2]]))
    id
  end
end
