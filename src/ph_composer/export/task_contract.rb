# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Export
    # The export task methods' public descriptions (PhComposer::API start_export and its siblings). A
    # file export is not a Model mutation, so these are not registered actions: they are shell-owned
    # task methods with their own grant. `API.describe(name:)` answers each from here, so a client can
    # call them from their declarations alone. Each params key is the method's keyword argument.
    module TaskContract
      TASK_ID = { "type" => "string", "description" => "task_id from start_export." }.freeze #: Hash[String, untyped]
      FILE = { "type" => "object", "required" => %w[path sha256 bytes],
               "properties" => { "path" => { "type" => "string" }, "sha256" => { "type" => "string" },
                                 "bytes" => { "type" => "integer" } } }.freeze #: Hash[String, untyped]
      EMPTY_MAP = {} #: Hash[String, untyped]
      EMPTY_MAP.freeze
      ARTIFACTS = {
        "type" => "object", "required" => %w[run_id source_revision export_generation hbjson report],
        "description" => "Where the written pair is and what its bytes hash to, for the caller that started the " \
                         "task only. Read the files with your own tools and compare the SHA-256 before parsing: a " \
                         "later export to the same destination replaces them.",
        "properties" => { "run_id" => { "type" => "string" }, "source_revision" => { "type" => "integer" },
                          "export_generation" => { "type" => "integer" },
                          "location" => { "type" => %w[object null] }, "hbjson" => FILE, "report" => FILE }
          .merge(Exporters::ALL.keys.each_with_object(EMPTY_MAP.dup) { |name, map| map[name] = FILE })
      }.freeze #: Hash[String, untyped]
      EXPORTER = {
        "type" => "string", "enum" => Exporters::ALL.keys,
        "description" => "A declared exporter's name, such as metr: its file is converted from the run's HBJSON and " \
                         "written beside the pair with the same stem."
      }.freeze #: Hash[String, untyped]
      OUTCOME = {
        "type" => %w[object null],
        "description" => "Null until the task ends; then the outcome shape every call answers with.",
        "required" => %w[status code message effect],
        "properties" => {
          "status" => { "type" => "string", "enum" => %w[completed refused failed cancelled] },
          "code" => { "type" => "string", "description" => "export.complete, export.blocked, export.cancelled " \
                                                           "and so on; a completed run with an exporter can also " \
                                                           "end export.exporter_failed or " \
                                                           "export.exporter_not_written, its pair written." },
          "message" => { "type" => "string" }, "effect" => { "type" => "string" },
          "revision" => { "type" => %w[integer null] },
          "value" => { "type" => %w[object null],
                       "description" => "When completed: the compact result and, for a start from an approved " \
                                        "location, that location's id and label; with an exporter, exporter: " \
                                        "its name and state, and when it failed its stage, message and subject. " \
                                        "Only the caller that started the task, once the pair is written, also " \
                                        "gets artifacts.",
                       "properties" => { "artifacts" => ARTIFACTS } },
          "affected" => { "type" => "array" }, "findings" => { "type" => "array" },
          "detail" => { "type" => %w[object null] }, "proposal_digest" => { "type" => %w[string null] }
        }
      }.freeze #: Hash[String, untyped]
      SUMMARY = { "type" => %w[object null], "description" => "Its canonical JSON text's size and SHA-256.",
                  "properties" => { "bytes" => { "type" => "integer" },
                                    "sha256" => { "type" => "string" } } }.freeze #: Hash[String, untyped]
      SOURCE = {
        "type" => "object", "required" => %w[revision export_generation],
        "description" => "The Model revision and content generation the run read, captured when it started; null " \
                         "only for a task that failed before it read anything.",
        "properties" => { "revision" => { "type" => %w[integer null] },
                          "export_generation" => { "type" => %w[integer null] } }
      }.freeze #: Hash[String, untyped]
      DIAGNOSTICS = {
        "type" => %w[object null],
        "description" => "Null until the task ends; then what it kept, which export_status with part reads: the " \
                         "finding counts, and the generated report and compact result as size and digest, or null.",
        "properties" => {
          "findings" => { "type" => "integer" }, "blocking" => { "type" => "integer" },
          "report" => SUMMARY, "result" => SUMMARY,
          "report_absent" => { "type" => %w[string null], "enum" => ["no_translation", "not_rendered", nil],
                               "description" => "Why no report was kept: no_translation when the run ended before " \
                                                "translation answered, not_rendered when it stopped after." }
        }
      }.freeze #: Hash[String, untyped]
      STATUS = {
        "type" => "object", "additionalProperties" => false,
        "required" => %w[task_id stage count cancellable source diagnostics outcome],
        "description" => "One task's progress. Never carries the canonical HBJSON bytes.",
        "properties" => {
          "task_id" => { "type" => "string" },
          "stage" => { "type" => "string",
                       "enum" => %w[queued reading translating checking converting writing finished] },
          "count" => { "type" => "integer", "minimum" => 0, "description" => "Entities read so far." },
          "cancellable" => { "type" => "boolean", "description" => "False once writing starts or the task ended." },
          "exporter" => { "type" => "string", "description" => "The run's exporter, such as metr, or absent." },
          "source" => SOURCE, "diagnostics" => DIAGNOSTICS, "outcome" => OUTCOME
        }
      }.freeze #: Hash[String, untyped]
      EMPTY_PROPERTIES = EMPTY_MAP.dup.freeze #: Hash[String, untyped]
      EMPTY_PARAMS = EMPTY_MAP.dup.freeze #: Hash[String, untyped]
      NO_PARAMS = {
        "type" => "object", "additionalProperties" => false, "properties" => EMPTY_PROPERTIES
      }.freeze #: Hash[String, untyped]
      TASK_PARAMS = { "type" => "object", "additionalProperties" => false, "required" => ["task_id"],
                      "properties" => { "task_id" => TASK_ID } }.freeze #: Hash[String, untyped]
      COMPACT = {
        "type" => "boolean",
        "description" => "Leave the findings, the result and the report out of the outcome; diagnostics " \
                         "counts them and export_status with part reads them."
      }.freeze #: Hash[String, untyped]
      # The filters and page of a part read (Export::DiagnosticPages); totals beside a page count the whole list.
      FILTERS = {
        "codes" => { "type" => "array", "minItems" => 1, "items" => { "type" => "string" },
                     "description" => "Only findings with one of these codes." },
        "blocks_export" => { "type" => "boolean", "description" => "Only blocking findings, or only warnings." },
        "object_id" => { "type" => "string", "description" => "Only findings about this record." },
        "row" => { "type" => "array", "minItems" => 1, "maxItems" => 2, "items" => { "type" => "integer" },
                   "description" => "One row whole, by the row key a page gave, as fragments." },
        "limit" => Pages::LIMIT,
        "cursor" => { "type" => "string", "description" => "next_cursor from the previous page or fragment of the " \
                                                           "same read." }
      }.freeze #: Hash[String, untyped]
      PREFLIGHT_OPTIONS = {
        "compact" => { "type" => "boolean",
                       "description" => "Counts by owner and code, blocking and warnings, and the destination, in " \
                                        "place of the lists." },
        "part" => { "type" => "string", "enum" => %w[findings repairs],
                    "description" => "One filtered page of findings or repairs, bound to this revision." },
        "owner" => { "type" => "string", "description" => "Only one feature's rows, by its id." },
        "exporter" => EXPORTER.merge("description" => "With location, the destination's state also covers this " \
                                                      "exporter's file beside the pair, as a start with it compares; " \
                                                      "with compact, ready also needs no finding that blocks it.")
      }.merge(FILTERS).freeze #: Hash[String, untyped]
      STATUS_OPTIONS = {
        "compact" => COMPACT,
        "part" => { "type" => "string", "enum" => %w[findings report result outcome file exporter],
                    "description" => "What the ended task kept: a filtered page of findings, or the generated " \
                                     "report, the compact result, the whole outcome (a long failure message " \
                                     "included), the HBJSON file it wrote or its exporter's failure (name, stage, " \
                                     "message, subject and detail, target.not_found when none failed) as " \
                                     "fragments. Never reads the Model or exports again." }
      }.merge(FILTERS).freeze #: Hash[String, untyped]
      ROW = {
        "type" => "object", "description" => "A row as its whole list holds it, with owner (a preflight row) and " \
                                             "row, its key; message cut at 512 characters and a locate or params " \
                                             "over 1 KiB given as locate_summary or params_summary, each named in " \
                                             "truncated."
      }.freeze #: Hash[String, untyped]
      PART_PAGE = {
        "type" => "object",
        "description" => "With part and no row: findings or repairs, one page; total, the rows matching the " \
                         "filters; unfiltered_total, every row of the part. With row, or a report, result, " \
                         "outcome or file part: fragment and next_cursor, the canonical JSON text to join and " \
                         "check against its sha256. The file part's joined text parses to one string, the " \
                         "HBJSON file's text, whose UTF-8 bytes hash to file.sha256, the receipt's.",
        "properties" => {
          "part" => { "type" => "string" }, "findings" => { "type" => "array", "items" => ROW },
          "repairs" => { "type" => "array", "items" => ROW }, "total" => { "type" => "integer" },
          "unfiltered_total" => { "type" => "integer" }, "row" => { "type" => "array" },
          "fragment" => Fragments::FRAGMENT, "next_cursor" => Pages::NEXT_CURSOR,
          "file" => { "type" => "object", "description" => "The written HBJSON's sha256 and bytes, as its receipt " \
                                                           "in artifacts gives them.",
                      "properties" => { "sha256" => { "type" => "string" }, "bytes" => { "type" => "integer" } } },
          "task_id" => { "type" => "string" }, "source" => SOURCE
        }
      }.freeze #: Hash[String, untyped]
      COUNTS = {
        "type" => "object",
        "description" => "With compact: ready (nothing the preflight checks blocks, and the destination, when " \
                         "named, has no problem; translation still checks the HBJSON), totals, by_owner and by_code " \
                         "over the whole preflight, and destination.",
        "properties" => { "ready" => { "type" => "boolean" }, "totals" => { "type" => "object" },
                          "by_owner" => { "type" => "array" }, "by_code" => { "type" => "array" },
                          "destination" => { "type" => "object" } }
      }.freeze #: Hash[String, untyped]
      EXAMPLE_TASK = { "task_id" => "export_0123456789abcdef01234567" }.freeze #: Hash[String, String]

      TASKS = {
        "export_preflight" => {
          "capability" => "read", "examples" => [EMPTY_PARAMS, { "location" => "location_AAAAAAAAAAAA" }],
          "params" => {
            "type" => "object", "additionalProperties" => false, "properties" => {
              "location" => { "type" => "string", "minLength" => 1,
                              "description" => "An approved destination's id, to report what it holds now." }
            }.merge(PREFLIGHT_OPTIONS)
          },
          "compact_result" => COUNTS, "part_result" => PART_PAGE,
          "result" => PREFLIGHT_RESULT.merge("properties" => PREFLIGHT_RESULT.fetch("properties").merge(
            "destination" => {
              "type" => "object", "additionalProperties" => false, "required" => %w[exists state problem],
              "description" => "With location: whether the pair exists and its state, and problem, why " \
                               "start_export refuses the destination itself (a name without .hbjson, or half " \
                               "of a prior pair), null when it does not. An existing pair is still replaced " \
                               "only with replace and this state as the location's expected_destination.",
              "properties" => { "exists" => { "type" => "boolean" }, "state" => { "type" => %w[string null] },
                                "problem" => { "type" => %w[string null] } }
            }
          )),
          "description" => "Every export contributor's findings and the repairs it offers, before starting. compact " \
                           "counts them; part pages one list, filtered by owner, codes, blocks_export or object_id, " \
                           "and row reads one row whole. A page's cursor expires when the Model changes."
        },
        "start_export" => {
          "capability" => "export",
          "description" => "Start one export of the canonical HBJSON and its report to a destination the user " \
                           "approved (ph_composer.locations.approve_destination). An existing pair is replaced only " \
                           "with replace and the expected_destination export_preflight reported; one task runs " \
                           "per Model at a time. With expected_revision, a Model at another revision refuses " \
                           "revision.stale and starts nothing, and one that changes before the run has read it " \
                           "fails the task revision.stale. A preflight finding with blocks_export refuses the run " \
                           "export.blocked before translation, with nothing written. With exporter, the run also " \
                           "converts its HBJSON to that exporter's file, written beside the pair with the same " \
                           "stem (metr: name.metr.json; wufi, for WUFI-Passive: name.wufi.xml); " \
                           "a finding that blocks the exporter refuses the run export.blocked, the replace " \
                           "consent and expected_destination cover all three files, and a failed conversion " \
                           "still writes the pair and ends export.exporter_failed.",
          "params" => {
            "type" => "object", "additionalProperties" => false, "required" => ["location"],
            "properties" => {
              "location" => ApprovedLocations.param("save_file"),
              "expected_revision" => { "type" => "integer",
                                       "description" => "The revision the caller last read; the run exports that " \
                                                        "revision or none." },
              "exporter" => EXPORTER
            }
          },
          "result" => STATUS,
          "examples" => [{ "location" => { "id" => "location_AAAAAAAAAAAA" } },
                         { "location" => { "id" => "location_AAAAAAAAAAAA" }, "expected_revision" => 12 },
                         { "location" => { "id" => "location_AAAAAAAAAAAA" }, "exporter" => "metr" }]
        },
        "export_status" => {
          "capability" => "export",
          "params" => TASK_PARAMS.merge("properties" => TASK_PARAMS.fetch("properties").merge(STATUS_OPTIONS)),
          "result" => STATUS, "part_result" => PART_PAGE,
          "examples" => [EXAMPLE_TASK, EXAMPLE_TASK.merge("compact" => true),
                         EXAMPLE_TASK.merge("part" => "findings", "blocks_export" => true)],
          "description" => "Poll one task this caller started; compact while polling. Once it ended, part reads " \
                           "what it kept, bound to this task and not the Model: findings a page at a time, the " \
                           "report, the result or the written HBJSON file in fragments; before that part refuses " \
                           "task.running. The file part refuses artifact.none for a task that wrote no file and " \
                           "artifact.changed once the file no longer hashes to its receipt. An expired or " \
                           "other-Model handle refuses task.expired; another caller's refuses task.foreign."
        },
        "cancel_export" => {
          "capability" => "export", "params" => TASK_PARAMS, "result" => STATUS, "examples" => [EXAMPLE_TASK],
          "description" => "Cancel a task this caller started before it starts writing; nothing is " \
                           "written. Another caller's refuses task.foreign."
        },
        "latest_export" => {
          "capability" => "export",
          "params" => NO_PARAMS.merge("properties" => { "compact" => COMPACT }),
          "result" => STATUS.merge("type" => %w[object null]),
          "examples" => [EMPTY_PARAMS, { "compact" => true }],
          "description" => "The most recent retained task this caller started, or null; another caller's tasks are " \
                           "not shown."
        }
      }.freeze #: Hash[String, Hash[String, untyped]]

      module_function

      # The bounded-read options of task method `name` as given, nil values dropped, checked against its params
      # schema; the method's own keys (location, task_id) are checked where they are used.
      #
      # @rbs (String name, Hash[String | Symbol, untyped] options) -> Hash[String, untyped]
      def check_options!(name, options)
        given = options.transform_keys(&:to_s).compact
        properties = TASKS.fetch(name).dig("params", "properties").reject { |key, _schema|
          %w[location task_id].include?(key)
        }
        schema = { "type" => "object", "additionalProperties" => false, "properties" => properties }
        problem = JsonSchema.validate(given, schema).first
        raise CodedError.new("params.invalid", "The request is not valid: #{problem}.") if problem

        given
      end

      # @rbs (String name) -> Hash[String, untyped]?
      def describe(name)
        task = TASKS[name]
        task && DeepCopy.call({ "kind" => "task", "name" => name, "owner" => "ph_composer.export" }.merge(task))
      end
    end
  end
end
