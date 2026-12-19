# frozen_string_literal: true

require "base64"
require "digest"
require "json"

# Stage 2 of #742: times Windows reads, preflights and export walk on one open measurement file,
# hashes canonical-JSON results for BEFORE/AFTER parity, and splits time by phase with timing wrappers
# that stay inert until `profiled` turns them on. Reads only: nothing here writes to the Model.
# Targets are filtered dynamically so the exact same probe runs on both pre- and post-Stage-2 builds.
module S2Probe
  STATS = Hash.new { |hash, label| hash[label] = [0, 0.0] }
  @on = false

  class << self
    attr_accessor :on
  end

  def self.targets
    w = PhComposer::Windows
    list = [
      [w::Units::Actions, :unit_row, "Actions.unit_row", true],
      [w::Units::Actions, :unit_offsets, "Actions.unit_offsets", true],
      [w::Units::ReadContext, :initialize, "ReadContext.new", false],
      [w::Units::ReadContext, :polygon, "ReadContext#polygon", false],
      [w::Units::ReadContext, :read_polygon, "ReadContext#read_polygon", false],
      [w::Units::ReadContext, :host, "ReadContext#host", false],
      [w::Units::ReadContext, :outline_index, "ReadContext#outline_index", false],
      [w::Units::ReadContext, :primary_definition, "ReadContext#primary_definition", false],
      [w::Units::ReadContext, :definition_index, "ReadContext#definition_index", false],
      [w::Units::ReadContext, :definition_matches?, "ReadContext#definition_matches?", false],
      [w::Units::ReadContext, :transform, "ReadContext#transform", false],
      [w::Units::ReadContext, :authored_outline, "ReadContext#authored_outline", false],
      [w::Units::ReadContext, :host_frame, "ReadContext#host_frame", false],
      [w::Units::State, :findings, "State.findings", true],
      [w::Placement::Fit, :check!, "Fit.check!", true],
      [w::Placement::Fit, :overlap?, "Fit.overlap?", true],
      [w::Placement::Offsets, :from_point, "Offsets.from_point", true],
      [w::Placement::Polygons, :overlap?, "Polygons.overlap?", true],
      [w::Placement::Polygons, :contained?, "Polygons.contained?", true],
      [w::Placement::Plane, :initialize, "Plane.new", false],
      [w::Placement::Plane, :project, "Plane#project", false],
      [w::Placement::Plane, :signed_distance_m, "Plane#signed_distance_m", false],
      [w::Placement::OutlineIndex, :near, "OutlineIndex#near", false],
      [w::Units::DefinitionIndex, :read, "DefinitionIndex.read", true],
      [w::Units::DefinitionIndex, :resolve, "DefinitionIndex.resolve", true],
      [w::Units::DefinitionPlan, :build, "DefinitionPlan.build", true],
      [w::Units::DefinitionGeometry, :matches?, "DefinitionGeometry.matches?", true],
      [w::Units::DefinitionGeometry, :facts_match?, "DefinitionGeometry.facts_match?", true],
      [w::Units::WorldGeometry, :map, "WorldGeometry.map", true],
      [w::Units::WorldGeometry, :parse_transform, "WorldGeometry.parse_transform", true],
      [w::Units::WorldGeometry, :polygon_parsed, "WorldGeometry.polygon_parsed", true],
      [w::Units::WorldGeometry, :map_parsed, "WorldGeometry.map_parsed", true],
      [w::Units::WorldGeometry, :anchor_parsed, "WorldGeometry.anchor_parsed", true],
      [w::Units::Occurrences, :all, "Occurrences.all", true],
      [w::ExportAssessment, :run, "ExportAssessment#run", false],
      [w::ExportAssessment, :prepare_outlines, "ExportAssessment#prepare_outlines", false],
      [w::ExportAssessment, :validate_host, "ExportAssessment#validate_host", false],
      [w::ExportAssessment, :validate_definition, "ExportAssessment#validate_definition", false],
      [w::ExportAssessment, :host_frame, "ExportAssessment#host_frame", false],
      [w::Thermal, :calculate, "Thermal.calculate", true]
    ]
    if w::Placement.const_defined?(:HostFrame)
      list << [w::Placement::HostFrame, :initialize, "HostFrame.new", false]
    end
    if PhComposer.const_defined?(:FaceCapture)
      list << [PhComposer::FaceCapture, :call, "FaceCapture.call", true]
    end
    list
  end

  module_function

  def install
    return if @installed

    wrapped = []
    skipped = []
    S2Probe.targets.each do |owner, name, label, singleton|
      target = singleton ? owner.singleton_class : owner
      unless target.method_defined?(name) || target.private_method_defined?(name)
        skipped << label
        next
      end

      wrapper = Module.new
      wrapper.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{name}(...)
          return super unless S2Probe.on

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super
          ensure
            row = S2Probe::STATS[#{label.dump}]
            row[0] += 1
            row[1] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end
        end
      RUBY
      target.prepend(wrapper)
      wrapped << label
    end
    @wrapped = wrapped
    @skipped = skipped
    @installed = true
  end

  def identity
    path = Sketchup.active_model.path
    {
      "file" => File.basename(path),
      "bytes" => File.size(path),
      "sha256" => Digest::SHA256.file(path).hexdigest,
      "sketchup" => Sketchup.version,
      "ruby" => RUBY_VERSION,
      "pid" => Process.pid,
      "extension" => PhComposer::VERSION,
      "build" => PhComposer::BuildIdentity.recorded
    }
  end

  def context
    session = PhComposer::API.discover.fetch("sessions").find { |row| row.fetch("active") }.fetch("id")
    PhComposer::API.connect(:session_id => session)
  end

  def timed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    value = yield
    [((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0).round(1), value]
  end

  def normalize_cursor(cursor)
    return nil unless cursor.is_a?(String)

    parsed = JSON.parse(Base64.strict_decode64(cursor))
    parsed.delete("session")
    parsed
  end

  def read_windows
    connected = context
    ms, outcome = timed { PhComposer::API.query(:context => connected, :name => "ph_composer.windows.units.all") }
    raise "units.all #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    units = value.fetch("units")
    codes = units.flat_map { |row| row.fetch("findings").map { |finding| finding.fetch("code") } }
    {
      "ms" => ms,
      "rows" => units.length,
      "sha256" => PhComposer::CanonicalJson.digest(value),
      "codes" => codes.tally.sort.to_h
    }
  end

  def units_list
    connected = context
    ms, outcome = timed do
      PhComposer::API.query(:context => connected, :name => "ph_composer.windows.units.list",
                            :params => { "limit" => 50 })
    end
    raise "units.list #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value").dup
    value["next_cursor"] = normalize_cursor(value["next_cursor"]) if value["next_cursor"].is_a?(String)
    units = value.fetch("units")
    {
      "ms" => ms,
      "rows" => units.length,
      "sha256" => PhComposer::CanonicalJson.digest(value)
    }
  end

  def glazed_area
    connected = context
    ms, outcome = timed do
      PhComposer::API.query(:context => connected, :name => "ph_composer.windows.units.glazed_area_by_face")
    end
    raise "glazed_area #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    {
      "ms" => ms,
      "faces" => value.fetch("faces").length,
      "sha256" => PhComposer::CanonicalJson.digest(value)
    }
  end

  def windows_preflight
    connected = context
    ms, outcome = timed do
      PhComposer::API.query(:context => connected, :name => "ph_composer.windows.export_preflight")
    end
    raise "windows.export_preflight #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    findings = value.fetch("findings")
    {
      "ms" => ms,
      "findings" => findings.length,
      "sha256" => PhComposer::CanonicalJson.digest(value),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h
    }
  end

  def preflight
    session = PhComposer::Sessions.for(Sketchup.active_model)
    ms, findings = timed { PhComposer::Export.preflight_findings(session) }
    {
      "ms" => ms,
      "findings" => findings.length,
      "sha256" => PhComposer::CanonicalJson.digest(findings),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h
    }
  end

  def export_walk
    refused = nil
    extraction = nil
    ms, = timed do
      extraction = PhComposer::Export::Collection.build(Sketchup.active_model, :run_id => "s2-walk")
    rescue PhComposer::Export::Blocked => error
      refused = error.respond_to?(:code) ? error.code : error.message
    end
    sections = extraction ? extraction.document.fetch("sections") : {}
    findings = extraction ? extraction.findings : []
    {
      "ms" => ms,
      "completed" => refused.nil?,
      "refused" => refused,
      "windows_sections_sha256" => sections.select { |name, _| name.include?("windows") }
                                           .transform_values do |section|
                                             PhComposer::CanonicalJson.digest(section.fetch("records"))
                                           end,
      "findings_sha256" => PhComposer::CanonicalJson.digest(findings)
    }
  end

  def profiled(call)
    install
    STATS.clear
    self.on = true
    result = public_send(call)
    self.on = false
    phases = STATS.sort_by { |_label, (_calls, seconds)| -seconds }.to_h do |label, (calls, seconds)|
      [label, { "calls" => calls, "ms" => (seconds * 1000.0).round(1) }]
    end
    result.merge("phases" => phases, "skipped" => @skipped)
  ensure
    self.on = false
  end
end
