# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outside_contributor"
require "tmpdir"
require "digest"

class ExportTasksTest < PhComposerTestCase
  include OutsideContributor

  OWNER = PhComposer::Export::Tasks::Owner.new("test-owner", -> { true })
  class Runtime
    attr_reader :document, :stopped, :exporter

    def initialize(&callback)
      @callback = callback
    end

    def start; end

    def translate(id, document, exporter: nil)
      @id = id
      @document = document
      @exporter = exporter
    end

    def exported(document)
      @callback.call("runtime.exported", "request_id" => @id, "exporter" => document)
    end

    def stop
      @stopped = true
    end

    # What the translator returns when the model as a whole is refused: a failure and no finding.
    def stopped_whole(detail)
      @callback.call("runtime.translation", "request_id" => @id, "result" => {
        "schema_version" => 1, "run_id" => @id, "state" => "failed",
        "summary" => { "objects" => 2, "unavailable" => 0, "findings" => 0, "publishable" => false },
        "sections" => [], "findings" => [],
        "failure" => { "stage" => "assembly", "code" => "payload.contract", "detail" => detail }
      })
    end

    def blocked(canonical: nil)
      result = {
        "schema_version" => 1, "run_id" => @id, "state" => "complete_with_findings",
        "summary" => { "objects" => 0, "unavailable" => 1, "findings" => 1, "publishable" => false },
        "sections" => [], "failure" => nil,
        "findings" => [{ "code" => "object.unavailable", "section" => "fixture",
                         "object_id" => "zone", "message" => "Choose an authored construction.",
                         "blocks_export" => true }]
      }
      result["canonical_model"] = canonical if canonical
      @callback.call("runtime.translation", "request_id" => @id, "result" => result)
    end

    def close
      @callback.call("runtime.closed", {})
    end

    def ready
      @callback.call("runtime.ready", {})
    end

    def failure(error)
      @callback.call("runtime.translation", "request_id" => @id, "error" => error)
    end

    def success
      success_with({ "type" => "Model", "rooms" => [] })
    end

    def success_with(model, findings: [])
      @callback.call("runtime.translation", "request_id" => @id, "result" => {
        "schema_version" => 1, "run_id" => @id, "state" => "complete",
        "summary" => { "objects" => 0, "unavailable" => 0, "findings" => findings.length, "publishable" => true },
        "sections" => [], "failure" => nil, "findings" => findings,
        "canonical_model" => { "hbjson" => JSON.generate(model),
                               "rooms" => 0, "faces" => 0, "surface_pairs" => 0 }
      })
    end
  end

  # Deferred feature work that commits once when the session settles, as deferred protection does.
  class DeferredCommit
    def initialize(session)
      @session = session
      @pending = true
    end

    def settle
      @session.outside_commit if @pending
      @pending = false
    end
  end

  def setup
    super
    @directory = Dir.mktmpdir("phc-export-task-")
    @session = PhComposer::Sessions.for(Sketchup.active_model)
    @tasks = PhComposer::Export::Tasks.for(@session)
    @factory = ->(&callback) { @runtime = Runtime.new(&callback) }
    @destination = File.join(@directory, "test.hbjson")
    exportable_zone
  end

  def teardown
    @tasks.detach
    FileUtils.remove_entry(@directory)
    super
  end

  def test_tasks_are_pollable_detached_and_can_cancel_before_collection_without_boot
    task = start
    task["stage"] = "tampered"
    assert_equal "queued", @tasks.status(task.fetch("task_id"), OWNER).fetch("stage")
    refute @tasks.status(task.fetch("task_id"), OWNER).key?("exporter"), "an HBJSON-only task names no exporter"
    result = @tasks.cancel(task.fetch("task_id"), OWNER)
    drain

    assert_equal "cancelled", result.dig("outcome", "status")
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  def test_edit_context_and_selection_do_not_invalidate_but_content_changes_do
    task = start
    @session.model.active_path = []
    @session.model.selection.add(Sketchup::Face.new(99))
    drain
    assert_equal "translating", @tasks.status(task.fetch("task_id"), OWNER).fetch("stage")

    @session.model.start_operation("External edit")
    @session.model.set_attribute("test", "value", 1)
    @session.model.commit_operation
    @runtime.blocked
    assert_equal "export.model_changed", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code")
    assert @runtime.stopped
    assert_empty Dir.children(@directory)
  end

  def test_native_edit_path_commit_is_navigation_but_the_preceding_content_commit_is_not
    group = Sketchup::Group.new(900, Sketchup::Entities.new([]))
    @session.model.entities << group
    initial = @session.export_generation
    @session.host_event(:transaction_committed)
    assert_equal initial + 1, @session.export_generation
    @session.model.instance_variable_set(:@active_path, [group])
    @session.host_event(:transaction_committed)
    @session.host_event(:active_path_changed)
    assert_equal initial + 1, @session.export_generation
    @session.host_event(:transaction_committed)
    assert_equal initial + 2, @session.export_generation
  end

  # The aggregate preflight lists such a refusal and goes on; a run stops on it. Extraction reads no Zone record on
  # a component, so it alone would write a file that says nothing of this one.
  def test_a_zone_record_on_a_component_that_cannot_be_read_fails_the_run_before_translation
    component = Sketchup::ComponentInstance.new(200, Sketchup::ComponentDefinition.new(Sketchup::Entities.new))
    @session.model.entities << component
    { "record.unreadable" => "{", "validation.failed" => '{"id":1}' }.each do |code, text|
      component.set_attribute("ph_composer.zone", "record", text)
      task = start
      drain
      assert_equal ["failed", code], status(task).fetch("outcome").values_at("status", "code")
      assert_nil @runtime
      assert_empty Dir.children(@directory)
    end
  end

  # Extraction reads Zones on Groups only, so the run stops on the preflight's own row; otherwise the file would
  # leave this Zone out and say nothing of it.
  def test_a_zone_made_a_component_refuses_the_run_before_translation
    component = Sketchup::ComponentInstance.new(200, Sketchup::ComponentDefinition.new(Sketchup::Entities.new))
    @session.model.entities << component
    write_managed_zone(component, :id => "zon_#{'B' * 12}", :name => "Lobby", :building_segment => "Main")
    task = start
    drain

    outcome = status(task).fetch("outcome")
    assert_equal %w[refused export.blocked none], outcome.values_at("status", "code", "effect")
    assert_equal [["zone.component", "zon_#{'B' * 12}", true]],
                 outcome.fetch("findings").map { |row| row.values_at("code", "object_id", "blocks_export") }
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  # Whatever the code and whoever contributes it, `blocks_export` alone stops the run: extraction knows nothing of
  # this one. The same row as a warning lets it go on.
  def test_any_contributors_blocking_finding_refuses_the_run
    row = { "code" => "outside.not_ready", "section" => "outside.probe.export", "object_id" => "out_1",
            "message" => +"The probe is not ready.", "blocks_export" => true }
    blocking = PhComposer::DeepCopy.call(row)
    outside_contributor { { "findings" => [row], "repairs" => [] } }
    task = start
    drain
    outcome = status(task).fetch("outcome")
    assert_equal ["refused", "export.blocked", [blocking]], outcome.values_at("status", "code", "findings")
    row["message"].replace("Reused by its contributor.")
    assert_equal [blocking], status(task).dig("outcome", "findings"), "an ended task keeps its own copy"
    assert_nil @runtime
    assert_empty Dir.children(@directory)

    row["blocks_export"] = false
    task = start
    drain
    assert_equal "translating", status(task).fetch("stage")
  end

  # A warning the preflight showed is in the report and the run summary's count too, once even when the
  # translation reports the same condition on the same object (W-119: preflight listed four, the report none).
  def test_preflight_warnings_reach_the_report_and_the_findings_count
    context = PhComposer::API.connect(:session_id => @session.id, :capabilities => %w[read model_write export])
    material = PhComposer::API.invoke(
      :context => context, :name => "ph_composer.assemblies.materials.create",
      :params => { "values" => { "name" => "Mineral wool", "conductivity_w_mk" => 0.035 } },
      :request => { "sequence" => 1, "expected_revision" => @session.revision }
    ).dig("value", "id")
    warning = beside_the_zone(PhComposer::Export.preflight_warnings(@session)).first
    assert_equal ["material.thermal_mass_defaulted", material, false],
                 warning.values_at("code", "object_id", "blocks_export")
    shown = PhComposer::Export.preflight_warnings(@session).length

    task = start
    drain
    @runtime.success
    drain
    result = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "result")
    assert_equal ["complete_with_findings", shown], [result.fetch("state"), result.dig("summary", "findings")]
    assert_equal shown, result.fetch("findings").length
    assert_equal [warning.slice("code", "section", "object_id", "message", "blocks_export")],
                 beside_the_zone(result.fetch("findings"))
    report = File.read(PhComposer::Export::ArtifactPair.report_path(@destination))
    assert_includes report, PhComposer::Export::ReportHtml.h(warning.fetch("message"))

    reported = warning.slice("code", "section", "object_id").merge("message" => "Translated.", "blocks_export" => false)
    task = start(:replace => true)
    drain
    @runtime.success_with({ "type" => "Model", "rooms" => [] }, :findings => [reported])
    drain
    result = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "result")
    assert_equal [reported], beside_the_zone(result.fetch("findings"))
  end

  # A finding about an exporter's file alone (here, the METr blocker of a Model with no climate) is not one of
  # the HBJSON export's warnings, so its report leaves it out.
  def test_a_finding_about_an_exporters_file_alone_is_not_an_hbjson_warning
    context = PhComposer::API.connect(:session_id => @session.id, :capabilities => %w[read])
    missing = PhComposer::API.export_preflight(:context => context).dig("value", "findings")
                             .find { |row| row["code"] == "climate.missing" }
    assert_equal [false, %w[metr wufi]], missing.values_at("blocks_export", "exporters")
    refute_includes PhComposer::Export.preflight_warnings(@session).map { |row| row.fetch("code") }, "climate.missing"
  end

  # A preflight lists a repeated condition once per part (one row per unassigned Layer-Segment of an
  # Assembly); the report lists it once per code and object.
  def test_repeated_preflight_warnings_for_one_object_are_listed_once
    warning = { "code" => "assembly.segment_unassigned", "section" => "fixture", "object_id" => "asm_1",
                "message" => "A Layer-Segment has no Material.", "blocks_export" => false }
    task = start
    PhComposer::Export.stub(:preflight_warnings, [warning, warning.dup]) { drain }
    @runtime.success
    drain

    result = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "result")
    assert_equal [warning], beside_the_zone(result.fetch("findings"))
  end

  # Leaving a preflight's warnings out is the defect above, so a preflight that cannot answer fails the run
  # before translation and nothing is written.
  def test_a_preflight_that_raises_fails_the_run_and_writes_nothing
    task = start
    broken = ->(*) { raise PhComposer::InternalError, "Preflight broke." }
    PhComposer::Export.stub(:preflight_warnings, broken) { drain }

    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    assert_equal %w[failed export.failed], outcome.values_at("status", "code")
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  # Neither is a StandardError, and nothing else would end the task: the timer that raised has already fired.
  def test_a_tick_or_a_report_that_raises_a_script_error_fails_the_run_and_writes_nothing
    findings = -> { { "findings" => [], "repairs" => [] } }
    outside_contributor { findings.call }
    findings = -> { raise LoadError, "/Users/example/private" }
    task = start
    drain
    assert_failed_without_a_pair(task)
    assert_nil @runtime

    findings = -> { { "findings" => [], "repairs" => [] } }
    task = start
    drain
    PhComposer::Export::Report.stub(:render, ->(*_args, **_options) { raise NotImplementedError }) do
      @runtime.success
      drain
    end
    assert_failed_without_a_pair(task)
    assert @runtime.stopped
  end

  def test_blocking_results_keep_findings_and_write_no_pair
    task = start
    drain
    @runtime.blocked
    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")

    assert_equal %w[refused export.blocked none], outcome.values_at("status", "code", "effect")
    assert_equal "Choose an authored construction.", outcome.dig("findings", 0, "message")
    assert @runtime.stopped
    assert_empty Dir.children(@directory)
    assert_empty @session.model.operations
  end

  # The panel lists the outcome's findings and the report its result's, and "Resolve the blocking findings" needs one.
  def test_a_run_refused_as_a_whole_lists_why_in_its_findings_and_report
    task = start
    drain
    @runtime.stopped_whole("Ventilation System 'ERV-1' differs on HB Rooms Zone A and Zone B.")
    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")

    assert_equal %w[refused export.blocked], outcome.values_at("status", "code")
    row = outcome.fetch("findings").first
    assert_equal ["payload.contract", "canonical_model", nil, true],
                 row.values_at("code", "section", "object_id", "blocks_export")
    assert_match(/The model could not be written: .*ERV-1.*Zone A and Zone B/, row.fetch("message"))
    assert_match(/ERV-1.*Zone A and Zone B/, outcome.dig("value", "report_html"))
    assert_equal outcome.fetch("findings").length, outcome.dig("value", "result", "summary", "findings")
  end

  def test_a_blocked_run_with_partial_output_carries_no_hbjson_in_its_report
    task = start
    drain
    @runtime.blocked(:canonical => { "hbjson" => JSON.generate("type" => "Model", "rooms" => [],
                                                               "identifier" => "PARTIAL-MODEL-BYTES"),
                                     "rooms" => 1, "faces" => 0, "surface_pairs" => 0 })
    html = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "report_html")
    refute_includes html, "PARTIAL-MODEL-BYTES"
  end

  def test_a_publishable_result_with_no_model_is_reported_as_not_created
    result = { "schema_version" => 1, "run_id" => "run", "state" => "complete",
               "summary" => { "objects" => 0, "unavailable" => 0, "findings" => 0, "publishable" => true },
               "sections" => [], "findings" => [], "failure" => nil }
    html = PhComposer::Export::Report.render(result)
    assert_includes html, "<h1>Export not created</h1>"
    assert_includes html, PhComposer::Export::Report::BLOCKED_LINE
  end

  def test_a_blocked_run_carries_its_report_labelled_as_writing_no_model
    task = start
    drain
    @runtime.blocked
    html = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "report_html")
    assert_includes html, "<h1>Export not created</h1>"
    assert_includes html, PhComposer::Export::Report::BLOCKED_LINE
    assert_empty Dir.children(@directory), "nothing is written beside the destination"
  end

  def test_a_blocked_run_with_partial_canonical_output_never_returns_bytes_in_status
    task = start
    drain
    @runtime.blocked(:canonical => { "hbjson" => JSON.generate("type" => "Model", "rooms" => []),
                                     "rooms" => 1, "faces" => 6, "surface_pairs" => 0 })
    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    refute outcome.dig("value", "result", "canonical_model").key?("hbjson")
    assert_equal 1, outcome.dig("value", "result", "canonical_model", "rooms")
    assert_equal outcome, @tasks.latest(OWNER).fetch("outcome")
    assert_equal 1, beside_the_zone(outcome.fetch("findings")).length
    assert_empty Dir.children(@directory)
  end

  def test_runtime_close_finishes_and_model_close_cancels_and_tears_down
    task = start
    drain
    @runtime.close
    assert_equal "runtime.closed", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code")
    assert @runtime.stopped

    start
    drain
    @session.model.close
    UI.run_timer(UI.timer_intervals.find { |_id, interval| interval == 0.2 }.first)
    drain
    assert @runtime.stopped
    assert_nil @tasks.latest(OWNER)
    assert_empty Dir.children(@directory)
  end

  # Every runtime window is kept until SketchUp quits (KeptDialogs), so a run's window must not keep its Model.
  def test_a_closed_models_session_is_freed_after_repeated_exports
    freeable = ObjectSpace::WeakMap.new
    # In a fiber, so nothing is left on this stack that refers to the session.
    Fiber.new do
      model = Sketchup::Model.new
      session = PhComposer::Sessions.for(model)
      exportable_zone(:model => model)
      tasks = PhComposer::Export::Tasks.for(session)
      3.times do |index|
        approval = PhComposer::NativeApproval::Granted.new(:path => File.join(@directory, "run#{index}.hbjson"))
        id = tasks.start(:owner => OWNER, :approval => approval).fetch("task_id")
        drain
        assert_equal "translating", tasks.status(id, OWNER).fetch("stage"), "a real runtime window is open"
        tasks.cancel(id, OWNER)
        freeable[tasks.instance_variable_get(:@tasks).fetch(id)] = true
      end
      freeable[session] = true
      model.close
      PhComposer::Sessions.all
    end.resume
    GC.start

    # `keys`, because Ruby 3.4 still counts a freed entry in `size`.
    assert_empty freeable.keys.map(&:class), "still in memory"
  end

  # REVIEW F05: a runtime that never answered stayed translating, cancellable, with no outcome, after an hour.
  def test_a_runtime_that_never_starts_ends_the_run_after_its_boot_deadline
    task = start
    drain
    deadline = (PhComposer::RuntimeGate.fetch("boot_deadline_ms") / 1000.0) +
               PhComposer::Export::Task::STARTUP_GRACE_SECONDS

    watch_after(deadline - 1)
    assert_equal "translating", @tasks.status(task.fetch("task_id"), OWNER).fetch("stage")
    watch_after(deadline + 1)

    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    assert_equal %w[failed runtime.boot_timeout none], outcome.values_at("status", "code", "effect")
    logged = JSON.parse(PhComposer::Diagnostics.tail.last)
    assert_equal ["export_runtime_failed", "boot", "runtime.boot_timeout", task.fetch("task_id")],
                 logged.values_at("event", "stage", "code", "run_id")
    assert @runtime.stopped
    @runtime.success
    assert_equal "runtime.boot_timeout", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code"),
                 "a late answer applies nothing"
    assert_empty Dir.children(@directory)
  end

  def test_a_ready_runtime_that_stops_answering_ends_the_run_after_its_silence_deadline
    task = start
    drain
    watch_after(10)
    Process.stub(:clock_gettime, ->(*) { @clock_origin + 10 }) { @runtime.ready }
    silence = PhComposer::Export::Task::TRANSLATION_SILENCE_SECONDS

    watch_after(10 + silence - 1)
    assert_equal "translating", @tasks.status(task.fetch("task_id"), OWNER).fetch("stage"),
                 "the translation clock starts when the page is ready"
    watch_after(10 + silence + 1)

    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    assert_equal %w[failed runtime.unresponsive none], outcome.values_at("status", "code", "effect")
    assert @runtime.stopped
    assert_empty Dir.children(@directory)
  end

  # REVIEW F03: the task replaced every runtime code with runtime.translation_failed.
  def test_a_runtime_failure_keeps_its_stage_and_code_in_the_log_and_a_fixed_message
    frames = [{ "file" => "ph_composer_translation/conformance.py", "line" => 40, "method" => "check" }]
    { "runtime.conformance_failed" => "conformance", "runtime.boot_failed" => "boot",
      "runtime.undeclared" => "translation" }.each do |code, stage|
      task = start
      drain
      @runtime.failure("code" => code, "stage" => stage, "error_class" => "ConformanceError", "frames" => frames,
                       "message" => "Zone North /Users/example/model.skp")
      outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
      logged = JSON.parse(PhComposer::Diagnostics.tail.last)

      expected = code == "runtime.undeclared" ? "runtime.translation_failed" : code
      assert_equal expected, outcome.fetch("code")
      refute_includes outcome.fetch("message"), "Zone North"
      assert_equal [task.fetch("task_id"), stage, code, frames], logged.values_at("run_id", "stage", "code", "frames")
      refute_includes PhComposer::Diagnostics.tail.join, "Zone North"
    end
  end

  # A runtime answer arrives after the panel request that started the run has returned; its log lines still
  # name that request and the run.
  def test_a_late_runtime_failure_is_logged_under_the_request_that_started_the_run
    request = "#{@session.id}:export:1"
    task = PhComposer::Diagnostics.with_context("session" => @session.id, "request" => request) { start }
    drain
    @runtime.failure("code" => "runtime.translation_failed", "stage" => "translation")

    logged = JSON.parse(PhComposer::Diagnostics.tail.last)
    assert_equal [@session.id, "#{@session.id}:export:1", task.fetch("task_id")],
                 logged.values_at("session", "request", "run_id")
  end

  # Half a prior pair is refused whatever the consent; a whole one needs consent to replace it.
  def test_destination_replacement_and_one_active_task_are_explicit
    File.write(@destination, "prior")
    assert_equal "export.refused", assert_raises(PhComposer::CodedError) { start(:replace => true) }.code
    File.write(PhComposer::Export::ArtifactPair.report_path(@destination), "prior report")
    error = assert_raises(PhComposer::CodedError) { start }
    assert_equal "export.replace_required", error.code
    assert_equal "prior", File.read(@destination)
    File.delete(@destination)
    File.delete(PhComposer::Export::ArtifactPair.report_path(@destination))
    start
    error = assert_raises(PhComposer::CodedError) { start }
    assert_equal "export.busy", error.code
  end

  def test_cancel_between_translation_and_commit_discards_the_result
    task = start
    drain
    @runtime.success
    assert_equal "checking", @tasks.status(task.fetch("task_id"), OWNER).fetch("stage")
    @tasks.cancel(task.fetch("task_id"), OWNER)
    drain

    assert_empty Dir.children(@directory)
    assert @runtime.stopped
  end

  def test_success_commits_one_pair_and_polling_does_not_write_or_change_the_model
    task = start
    drain
    @runtime.success
    drain
    result = @tasks.status(task.fetch("task_id"), OWNER)
    contents = Dir.children(@directory).sort.to_h { |name| [name, File.binread(File.join(@directory, name))] }

    assert_equal %w[completed export.complete none], result.fetch("outcome").values_at("status", "code", "effect")
    assert_equal ["test-export-report.html", "test.hbjson"], contents.keys
    assert_equal result, @tasks.status(task.fetch("task_id"), OWNER)
    assert_equal result, @tasks.latest(OWNER)
    refute result.dig("outcome", "value", "result", "canonical_model").key?("hbjson")
    assert_equal 0, result.dig("outcome", "value", "result", "canonical_model", "rooms")
    after = Dir.children(@directory).sort.to_h { |name| [name, File.binread(File.join(@directory, name))] }
    assert_equal contents, after
    assert_empty @session.model.operations
    refute @session.model.modified?
    assert @runtime.stopped
  end

  # A written run keeps the report it rendered and its result for its caller, read in fragments that join to
  # the written report's bytes; a run stopped after translation keeps its findings and says it rendered none.
  # Each task's cursors are its own.
  def test_a_written_or_stopped_run_keeps_what_it_generated_and_cursors_stay_with_their_task
    shown = PhComposer::Export.preflight_warnings(@session).length
    written = start.fetch("task_id")
    drain
    @runtime.success_with({ "type" => "Model", "rooms" => [] },
                          :findings => %w[zone wall].map do |id|
                            { "code" => "fixture.note", "section" => "fixture", "object_id" => id,
                              "message" => "A note.", "blocks_export" => false }
                          end)
    drain
    diagnostics = @tasks.status(written, OWNER, "compact" => true).fetch("diagnostics")
    assert_equal [shown + 2, 0, nil], diagnostics.values_at("findings", "blocking", "report_absent")
    report = read_fragments(written, "report")
    assert_equal File.read(File.join(@directory, "test-export-report.html")), report
    assert_equal diagnostics.dig("report", "sha256"),
                 Digest::SHA256.hexdigest(PhComposer::CanonicalJson.generate(report))
    assert_equal @tasks.status(written, OWNER).dig("outcome", "value", "result"), read_fragments(written, "result")

    stopped = start(:replace => true).fetch("task_id")
    drain
    @runtime.success
    @tasks.cancel(stopped, OWNER)
    drain
    kept = @tasks.status(stopped, OWNER, "compact" => true).fetch("diagnostics")
    assert_equal [shown, nil, "not_rendered"], kept.values_at("findings", "report", "report_absent")
    refute_nil kept.fetch("result")

    page = @tasks.status(written, OWNER, "part" => "findings", "limit" => 1)
    assert_equal ["zone"], page.fetch("findings").map { |row| row.fetch("object_id") }
    assert_equal shown + 2, page.fetch("total")
    error = assert_raises(PhComposer::CodedError) do
      @tasks.status(stopped, OWNER, "part" => "findings", "limit" => 1, "cursor" => page.fetch("next_cursor"))
    end
    assert_equal "params.invalid", error.code
  end

  # The file part reads the HBJSON the run wrote from its receipt's own path: the joined text is the file and
  # hashes to the receipt. A changed or removed file refuses; the owner, the running state and retention bound
  # it as they bound every part.
  def test_a_written_task_reads_its_hbjson_back_in_fragments_matching_its_receipt
    id = start.fetch("task_id")
    assert_equal "task.running", refusal { @tasks.status(id, OWNER, "part" => "file") }
    drain
    @runtime.success_with({ "type" => "Model", "rooms" => [], "display_name" => "Raum \u00e9" * 4000 })
    drain
    receipt = @tasks.status(id, OWNER).dig("outcome", "value", "artifacts", "hbjson")
    first = @tasks.status(id, OWNER, "part" => "file")
    text = read_fragments(id, "file")

    assert_equal File.binread(@destination).force_encoding(Encoding::UTF_8), text
    assert_equal receipt.fetch("sha256"), Digest::SHA256.hexdigest(text)
    assert_equal receipt.slice("sha256", "bytes"), first.fetch("file")
    assert first.fetch("next_cursor"), "a file over one fragment reads in several"
    other = PhComposer::Export::Tasks::Owner.new("someone-else", -> { true })
    assert_equal "task.foreign", refusal { @tasks.status(id, other, "part" => "file") }
    assert_equal "params.invalid", refusal { @tasks.status(id, OWNER, "part" => "file", "limit" => 1) }

    File.binwrite(@destination, File.binread(@destination).sub("Model", "Modal"))
    assert_equal "artifact.changed",
                 refusal { @tasks.status(id, OWNER, "part" => "file", "cursor" => first.fetch("next_cursor")) }
    File.delete(@destination)
    assert_equal "artifact.changed", refusal { @tasks.status(id, OWNER, "part" => "file") }
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Process.stub(:clock_gettime, ->(*) { now + PhComposer::Export::Tasks::RETENTION_SECONDS + 1 }) do
      assert_equal "task.expired", refusal { @tasks.status(id, OWNER, "part" => "file") }
    end
  end

  def test_a_task_that_wrote_no_file_has_none_to_read
    blocked = start.fetch("task_id")
    drain
    @runtime.blocked
    drain
    cancelled = start.fetch("task_id")
    @tasks.cancel(cancelled, OWNER)

    assert_equal %w[artifact.none artifact.none],
                 [blocked, cancelled].map { |id| refusal { @tasks.status(id, OWNER, "part" => "file") } }
  end

  # A write the filesystem refuses fails in fixed words: neither the status nor the latest task names
  # the destination folder or file.
  def test_a_failed_pair_write_names_no_path
    task = start
    drain
    @runtime.success
    File.stub(:rename, ->(_from, to) { raise Errno::ENOSPC, to }) { drain }
    [@tasks.status(task.fetch("task_id"), OWNER), @tasks.latest(OWNER)].each do |status|
      assert_equal %w[failed export.failed], status.fetch("outcome").values_at("status", "code")
      assert_equal PhComposer::Export::Task::PAIR_FAILED, status.dig("outcome", "message")
      ["test.hbjson", @directory].each { |secret| refute_includes JSON.generate(status), secret }
    end
  end

  # A path too long for Windows is the one failure besides half a pair that the user can act on.
  def test_a_destination_too_long_for_windows_is_named_as_the_reason
    task = start
    drain
    @runtime.success
    long = PhComposer::Export::ArtifactPair::LongPathError.new("too long")
    running(task).instance_variable_get(:@pair).stub(:commit, ->(*) { raise long }) { drain }

    assert_equal ["export.failed", "too long"], status(task).fetch("outcome").values_at("code", "message")
  end

  def test_content_and_destination_changes_after_translation_prevent_commit
    task = start
    drain
    @runtime.success
    File.write(@destination, "another writer")
    drain

    assert_equal "export.destination_changed", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code")
    assert_equal "another writer", File.read(@destination)
    refute File.exist?(PhComposer::Export::ArtifactPair.report_path(@destination))
  end

  def test_public_tasks_require_export_access_and_old_or_cross_model_handles_expire
    api = PhComposer::API
    read = api.connect(:session_id => @session.id, :capabilities => ["read", "model_write"])
    location = { "id" => approved_destination }
    refused = api.start_export(:context => read, :location => location)
    assert_equal "request.capability_denied", refused.fetch("code")
    context = api.connect(:session_id => @session.id, :capabilities => ["export"])
    assert_raises(ArgumentError) { api.start_export(:context => context, :destination => @destination) }
    started = api.start_export(:context => context, :location => location)
    id = started.dig("value", "task_id")
    assert_equal "completed", started.fetch("status")
    assert_equal started.fetch("value"), api.export_status(:context => context, :task_id => id).fetch("value")
    cancelled = api.cancel_export(:context => context, :task_id => id)
    assert_equal "cancelled", cancelled.dig("value", "outcome", "status")

    other = PhComposer::Sessions.for(Sketchup::Model.new)
    second = api.connect(:session_id => other.id, :capabilities => ["export"])
    assert_equal "task.expired", api.export_status(:context => second, :task_id => id).fetch("code")
    assert_equal "request.capability_denied", api.export_status(:context => read, :task_id => id).fetch("code")
    assert_empty Dir.children(@directory)
  end

  def test_a_task_answers_only_the_caller_that_started_it
    api = PhComposer::API
    location = { "id" => approved_destination }
    mine = api.connect(:session_id => @session.id, :capabilities => ["export"])
    theirs = api.connect(:session_id => @session.id, :capabilities => ["export"])
    id = api.start_export(:context => mine, :location => location).dig("value", "task_id")

    assert_equal %w[task.foreign task.foreign], [api.export_status(:context => theirs, :task_id => id),
                                                 api.cancel_export(:context => theirs,
                                                                   :task_id => id)].map { |o| o["code"] }
    assert_nil api.latest_export(:context => theirs).fetch("value")
    assert_equal id, api.latest_export(:context => mine).dig("value", "task_id")
    assert_equal "cancelled", api.cancel_export(:context => mine, :task_id => id).dig("value", "outcome", "status")
  end

  def test_a_revoke_before_commit_writes_nothing_and_after_commit_keeps_the_pair
    live = true
    owner = PhComposer::Export::Tasks::Owner.new("agent", -> { live })
    approval = PhComposer::NativeApproval::Granted.new(:path => @destination, :replace => false)
    task = @tasks.start(:owner => owner, :approval => approval, :runtime_factory => @factory)
    drain
    live = false
    @runtime.success
    drain
    refused = @tasks.status(task.fetch("task_id"), owner).fetch("outcome")

    assert_equal %w[refused export.revoked none], refused.values_at("status", "code", "effect")
    assert_empty Dir.children(@directory)
    live = true
    second = @tasks.start(:owner => owner, :approval => approval, :runtime_factory => @factory)
    drain
    @runtime.success
    drain
    live = false
    assert_equal "export.complete", @tasks.status(second.fetch("task_id"), owner).dig("outcome", "code")
    assert_equal ["test-export-report.html", "test.hbjson"], Dir.children(@directory).sort
  end

  def test_a_location_revoked_before_commit_refuses_and_writes_nothing
    location = approved_destination
    task = @tasks.start(:owner => OWNER, :location => { "id" => location }, :runtime_factory => @factory)
    drain
    PhComposer::ApprovedLocations.revoke(location)
    @runtime.success
    drain

    assert_equal %w[refused location.revoked], @tasks.status(task.fetch("task_id"), OWNER)
                                                     .fetch("outcome").values_at("status", "code")
    assert_empty Dir.children(@directory)
  end

  def test_a_revoked_caller_is_refused_from_its_next_call
    api = PhComposer::API
    context = api.connect(:session_id => @session.id, :capabilities => ["export"])
    @session.callers.revoke(context.caller)

    assert_equal "access.revoked", api.latest_export(:context => context).fetch("code")
  end

  def test_the_owner_alone_learns_where_the_written_pair_is_and_what_it_hashes_to
    other = PhComposer::Export::Tasks::Owner.new("someone-else", -> { true })
    task = start
    assert_nil @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    drain
    @runtime.success
    drain
    disclosed = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value", "artifacts")

    assert_equal @destination, disclosed.dig("hbjson", "path")
    %w[hbjson report].each do |file|
      bytes = File.binread(disclosed.dig(file, "path"))
      assert_equal [Digest::SHA256.hexdigest(bytes), bytes.bytesize], disclosed.fetch(file).values_at("sha256", "bytes")
    end
    assert_equal disclosed, @tasks.latest(OWNER).dig("outcome", "value", "artifacts")
    assert_equal "task.foreign", assert_raises(PhComposer::CodedError) {
      @tasks.status(task.fetch("task_id"), other)
    }.code
    assert_nil @tasks.latest(other)
    refute_includes JSON.generate(@tasks.owned_by(OWNER.handle).map(&:snapshot)), @directory
    refute_includes File.read(PhComposer::Diagnostics.path),
                    @directory if File.exist?(PhComposer::Diagnostics.path.to_s)
  end

  def test_a_refused_or_cancelled_task_discloses_nothing_and_a_replacement_changes_the_hashes
    first = start
    drain
    @runtime.success
    drain
    before = @tasks.status(first.fetch("task_id"), OWNER).dig("outcome", "value", "artifacts", "hbjson", "sha256")
    second = start(:replace => true)
    @tasks.cancel(second.fetch("task_id"), OWNER)

    refute @tasks.status(second.fetch("task_id"), OWNER).dig("outcome", "value").to_h.key?("artifacts")
    third = start(:replace => true)
    drain
    @runtime.success_with({ "type" => "Model", "rooms" => [{ "identifier" => "Zone_A" }] })
    drain
    after = @tasks.status(third.fetch("task_id"), OWNER).dig("outcome", "value", "artifacts", "hbjson", "sha256")
    refute_equal before, after
    assert_equal Digest::SHA256.hexdigest(File.binread(@destination)), after
  end

  # The export task methods describe themselves, and a client built only from those descriptions
  # preflights, starts, polls, cancels and reads the latest task with the panel closed.
  def test_a_client_built_from_the_task_descriptions_runs_the_export_methods
    api = PhComposer::API
    context = api.connect(:session_id => @session.id, :capabilities => %w[read export])
    names = api.discover.dig("tasks", "export").values_at("preflight", "start", "status", "cancel", "latest")
    call = lambda do |name, params|
      description = api.describe(:name => name)
      assert_empty PhComposer::JsonSchema.validate(params, description.fetch("params")), name
      outcome = api.public_send(name.to_sym, :context => context, **params.transform_keys(&:to_sym))
      if outcome.fetch("status") == "completed"
        assert_empty PhComposer::JsonSchema.validate(outcome.fetch("value"), description.fetch("result")), name
      end
      outcome
    end

    assert_equal %w[task task task task task], names.map { |name| api.describe(:name => name).fetch("kind") }
    assert_equal "completed", call.call(names[0], {}).fetch("status")
    location = { "id" => approved_destination }
    started = call.call(names[1], "location" => location)
    id = started.dig("value", "task_id")
    call.call(names[2], "task_id" => id)
    cancelled = call.call(names[3], "task_id" => id)
    latest = call.call(names[4], {})

    assert_equal "cancelled", cancelled.dig("value", "outcome", "status")
    assert_equal id, latest.dig("value", "task_id")
    refute_includes JSON.generate(latest.fetch("value")), "hbjson"
    File.write(@destination, "{}")
    File.write(PhComposer::Export::ArtifactPair.report_path(@destination), "<html></html>")
    assert_equal "export.replace_required", call.call(names[1], "location" => location).fetch("code")
    refute PhComposer::JsonSchema.validate({ "destination" => @destination }, api.describe(:name => names[1])
                                                                                 .fetch("params")).empty?
  end

  # Replacing the pair at an approved destination is consent to the state export_preflight reported;
  # a pair that changed since is refused, and the completed outcome names the location, never a path.
  def test_replacing_an_approved_pair_is_bound_to_the_reviewed_state
    api = PhComposer::API
    context = api.connect(:session_id => @session.id, :capabilities => %w[read export])
    id = approved_destination
    File.write(@destination, "{}")
    File.write(PhComposer::Export::ArtifactPair.report_path(@destination), "<html></html>")
    reviewed = api.export_preflight(:context => context, :location => id).dig("value", "destination")
    assert_equal true, reviewed.fetch("exists")
    stale = { "id" => id, "replace" => true, "expected_destination" => "0" * 64 }
    assert_equal "export.destination_changed", api.start_export(:context => context, :location => stale)["code"]
    no_state = api.start_export(:context => context, :location => { "id" => id, "replace" => true })
    assert_equal "params.invalid", no_state["code"]
    consented = { "id" => id, "replace" => true, "expected_destination" => reviewed.fetch("state") }
    # What start_export runs, with this test's runtime in place of the translation runtime.
    task = @tasks.start(:owner => OWNER, :location => consented, :runtime_factory => @factory)
    drain
    @runtime.success
    drain
    value = @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "value")
    assert_equal({ "id" => id, "label" => "Export destination 1" }, value.fetch("location"))
    refute_includes JSON.generate(value.reject { |key, _value| key == "artifacts" }), @directory
    refute_equal "{}", File.read(@destination)
    refute_nil PhComposer::ApprovedLocations.list.first.fetch("last_used_at")
  end

  # ------------------------------------------------------------------ a run with an exporter

  METR_TEXT = '{"METr": true}'
  METR_FAILURE = { "stage" => "build_project", "message" => "PHX could not build the PHX project at Zone \"North\" " \
                                                            "(ZeroDivisionError).",
                   "subject" => { "kind" => "Zone", "name" => "North" },
                   "detail" => "PHX 1.61.1, honeybee-ph 1.33.68\nTraceback: ZeroDivisionError" }.freeze

  # Export METr converts after the check, then writes the METr file, the HBJSON and its report with one
  # stem; the owner's receipt names all three, and the report's METr section says what wrote the file.
  def test_a_metr_run_converts_after_the_check_and_writes_three_files_with_one_stem
    task = start_metr
    assert_equal "metr", @runtime.exporter
    @runtime.success
    assert_equal ["converting", true], status(task).values_at("stage", "cancellable")
    assert_empty Dir.children(@directory)
    @runtime.exported(complete(METR_TEXT, "findings" => ["One METr note."]))
    drain

    outcome = status(task).fetch("outcome")
    assert_equal ["completed", "export.complete", "METr file, HBJSON and Export report created."],
                 outcome.values_at("status", "code", "message")
    assert_equal %w[test-export-report.html test.hbjson test.metr.json], Dir.children(@directory).sort
    assert_equal METR_TEXT, File.read(metr_path)
    receipt = outcome.dig("value", "artifacts", "metr")
    assert_equal [metr_path, Digest::SHA256.hexdigest(METR_TEXT), METR_TEXT.bytesize],
                 receipt.values_at("path", "sha256", "bytes")
    assert_equal({ "name" => "metr", "state" => "complete", "findings" => 1 }, outcome.dig("value", "exporter"))
    report = File.read(PhComposer::Export::ArtifactPair.report_path(@destination))
    assert_includes report, "<h2>METr</h2>"
    assert_includes report, "is put in place as test.metr.json once the HBJSON and this report are; the " \
                            "outcome of the export confirms that last step. Converted by PHX 1.61.1."
    assert_includes report, "One METr note."
    assert_empty PhComposer::JsonSchema.validate(status(task), PhComposer::Export::TaskContract::STATUS)
  end

  # A failed conversion still writes the pair, whose report carries the stage, subject and full detail;
  # the earlier METr file is untouched, and the outcome names the stage and subject but never the detail.
  def test_a_failed_conversion_writes_the_pair_and_leaves_the_earlier_metr_file
    File.write(metr_path, "earlier METr")
    task = start_metr(:replace => true)
    @runtime.success
    @runtime.exported({ "name" => "metr", "state" => "failed", "failure" => METR_FAILURE })
    drain

    outcome = status(task).fetch("outcome")
    assert_equal %w[completed export.exporter_failed], outcome.values_at("status", "code")
    assert_equal "METr conversion failed: PHX could not build the PHX project at Zone \"North\" (ZeroDivisionError). " \
                 "The HBJSON and Export report were written; any previous METr file is unchanged.",
                 outcome.fetch("message")
    assert_equal METR_FAILURE.reject { |key, _value| key == "detail" },
                 outcome.dig("value", "exporter").reject { |key, _value| %w[name state].include?(key) }
    refute outcome.dig("value", "artifacts").key?("metr")
    assert_equal "earlier METr", File.read(metr_path)
    assert File.exist?(@destination)
    report = File.read(PhComposer::Export::ArtifactPair.report_path(@destination))
    ["Not converted. No test.metr.json was written", "build_project", "<td>Zone &quot;North&quot;</td>",
     "Traceback: ZeroDivisionError"].each { |text| assert_includes report, text }
    refute_includes JSON.generate(status(task)), "Traceback"
    log = PhComposer::Diagnostics.path.to_s
    refute_includes File.read(log), "North" if File.exist?(log)
  end

  # The second exporter's run is the same run under its own name, suffix and label: its file, its report section, and
  # the warnings about its file alone in that section.
  def test_a_wufi_passive_run_writes_its_own_file_and_report_section
    warning = { "code" => "certification.program_not_in_wufi", "section" => "fixture", "object_id" => "bsg",
                "message" => "The WUFI-Passive file says Phius 2021 CORE.", "blocks_export" => false,
                "exporters" => ["wufi"] }
    task = start(:exporter => "wufi")
    PhComposer::Export.stub(:preflight_findings, [warning]) { drain }
    @runtime.success
    @runtime.exported(complete("<WUFIplusProject/>", "name" => "wufi"))
    drain
    outcome = status(task).fetch("outcome")
    assert_equal ["completed", "export.complete", "WUFI-Passive file, HBJSON and Export report created."],
                 outcome.values_at("status", "code", "message")
    assert_equal %w[test-export-report.html test.hbjson test.wufi.xml], Dir.children(@directory).sort
    assert_equal "<WUFIplusProject/>", File.read(File.join(@directory, "test.wufi.xml"))
    assert outcome.dig("value", "artifacts").key?("wufi")
    report = File.read(File.join(@directory, "test-export-report.html"))
    assert_operator report.index("The WUFI-Passive file says Phius 2021 CORE."), :>,
                    report.index("<h2>WUFI-Passive</h2>")
  end

  # The owner reads the failure whole, its detail included, as the exporter part; the task names its exporter, and a
  # run whose conversion did not fail has no such part. An HBJSON-only task names none.
  def test_the_owner_reads_a_failed_conversion_whole_as_the_exporter_part
    task = start_metr
    assert_equal "metr", status(task).fetch("exporter")
    @runtime.success
    @runtime.exported({ "name" => "metr", "state" => "failed", "failure" => METR_FAILURE })
    drain

    read = @tasks.status(task.fetch("task_id"), OWNER, "part" => "exporter")
    assert_equal({ "name" => "metr" }.merge(METR_FAILURE), JSON.parse(read.dig("fragment", "text")))
    assert_nil read.fetch("next_cursor")
    converted = start_metr(:replace => true)
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    drain
    error = assert_raises(PhComposer::CodedError) do
      @tasks.status(converted.fetch("task_id"), OWNER, "part" => "exporter")
    end
    assert_equal "target.not_found", error.code
  end

  # A warning about the METr file alone is listed in the report's METr section, never among the HBJSON's findings.
  def test_a_warning_about_the_metr_file_alone_is_in_its_section_only
    warning = { "code" => "mechanical.fan_quantity_not_in_metr", "section" => "fixture", "object_id" => "tb",
                "message" => "Balcony 1 reaches METr once.", "blocks_export" => false, "exporters" => ["metr"] }
    task = start(:exporter => "metr")
    PhComposer::Export.stub(:preflight_findings, [warning]) { drain }
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    drain

    assert_empty beside_the_zone(status(task).dig("outcome", "value", "result", "findings"))
    report = File.read(PhComposer::Export::ArtifactPair.report_path(@destination))
    assert_operator report.index("Balcony 1 reaches METr once."), :>, report.index("<h2>METr</h2>")
  end

  # Cancel while converting writes nothing at all, so a prior trio stays as it was.
  def test_cancel_while_converting_writes_nothing_and_keeps_the_earlier_files
    prior = write_prior_trio
    task = start_metr(:replace => true)
    @runtime.success
    @tasks.cancel(task.fetch("task_id"), OWNER)
    @runtime.exported(complete(METR_TEXT))
    drain

    assert_equal "cancelled", status(task).dig("outcome", "status")
    assert_equal prior, destination_contents
    assert @runtime.stopped
  end

  # A pair that cannot be written takes the staged METr file with it; a METr file that cannot be renamed into
  # place leaves the earlier one and the written pair, and says so.
  def test_the_metr_file_is_placed_only_after_the_pair_and_a_failure_leaves_the_earlier_one
    File.write(metr_path, "earlier METr")
    PhComposer::Diagnostics.strict = false
    task = start_metr(:replace => true)
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    running(task).instance_variable_get(:@exporter).output.stub(:stage, ->(*) { raise Errno::ENOSPC }) { drain }
    assert_equal "export.exporter_not_written", status(task).dig("outcome", "code")
    assert_includes File.read(PhComposer::Export::ArtifactPair.report_path(@destination)),
                    "Converted, but test.metr.json could not be written. Any previous one is unchanged."
    assert_equal "earlier METr", File.read(metr_path)

    task = start_metr(:replace => true)
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    staged_then = nil
    running(task).instance_variable_get(:@pair).stub(:commit, ->(*) {
      staged_then = [Dir.children(@directory).grep(/\A\.test\.metr\.json\.ph-composer-export-.*\.stage\z/).length,
                     File.read(metr_path)]
      raise PhComposer::Export::ArtifactPair::PairError, "disk full"
    }) { drain }
    assert_equal [1, "earlier METr"], staged_then, "staged, and the earlier file in place, while the pair commits"
    assert_equal "export.failed", status(task).dig("outcome", "code")
    assert_empty Dir.children(@directory).grep(/\.stage\z/)
    assert_equal "earlier METr", File.read(metr_path)

    task = start_metr(:replace => true)
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    running(task).instance_variable_get(:@exporter).output.stub(:place, ->(*) { raise Errno::EACCES }) { drain }
    outcome = status(task).fetch("outcome")
    assert_equal %w[completed export.exporter_not_written], outcome.values_at("status", "code")
    assert_equal "earlier METr", File.read(metr_path)
    assert_equal %w[test-export-report.html test.hbjson test.metr.json], Dir.children(@directory).sort
  end

  # The replace consent and the destination check cover the METr file: an earlier one alone needs consent,
  # and one that changes during the run stops it before anything is written.
  def test_the_metr_file_is_part_of_the_destination_the_run_replaces
    File.write(metr_path, "earlier METr")
    assert_equal "export.replace_required", refusal { start_metr }
    task = start_metr(:replace => true)
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    File.write(metr_path, "changed meanwhile")
    drain

    assert_equal "export.destination_changed", status(task).dig("outcome", "code")
    assert_equal ["test.metr.json"], Dir.children(@directory)
  end

  # A finding that blocks the exporter refuses the run before any runtime starts; HBJSON alone still runs.
  def test_a_finding_that_blocks_the_exporter_refuses_the_run_before_translation
    blocker = { "code" => "space.zone_without_spaces", "section" => "fixture", "object_id" => "zone",
                "message" => "Zone North has no Spaces.", "blocks_export" => false, "blocks" => ["metr"] }
    task = start(:exporter => "metr")
    PhComposer::Export.stub(:preflight_findings, [blocker]) { drain }

    outcome = status(task).fetch("outcome")
    assert_equal %w[refused export.blocked], outcome.values_at("status", "code")
    kept = [blocker.slice(*PhComposer::Export::RunFindings::FIELDS)]
    assert_equal kept, outcome.fetch("findings")
    page = @tasks.status(task.fetch("task_id"), OWNER, "part" => "findings").fetch("findings")
    assert_equal kept, page.map { |row| row.reject { |key, _value| key == "row" } }
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  # What blocks the HBJSON is named first, as the panel's export names it: without the HBJSON there is no METr file.
  def test_what_blocks_the_hbjson_is_reported_before_what_blocks_the_exporter
    row = { "section" => "fixture", "object_id" => "zone", "message" => "Not ready." }
    hbjson = row.merge("code" => "zone.component", "blocks_export" => true)
    metr = row.merge("code" => "space.zone_without_spaces", "blocks_export" => false, "blocks" => ["metr"])
    task = start(:exporter => "metr")
    PhComposer::Export.stub(:preflight_findings, [metr, hbjson]) { drain }

    outcome = status(task).fetch("outcome")
    assert_equal ["export.blocked", [hbjson]], outcome.values_at("code", "findings")
    refute_includes outcome.fetch("message"), "METr"
    assert_empty Dir.children(@directory)
  end

  # The runtime's answer is read by its declared shape; anything else is a failure at stage unknown, and the
  # pair is still written.
  def test_an_answer_in_another_shape_is_a_failed_conversion
    [{ "name" => "other", "state" => "complete", "content_base64" => "e30=", "findings" => [] },
     { "name" => "metr", "state" => "complete", "content_base64" => "not base64!", "findings" => [] },
     { "name" => "metr", "state" => "complete", "findings" => [] },
     { "name" => "metr", "state" => "complete", "content_base64" => nil, "findings" => [] },
     { "name" => "metr", "state" => "complete", "content_base64" => 1234, "findings" => [] },
     { "name" => "metr", "state" => "failed", "failure" => { "stage" => 1 } }, nil].each do |answer|
      task = start_metr(:replace => File.exist?(@destination))
      @runtime.success
      @runtime.exported(answer)
      drain
      outcome = status(task).fetch("outcome")
      assert_equal ["export.exporter_failed", "unknown"], [outcome["code"], outcome.dig("value", "exporter", "stage")]
      assert_includes outcome.fetch("message"), PhComposer::Export::ExporterOutput::UNREADABLE
      refute File.exist?(metr_path)
    end
  end

  def test_an_exporter_nothing_declares_is_refused_before_a_task_starts
    assert_equal "params.invalid", refusal { start(:exporter => "review_format") }
    assert_equal "params.invalid", refusal { start(:exporter => "review-format") }
    assert_empty @tasks.instance_variable_get(:@tasks)
  end

  # The user agreed to replace the METr file as it was, so an edit made while the pair waits for a held file is kept.
  def test_a_metr_file_changed_while_the_pair_waits_is_not_replaced
    PhComposer::Diagnostics.strict = false
    finish_metr = lambda do |task|
      @runtime.success
      @runtime.exported(complete(METR_TEXT))
      drain
      status(task).fetch("outcome").values_at("status", "code")
    end
    assert_equal %w[completed export.complete], finish_metr.call(start_metr)
    Sketchup.platform_value = :platform_win
    rename = File.method(:rename)
    held = lambda do |from, to|
      if from == @destination && File.read(metr_path) != "edited"
        File.write(metr_path, "edited")
        raise Errno::EACCES, from
      end
      rename.call(from, to)
    end

    outcome = File.stub(:rename, held) { finish_metr.call(start_metr(:replace => true)) }

    assert_equal %w[completed export.exporter_not_written], outcome
    assert_equal "edited", File.read(metr_path)
  end

  def test_a_metr_file_changed_while_its_own_rename_waits_is_not_replaced
    Sketchup.platform_value = :platform_win
    File.write(metr_path, "earlier METr")
    output = PhComposer::Export::ExporterOutput.new(nil, :content => "new METr")
    staged = output.stage(metr_path, "run")
    changing = lambda do |_from, to|
      File.write(to, "edited")
      raise Errno::EACCES, to
    end

    File.stub(:rename, changing) do
      assert_raises(IOError) { output.place(staged, metr_path, Digest::SHA256.hexdigest("earlier METr")) }
    end
    assert_equal "edited", File.read(metr_path)
  end

  # Windows can refuse the reads that compare the files for a moment too.
  def test_a_destination_that_cannot_be_read_for_a_moment_is_read_again
    Sketchup.platform_value = :platform_win
    File.write(metr_path, "earlier METr")
    refusals = 1
    read = Digest::SHA256.method(:file)
    held = lambda do |path|
      raise Errno::EACCES, path if (refusals -= 1) >= 0

      read.call(path)
    end

    digests = Digest::SHA256.stub(:file, held) do
      PhComposer::Export::ArtifactPair.digests(@destination, :beside => [metr_path])
    end
    assert_equal ["", "", Digest::SHA256.hexdigest("earlier METr")], digests
  end

  # An interrupted run's staged METr file is removed by the next run that writes one to the same destination,
  # and only then: a run refused or cancelled before writing leaves it.
  def test_a_staged_metr_file_an_interrupted_run_left_is_removed_when_the_next_one_writes
    stale = File.join(@directory, ".test.metr.json.ph-composer-export-export_old-abc.stage")
    File.write(stale, "half")
    task = start_metr
    @runtime.success
    assert File.exist?(stale)
    @runtime.exported(complete(METR_TEXT))
    drain
    assert_equal "export.complete", status(task).dig("outcome", "code")
    refute File.exist?(stale)
  end

  # The leftover is the same destination's when the file system finds it under the name asked for now.
  def test_a_staged_metr_file_left_under_a_name_in_another_case_is_removed_where_case_is_ignored
    left, other = %w[TEST other].map do |name|
      File.join(@directory, ".#{name}.metr.json.ph-composer-export-export_old-abc.stage")
          .tap { |path| File.write(path, "half") }
    end
    same_destination = File.exist?(left.sub("TEST", "test"))

    PhComposer::Export::ExporterOutput.clear_stale(metr_path)

    assert_equal !same_destination, File.exist?(left)
    assert File.exist?(other)
  end

  # An approved destination's reviewed state covers the METr file when the preflight names the exporter, and
  # a start with that exporter compares it; compact's ready also follows what blocks the exporter.
  def test_an_agent_reviews_and_replaces_the_three_files_by_one_state
    api = PhComposer::API
    context = api.connect(:session_id => @session.id, :capabilities => %w[read export])
    id = approved_destination
    write_prior_trio
    pair_only = api.export_preflight(:context => context, :location => id).dig("value", "destination", "state")
    reviewed = api.export_preflight(:context => context, :location => id, :exporter => "metr", :compact => true)
                  .fetch("value")
    refute_equal pair_only, reviewed.dig("destination", "state")
    refute reviewed.fetch("ready"), "the Model has no climate, which blocks METr"
    with_pair = { "id" => id, "replace" => true, "expected_destination" => pair_only }
    assert_equal "export.destination_changed",
                 api.start_export(:context => context, :location => with_pair, :exporter => "metr")["code"]
    consented = with_pair.merge("expected_destination" => reviewed.dig("destination", "state"))
    task = @tasks.start(:owner => OWNER, :location => consented, :exporter => "metr", :runtime_factory => @factory)
    PhComposer::Export.stub(:preflight_findings, []) { drain }
    @runtime.success
    @runtime.exported(complete(METR_TEXT))
    drain
    assert_equal "export.complete", status(task).dig("outcome", "code")
    assert_equal METR_TEXT, File.read(metr_path)
    assert_equal "params.invalid", api.export_preflight(:context => context, :exporter => "nothing")["code"]
  end

  # expected_revision binds the run to the revision the caller read: the read, the source and the pair.
  def test_a_start_at_the_expected_revision_reads_and_writes_that_revision
    revision = @session.revision
    task = start(:expected_revision => revision)
    drain
    @runtime.success
    drain

    status = @tasks.status(task.fetch("task_id"), OWNER)
    assert_equal ["export.complete", revision], [status.dig("outcome", "code"), status.dig("source", "revision")]
    assert File.exist?(@destination)
  end

  # A stale start answers invoke's refusal shape and starts nothing: no task, no runtime, no file.
  def test_a_start_at_another_revision_refuses_stale_and_starts_nothing
    api = PhComposer::API
    context = api.connect(:session_id => @session.id, :capabilities => ["export"])
    read = @session.revision
    external_edit

    refused = api.start_export(:context => context, :location => { "id" => approved_destination },
                               :expected_revision => read)
    assert_equal %w[refused revision.stale none], refused.values_at("status", "code", "effect")
    assert_equal @session.revision, refused.fetch("revision")
    assert_nil api.latest_export(:context => context).fetch("value")
    assert_nil @runtime
    assert_empty Dir.children(@directory)
    invalid = api.start_export(:context => context, :location => { "id" => approved_destination },
                               :expected_revision => "1")
    assert_equal "params.invalid", invalid.fetch("code")
  end

  # Without expected_revision a start is unbound, as before: an edit after the read is the generation's concern.
  def test_a_start_without_expected_revision_is_not_bound_to_one
    revision = @session.revision
    task = start
    @session.host_event(:active_path_changed)
    drain
    assert_equal revision + 1, @session.revision
    status = @tasks.status(task.fetch("task_id"), OWNER)
    assert_equal ["translating", revision], [status.fetch("stage"), status.dig("source", "revision")]
  end

  # The check runs where the run reads, not where the request arrived: deferred work that commits when the
  # start settles the session, and an edit before the first reading slice, both leave the run stale.
  def test_an_edit_between_arrival_and_the_read_is_stale
    read = @session.revision
    @session.feature_state("test.export.deferred") { DeferredCommit.new(@session) }
    error = assert_raises(PhComposer::CodedError) { start(:expected_revision => read) }
    assert_equal "revision.stale", error.code
    assert_nil @tasks.latest(OWNER)

    task = start(:expected_revision => @session.revision)
    external_edit
    drain
    outcome = @tasks.status(task.fetch("task_id"), OWNER).fetch("outcome")
    assert_equal %w[failed revision.stale none], outcome.values_at("status", "code", "effect")

    # The watchdog can see the edit before the next reading slice does; it answers the same.
    task = start(:expected_revision => @session.revision)
    external_edit
    watch_after(0)
    assert_equal "revision.stale", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code")
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  # The read passes by a Group that holds no record. One that gets a record after that, between two reading slices,
  # ends the run before anything is translated.
  def test_a_record_that_arrives_behind_the_read_stops_the_run
    model = @session.model
    drawing = Sketchup::Group.new(9000, Sketchup::Entities.new([Sketchup::Face.new(9001)]))
    model.entities << drawing
    300.times { |index| model.entities << Sketchup::Face.new(10_000 + index) }
    UI.run_timers
    task = start
    first_slice
    status = @tasks.status(task.fetch("task_id"), OWNER)
    assert_equal "reading", status.fetch("stage")
    assert_nil status["outcome"]

    model.start_operation("Paste", true)
    marked = Sketchup::Group.new(9002, Sketchup::Entities.new([Sketchup::Face.new(9003)]))
    drawing.entities << marked
    PhComposer::Shading::Mark::STORE.write(marked, PhComposer::Shading::Mark::RECORD)
    model.commit_operation
    drain
    assert_equal "export.model_changed", @tasks.status(task.fetch("task_id"), OWNER).dig("outcome", "code")
    assert_nil @runtime
    assert_empty Dir.children(@directory)
  end

  def test_task_retention_is_bounded_and_old_handles_never_restart_a_write
    ids = 21.times.map do
      task = start
      @tasks.cancel(task.fetch("task_id"), OWNER)
      task.fetch("task_id")
    end
    error = assert_raises(PhComposer::CodedError) { @tasks.status(ids.first, OWNER) }
    assert_equal "task.expired", error.code
    assert_equal ids.last, @tasks.latest(OWNER).fetch("task_id")
    assert_empty Dir.children(@directory)
  end

  def test_terminal_task_expires_after_the_documented_retention_without_repeating_work
    task = start
    id = task.fetch("task_id")
    @tasks.cancel(id, OWNER)
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Process.stub(:clock_gettime, ->(*) { now + PhComposer::Export::Tasks::RETENTION_SECONDS + 1 }) do
      assert_nil @tasks.latest(OWNER)
      error = assert_raises(PhComposer::CodedError) { @tasks.status(id, OWNER) }
      assert_equal "task.expired", error.code
    end
    assert_empty Dir.children(@directory)
    assert_nil @runtime
  end

  private

  # `findings` less what every run reports of that bare Zone: no Spaces, Ventilator, Hot Water System or counts.
  def beside_the_zone(findings)
    standing = %w[certification.limits_not_entered mechanical.zone_unventilated mechanical.zone_no_hot_water
                  programs.counts_missing programs.no_floor_area space.zone_without_spaces zone.not_closed]
    findings.reject { |finding| standing.include?(finding.fetch("code")) }
  end

  # Runs the repeating task watchdog, leaving it scheduled, as if `seconds` had passed since the first call.
  def watch_after(seconds)
    @clock_origin ||= Process.clock_gettime(Process::CLOCK_MONOTONIC)
    id = UI.timer_intervals.find { |_id, interval| interval == 0.2 }&.first
    watchdog = UI.instance_variable_get(:@timers).find { |timer| timer.id == id }
    return unless watchdog

    Process.stub(:clock_gettime, ->(*) { @clock_origin + seconds }) { watchdog.block.call }
  end

  def drain
    100.times do
      timer = UI.instance_variable_get(:@timers).find { |item| UI.timer_intervals[item.id].zero? }
      return unless timer

      UI.run_timer(timer.id)
    end
    flunk "Collection did not settle within 100 timer slices"
  end

  def first_slice
    UI.run_timer(UI.instance_variable_get(:@timers).find { |item| UI.timer_intervals[item.id].zero? }.id)
  end

  def start(replace: false, expected_revision: nil, exporter: nil)
    approval = PhComposer::NativeApproval::Granted.new(:path => @destination, :replace => replace)
    @tasks.start(:owner => OWNER, :approval => approval, :runtime_factory => @factory,
                 :expected_revision => expected_revision, :exporter => exporter)
  end

  def assert_failed_without_a_pair(task)
    outcome = status(task).fetch("outcome")
    assert_equal %w[failed export.failed none], outcome.values_at("status", "code", "effect")
    refute_includes JSON.generate(outcome), "/Users/"
    assert_empty Dir.children(@directory)
  end

  # A METr run past its preflight, whose findings stand in for a Model METr can take, waiting on translation.
  def start_metr(replace: false)
    task = start(:replace => replace, :exporter => "metr")
    PhComposer::Export.stub(:preflight_findings, []) { drain }
    task
  end

  def status(task)
    @tasks.status(task.fetch("task_id"), OWNER)
  end

  # The Task object behind a started task's snapshot.
  def running(task)
    @tasks.instance_variable_get(:@tasks).fetch(task.fetch("task_id"))
  end

  def metr_path
    File.join(@directory, "test.metr.json")
  end

  def complete(text, extra = {})
    { "name" => "metr", "state" => "complete", "content_base64" => [text].pack("m0"), "findings" => [],
      "software" => "PHX 1.61.1" }.merge(extra)
  end

  def write_prior_trio
    File.write(@destination, "{}")
    File.write(PhComposer::Export::ArtifactPair.report_path(@destination), "<html></html>")
    File.write(metr_path, "earlier METr")
    destination_contents
  end

  def destination_contents
    Dir.children(@directory).sort.to_h { |name| [name, File.binread(File.join(@directory, name))] }
  end

  def external_edit
    @session.model.start_operation("External edit")
    @session.model.set_attribute("test", "value", @session.revision)
    @session.model.commit_operation
  end

  def refusal
    yield
    flunk "expected a refusal"
  rescue PhComposer::CodedError => error
    error.code
  end

  # A part a task kept, its fragments joined and parsed.
  def read_fragments(id, part)
    text = +""
    cursor = nil
    loop do
      answer = @tasks.status(id, OWNER, { "part" => part, "cursor" => cursor }.compact)
      text << answer.dig("fragment", "text")
      cursor = answer.fetch("next_cursor")
      break unless cursor
    end
    JSON.parse(text)
  end

  def approved_destination
    PhComposer::ApprovedLocations.approve(:kind => "save_file", :path => @destination).fetch("id")
  end
end
