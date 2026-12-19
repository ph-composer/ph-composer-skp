# frozen_string_literal: true

require "digest"
require "json"

# Stage 0 of #742: times the Windows read, the export preflight and the export walk on one open
# measurement file, hashes their results for the before/after parity check, and splits the time by phase
# with timing wrappers that are inert until `profiled` turns them on. Reads only: nothing here writes to
# the Model. Load with `host_bridge.py eval "load '<this file>'; S0Probe.identity"`.
module S0Probe
  STATS = Hash.new { |hash, label| hash[label] = [0, 0.0] }
  @on = false

  class << self
    attr_accessor :on
  end

  W = PhComposer::Windows
  # Each wrapped method, timed inclusive of what it calls. [owner, method, label, singleton?]
  TARGETS = [
    [W::Units::Actions, :unit_row, "Actions.unit_row", true],
    [W::Units::Actions, :polygons, "Actions.polygons (all outlines)", true],
    [W::Units::Actions, :primary, "Actions.primary", true],
    [W::Units::ReadContext, :initialize, "ReadContext.new", false],
    [W::Units::ReadContext, :polygon, "ReadContext#polygon", false],
    [W::Units::ReadContext, :host, "ReadContext#host", false],
    [W::Units::ReadContext, :outline_index, "ReadContext#outline_index", false],
    [W::Units::ReadContext, :primary_definition, "ReadContext#primary_definition", false],
    [W::Placement::OutlineIndex, :near, "OutlineIndex#near", false],
    [W::Units::State, :findings, "State.findings", true],
    [W::Placement::Fit, :check!, "Fit.check!", true],
    [W::Placement::Polygons, :overlap?, "Polygons.overlap?", true],
    [W::Placement::Plane, :initialize, "Plane.new", false],
    [W::Units::DefinitionIndex, :read, "DefinitionIndex.read", true],
    [W::Units::DefinitionIndex, :resolve, "DefinitionIndex.resolve", true],
    [W::Units::DefinitionPlan, :build, "DefinitionPlan.build", true],
    [W::Units::DefinitionGeometry, :matches?, "DefinitionGeometry.matches?", true],
    [W::Units::WorldGeometry, :map, "WorldGeometry.map", true],
    [W::Units::Occurrences, :all, "Occurrences.all", true],
    [W::ExportAssessment, :run, "ExportAssessment#run", false],
    [W::ExportAssessment, :prepare_outlines, "ExportAssessment#prepare_outlines", false],
    [W::ExportAssessment, :validate_host, "ExportAssessment#validate_host", false],
    [W::ExportAssessment, :validate_definition, "ExportAssessment#validate_definition", false],
    [W::Thermal, :calculate, "Thermal.calculate", true]
  ].freeze

  module_function

  def install
    return if @installed

    TARGETS.each do |owner, name, label, singleton|
      wrapper = Module.new
      wrapper.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{name}(...)
          return super unless S0Probe.on

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super
          ensure
            row = S0Probe::STATS[#{label.dump}]
            row[0] += 1
            row[1] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end
        end
      RUBY
      (singleton ? owner.singleton_class : owner).prepend(wrapper)
    end
    @installed = true
  end

  def identity
    path = Sketchup.active_model.path
    { "file" => File.basename(path), "bytes" => File.size(path), "sha256" => Digest::SHA256.file(path).hexdigest,
      "sketchup" => Sketchup.version, "ruby" => RUBY_VERSION, "extension" => PhComposer::VERSION,
      "build" => PhComposer::BuildIdentity.recorded }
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

  # One `units.all`: time, rows, finding codes and the SHA-256 of the canonical JSON of its value.
  def read_windows
    connected = context
    ms, outcome = timed { PhComposer::API.query(:context => connected, :name => "ph_composer.windows.units.all") }
    raise "units.all #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    units = outcome.fetch("value").fetch("units")
    codes = units.flat_map { |row| row.fetch("findings").map { |finding| finding.fetch("code") } }
    { "ms" => ms, "rows" => units.length, "sha256" => PhComposer::CanonicalJson.digest(outcome.fetch("value")),
      "codes" => codes.tally.sort.to_h }
  end

  # Every contributor's preflight: time, the hash of its findings and their codes.
  def preflight
    session = PhComposer::Sessions.for(Sketchup.active_model)
    ms, findings = timed { PhComposer::Export.preflight_findings(session) }
    { "ms" => ms, "findings" => findings.length, "sha256" => PhComposer::CanonicalJson.digest(findings),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h }
  end

  # The export walk (Export::Collection.build): time, completion and the hash of each section's records.
  def export_walk
    refused = nil
    document = nil
    ms, = timed do
      document = PhComposer::Export::Collection.build(Sketchup.active_model, :run_id => "s0-walk").document
    rescue PhComposer::Export::Blocked => error
      refused = error.respond_to?(:code) ? error.code : error.message
    end
    sections = document ? document.fetch("sections") : {}
    { "ms" => ms, "completed" => refused.nil?, "refused" => refused,
      "windows_sections_sha256" => sections.select { |name, _| name.include?("windows") }
                                           .transform_values { |section| PhComposer::CanonicalJson.digest(section.fetch("records")) } }
  end

  # Runs one of the calls above with the wrappers on, and answers its result beside the phase table.
  def profiled(call)
    install
    STATS.clear
    self.on = true
    result = public_send(call)
    self.on = false
    phases = STATS.sort_by { |_label, (_calls, seconds)| -seconds }.to_h do |label, (calls, seconds)|
      [label, { "calls" => calls, "ms" => (seconds * 1000.0).round(1) }]
    end
    result.merge("phases" => phases)
  ensure
    self.on = false
  end
end
