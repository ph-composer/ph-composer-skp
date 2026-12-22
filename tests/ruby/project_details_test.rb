# frozen_string_literal: true

require_relative "../test_helper"

# The Model's project details (context/CONTRACTS.md, "Project details"): one settings dictionary of names and
# contact details that leaves with the export and shows nowhere else. SECRETS holds one invented value per field,
# so a test can look for any of the text ones; the year and Owner = Client are not text.
class ProjectDetailsTest < PhComposerTestCase
  include FixtureFiles

  PREFIX = "ph_composer.project"
  DETAILS = PhComposer::Project::Details
  X = PhComposer::Project::DetailsExport
  Export = PhComposer::Export
  AgentAccess = PhComposer::AgentAccess
  # The fields and their limit, which the panel module and the Python section hold their own lists to.
  FIELDS = File.join(TESTS_ROOT, "fixtures", "project", "fields.json")
  SECRETS = DETAILS::FIELDS.to_h { |field| [field, "Zzyzx #{field.tr('_', ' ')}"] }
                           .merge(DETAILS::YEAR => 1931, DETAILS::OWNER_IS_CLIENT => true).freeze

  def setup
    super
    PhComposer.compose unless PhComposer::Registry.installed?(PREFIX)
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_a_new_model_reads_every_field_null_without_writing
    assert_equal DETAILS::DEFAULTS, details
    assert_nil DETAILS::SETTINGS.store.read(@model)
    refute @model.modified?
  end

  # Only what the pinned PHX writes to METr and WUFI-Passive (tests/python/test_project_phx_round_trip.py).
  def test_the_building_and_its_owner_have_no_phone_or_email
    address = %w[name street city post_code]
    contact = address + %w[telephone email]

    assert_equal({ "project" => %w[name], "building" => address + %w[year_constructed], "client" => contact,
                   "owner" => address + %w[is_client], "designer" => contact + %w[license_number] },
                 DETAILS::PARTIES.transform_values(&:fields))
    write_or_compare(FIELDS, "fields" => DETAILS::FIELDS, "max_length" => DETAILS::MAX_LENGTH)
  end

  def test_an_update_sets_the_fields_given_in_one_undo_step_and_answers_no_value
    operations = @model.operations.length

    result = update("client_name" => SECRETS["client_name"], "building_city" => SECRETS["building_city"])

    assert_equal "committed", result.fetch("effect")
    assert_equal({ "entered" => %w[building_city client_name] }, result.fetch("value"))
    refute_includes JSON.generate(result), "Zzyzx"
    assert_equal [["Change Project Details", :committed]],
                 @model.operations.drop(operations).map { |row| row.values_at(0, 2) }
    assert_equal SECRETS.slice("client_name", "building_city"), details.compact
    @model.undo
    assert_empty details.compact
    @model.redo
    assert_equal ["building_city"], update("client_name" => nil).dig("value", "entered")
  end

  def test_a_stale_or_unmatched_expected_value_refuses_and_writes_nothing
    update("client_name" => "First")

    stale = update({ "client_name" => "Second" }, { "client_name" => nil })
    unmatched = update({ "client_name" => "Second" }, { "owner_name" => nil })

    assert_equal %w[target.changed validation.failed], [stale, unmatched].map { |result| result.fetch("code") }
    assert_equal "validation.failed", update({}, {}).fetch("code")
    assert_equal "First", details.fetch("client_name")
  end

  # A file location in the HBJSON refuses the whole export, so one is refused here instead.
  def test_a_value_the_export_could_not_carry_refuses_without_repeating_it
    { "/Users/zzyzx/Project" => "file location", "Zzyzx\nStreet" => "control character", "   " => "blank" }
      .each do |text, reason|
        result = update("building_name" => text)

        assert_equal "validation.failed", result.fetch("code"), reason
        assert_includes result.fetch("message"), reason
        assert_includes result.fetch("message"), "Nothing was written."
        refute_match(/zzyzx/i, JSON.generate(result))
      end
    assert_equal %w[params.invalid] * 2, ["", "x" * 201].map { |text| update("building_name" => text).fetch("code") }
    assert_nil DETAILS::SETTINGS.store.read(@model)
    assert_equal "committed", update("building_name" => "12/14 Example St & Co., Zoë's House").fetch("effect")
  end

  # The year is a whole number of four digits, and Owner = Client is true or not entered: false would read as entered.
  def test_the_year_and_owner_is_client_take_only_their_own_values
    [{ DETAILS::YEAR => "1931" }, { DETAILS::YEAR => 999 }, { DETAILS::YEAR => 19_310 },
     { DETAILS::OWNER_IS_CLIENT => false }, { DETAILS::OWNER_IS_CLIENT => "yes" }].each do |values|
      refute_equal "committed", update(values).fetch("effect", nil), values.inspect
    end
    assert_nil DETAILS::SETTINGS.store.read(@model)

    result = update(SECRETS.slice(DETAILS::YEAR, DETAILS::OWNER_IS_CLIENT))

    assert_equal "committed", result.fetch("effect")
    assert_equal [DETAILS::YEAR, DETAILS::OWNER_IS_CLIENT], result.dig("value", "entered")
    assert_equal SECRETS.slice(DETAILS::YEAR, DETAILS::OWNER_IS_CLIENT), details.compact
  end

  def test_the_export_record_holds_the_entered_fields_and_a_model_with_none_leaves_no_record
    assert_empty records

    update(SECRETS.slice("client_email", "owner_name"))

    assert_equal [{ "id" => "Project" }.merge(SECRETS.slice("client_email", "owner_name"))], records
  end

  def test_unreadable_details_block_the_export_and_its_preflight
    store = DETAILS::SETTINGS.store
    @model.set_attribute(store.dictionary, store.key, '{"client_name":["Zzyzx"]}')

    assert_equal "record.unreadable", assert_raises(Export::Blocked) { records }.code
    finding = query("export_preflight").fetch("findings").first
    assert_equal ["record.unreadable", true], finding.values_at("code", "blocks_export")
    refute_includes JSON.generate(finding), "Zzyzx"
    @model.set_attribute(store.dictionary, store.key, 42)
    assert_equal "record.unreadable", assert_raises(Export::Blocked) { records }.code
    assert_equal "record.unreadable", query("export_preflight").fetch("findings").first.fetch("code")
  end

  # The report's text names fields. Its file embeds the result, and so the canonical HBJSON, as for every run.
  def test_the_report_file_holds_the_details_only_in_its_embedded_hbjson
    result = { "schema_version" => 1, "run_id" => "project", "state" => "complete",
               "summary" => { "objects" => 1, "unavailable" => 0, "findings" => 0, "publishable" => true },
               "sections" => [], "findings" => [],
               "canonical_model" => { "hbjson" => JSON.generate("properties" => { "team" => SECRETS["client_name"] }),
                                      "rooms" => 1, "faces" => 6, "surface_pairs" => 0 },
               X::SECTION => { "fields_written" => ["client_name"] } }

    html = Export::Report.render(result)

    text, embedded = html.split(%(<script id="#{Export::Report::RESULT_ELEMENT_ID}"), 2)
    assert_includes text, "<td>Client</td><td>Name</td>"
    refute_match(/zzyzx/i, text)
    assert_match(/Zzyzx client name/, embedded)
  end

  def test_the_report_names_the_fields_written_and_shows_no_value
    written = report("fields_written" => %w[building_name client_name client_post_code])

    assert_includes written, "<td>Client</td><td>Name, postal code</td>"
    assert_includes written, "<td>Owner</td><td>Nothing entered</td>"
    assert_includes written, Export::ReportHtml.h(X::WRITTEN)
    assert_includes report("fields_written" => %w[project_name]), "<td>Project</td><td>Name</td>"
    assert_includes X::WRITTEN, "except the project name"
    assert_includes report("fields_written" => []), Export::ReportHtml.h(X::NONE_ENTERED)
    assert_empty report({})
    problem = assert_raises(PhComposer::CodedError) do
      Export::Privacy.send(:check, { "client_name" => "Zzyzx" }, { "fields_written" => nil }, "result")
    end
    assert_equal "export.privacy_undeclared", problem.code
  end

  # Every read a read-only agent can make with no arguments, every general tool and everything PH-Composer writes
  # down or sends about itself, after every field was set and one refusal was made. The one place that
  # answers the values is the query named for them.
  def test_only_the_query_named_for_them_answers_the_details
    update(SECRETS)
    update({ "client_name" => "Zzyzx refused" }, { "client_name" => "Zzyzx stale" })
    reader = read_only_token
    queries = PhComposer::Registry.current.queries.values.select { |row| row.examples.include?({}) }.map(&:name)
    named = "#{PREFIX}.details.get"
    assert_includes queries, named

    answers = (queries - [named]).to_h { |name| [name, call(reader, "query", "name" => name)] }
    %w[discover context export_preflight].each { |tool| answers[tool] = call(reader, tool) }
    answers["describe get"] = call(reader, "describe", "name" => named)
    answers["describe update"] = call(reader, "describe", "name" => "#{PREFIX}.details.update")
    clear = { "values" => { "client_name" => nil }, "expected_values" => SECRETS.slice("client_name") }
    answers["preview"] = call(reader, "preview", "name" => "#{PREFIX}.details.update", "params" => clear)
    answers["log"] = PhComposer::Diagnostics.tail
    answers["support report"] = PhComposer::SupportReport.capture
    answers["feedback"] = PhComposer::Feedback.context("request_id" => "feedback:1", "active_tab" => "climate",
                                                       "preview" => true)
    answers["outcomes"] = PhComposer::API.outcomes(:context => @context)
    answers.each { |place, answer| refute_match(/zzyzx/i, JSON.generate(answer), place) }

    asked = call(reader, "query", "name" => named)
    assert_equal SECRETS, asked.dig("structuredContent", "value")
  end

  def test_a_read_only_agent_cannot_change_them
    denied = AgentAccess::Executor.new(:tools => AgentAccess::Tools::TABLE)
                                  .call(read_only_token, "invoke",
                                        "session" => @session.id, "name" => "#{PREFIX}.details.update",
                                        "expected_revision" => @session.revision,
                                        "params" => { "values" => { "client_name" => "X" },
                                                      "expected_values" => { "client_name" => nil } })

    assert denied["isError"]
    assert_nil DETAILS::SETTINGS.store.read(@model)
  end

  private

  def read_only_token
    issued = AgentAccess::Tokens.issue(:capabilities => ["read"])
    AgentAccess::Tokens.snapshot.fetch(AgentAccess::Tokens.digest(issued.fetch("token")))
  end

  def call(token, tool, arguments = {})
    scoped = AgentAccess::Tools::TABLE.fetch(tool).session ? { "session" => @session.id }.merge(arguments) : arguments
    AgentAccess::Executor.new(:tools => AgentAccess::Tools::TABLE).call(token, tool, scoped)
  end

  def records
    PhComposer::Export::Collection.build(@model, :run_id => "project", :contributors => [X::SECTION])
                                  .document.dig("sections", X::SECTION, "records")
  end

  def report(fields)
    contributor = PhComposer::Registry.current.export_contributors.fetch(X::SECTION)
    X.report(Export::ResultView.new({ X::SECTION => fields }, contributor), "SI").join
  end

  def details
    query("details.get")
  end

  def query(name)
    PhComposer::API.query(:context => @context, :name => "#{PREFIX}.#{name}").fetch("value")
  end

  # `expected` defaults to what the Model holds now for the fields given.
  def update(values, expected = details.slice(*values.keys))
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => "#{PREFIX}.details.update",
                           :params => { "values" => values, "expected_values" => expected },
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end
end
