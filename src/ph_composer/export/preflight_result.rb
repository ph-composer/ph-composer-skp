# frozen_string_literal: true

module PhComposer
  module Export
    # An exporter's registered name, such as `metr`, by the one rule the Python registry also applies
    # (Exporters::NAME_PATTERN).
    EXPORTER_NAME = { "type" => "string", "pattern" => Exporters::NAME_PATTERN }.freeze

    # What every contributor's preflight query answers (Dispatch#export_preflight): findings that
    # describe what blocks or weakens export, and repairs the user may choose to run first. A
    # contributor publishes this as its preflight result schema so a client reads one shape. A finding
    # about an exporter's file names that exporter in `blocks` or `exporters`, so the HBJSON export and
    # its readiness follow `blocks_export` alone.
    PREFLIGHT_RESULT = {
      "type" => "object", "additionalProperties" => false, "required" => %w[findings repairs],
      "properties" => {
        "findings" => {
          "type" => "array",
          "items" => {
            "type" => "object", "additionalProperties" => false,
            "required" => %w[code section object_id message blocks_export],
            "properties" => {
              "code" => { "type" => "string" }, "section" => { "type" => "string" },
              "object_id" => { "type" => %w[string null], "description" => "The record the finding is about." },
              "message" => { "type" => "string" },
              "blocks_export" => { "type" => "boolean", "description" => "Whether it blocks Export HBJSON." },
              "blocks" => {
                "type" => "array", "minItems" => 1, "items" => EXPORTER_NAME,
                "description" => "The exporters it blocks, by name, whatever blocks_export says. Absent, it blocks " \
                                 "none."
              },
              "exporters" => {
                "type" => "array", "minItems" => 1, "items" => EXPORTER_NAME,
                "description" => "The only exporters it is about, by name. Absent, it is about the HBJSON as well; " \
                                 "present, an HBJSON export leaves it out of its report."
              },
              "locate" => {
                "type" => "object", "additionalProperties" => false, "required" => %w[name params],
                "description" => "A view command that shows what the finding is about.",
                "properties" => { "name" => { "type" => "string" }, "params" => { "type" => "object" } }
              }
            }
          }
        },
        "repairs" => {
          "type" => "array",
          "items" => {
            "type" => "object", "additionalProperties" => false,
            "required" => %w[id label checked action params],
            "description" => "An action the export workflow offers to run before exporting.",
            "properties" => {
              "id" => { "type" => "string" }, "label" => { "type" => "string" }, "checked" => { "type" => "boolean" },
              "action" => { "type" => "string" }, "params" => { "type" => "object" }
            }
          }
        }
      }
    }.freeze

    # Refuses, as an internal error, a finding about an exporter's file alone that would block the HBJSON
    # export: `blocks_export` is the HBJSON's, so such a row names its exporters in `blocks` instead.
    def self.check_finding!(finding)
      return finding unless finding.key?("exporters") && finding["blocks_export"]

      raise InternalError, "A finding about an exporter's file alone blocks that exporter through blocks, " \
                           "never the HBJSON through blocks_export."
    end

    # Whether `name` is one export contributor's preflight. Asked for by itself (Dispatch) it starts from the Model as
    # it is, as the whole preflight does once for all of them.
    def self.preflight_query?(name, registry)
      registry.export_contributors.each_value.any? { |contributor| contributor.preflight == name }
    end

    # Every export contributor's preflight findings for `session` as it is now, each checked by check_finding!.
    # A started export (Task) reads them once, at the revision it exports, so it stops on what blocks it and its
    # report carries the warnings the preflight showed. Starting it was granted, so the read
    # asks for no grant of its own, as a menu item's availability read does (Commands); a result outside
    # PREFLIGHT_RESULT is an internal error.
    def self.preflight_findings(session, registry = Registry.current, scope: nil)
      session.reread_containers
      SnapshotReads.shared do |reads|
        registry.export_contributors.values.sort_by(&:name).filter_map(&:preflight).flat_map do |name|
          declaration = registry.queries.fetch(name)
          request = HandlerRequest.for(session, :owner => declaration.owner, :name => name,
                                                :registry => registry, :snapshot_reads => reads, :scope => scope)
          value = declaration.handler.call(request)
          unless JsonSchema.validate(value, PREFLIGHT_RESULT).empty?
            raise InternalError, "#{name} returned a preflight outside its schema."
          end

          value.fetch("findings").each { |finding| check_finding!(finding) }
        end
      end
    end

    # The warnings, the non-blocking findings, of `findings`, less those only about an exporter's file
    # (`exporters`), which the exporter's own report section lists (exporter_warnings).
    def self.preflight_warnings(session, findings = preflight_findings(session))
      findings.reject { |finding| finding.fetch("blocks_export") || finding.key?("exporters") }
    end

    # The findings about exporter `name`'s file alone that block nothing, for its report section.
    def self.exporter_warnings(findings, name)
      findings.select do |finding|
        Array(finding["exporters"]).include?(name) && !Array(finding["blocks"]).include?(name) &&
          !finding.fetch("blocks_export")
      end
    end

    # The findings that block the HBJSON export, whatever their code: a started export stops on any of them.
    def self.hbjson_blockers(findings)
      findings.select { |finding| finding.fetch("blocks_export") }
    end

    # The findings that block exporter `name`: those naming it in `blocks`.
    def self.exporter_blockers(findings, name)
      findings.select { |finding| Array(finding["blocks"]).include?(name) }
    end

    # What an approved destination holds now and, as `problem`, why start_export would refuse it (the
    # same check Tasks#start makes), or nil, so a caller learns before starting what the start refuses. With
    # `exporter` (Exporters::Declared) the state covers that exporter's file beside the pair too, as a start
    # with that exporter compares it.
    def self.destination_report(location, exporter = nil)
      problem = nil
      held = ApprovedLocations.observe(location) do |path|
        problem = ArtifactPair.destination_problem(path)
        ArtifactPair.state(path, :beside => Exporters.files(path, exporter))
      end
      held.merge("problem" => problem)
    end
  end
end
