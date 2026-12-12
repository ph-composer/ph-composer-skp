# frozen_string_literal: true

require "digest"
require "json"

# Stage 0 of #748: times Spaces and Programs preflights, Spaces reads, aggregate preflight, and the
# panel refresh split by section and query handler on one open measurement file, hashes results for
# before/after parity, and splits time by phase with wrappers inert until `profiled` turns them on.
# Reads only until `panel_start`, which moves `Interaction edit target` 1 mm without saving.
module S0Probe748
  STATS = Hash.new { |hash, label| hash[label] = [0, 0.0] }
  EDIT_GROUP = "Interaction edit target"
  @on = false

  class << self
    attr_accessor :on
  end

  S = PhComposer::Spaces
  P = PhComposer::Programs
  Z = PhComposer::Zones

  TARGETS = [
    [S::ExportProjection, :preflight, "Spaces::ExportProjection.preflight", true],
    [S::ExportProjection, :offset_findings, "Spaces::ExportProjection.offset_findings", true],
    [S::ExportProjection, :metadata_findings, "Spaces::ExportProjection.metadata_findings", true],
    [S::ExportProjection, :without_spaces_findings, "Spaces::ExportProjection.without_spaces_findings", true],
    [S::ExportProjection, :left_out_owner, "Spaces::ExportProjection.left_out_owner", true],
    [S::ExportProjection, :floorless_rows, "Spaces::ExportProjection.floorless_rows", true],
    [S::Reads, :all, "Spaces::Reads.all", true],
    [S::Reads, :assemble, "Spaces::Reads.assemble", true],
    [S::Reads, :space_row, "Spaces::Reads.space_row", true],
    [S::Reads, :volume_row, "Spaces::Reads.volume_row", true],
    [S::Reads, :zone_rows, "Spaces::Reads.zone_rows", true],
    [S::Reads, :totals, "Spaces::Reads.totals", true],
    [S::Occurrences, :scan, "Spaces::Occurrences.scan", true],
    [S::Membership, :zone_row, "Spaces::Membership.zone_row", true],
    [S::Extents, :outside?, "Spaces::Extents.outside?", true],
    [S::FloorOverlap, :any?, "Spaces::FloorOverlap.any?", true],
    [PhComposer::FaceCapture, :call, "FaceCapture.call", true],
    [PhComposer::FaceCapture, :measure, "FaceCapture.measure", true],
    [Z::ExportProjection, :left_out_zones, "Zones::ExportProjection.left_out_zones", true],
    [Z::Occurrences, :zones, "Zones::Occurrences.zones", true],
    [Z::Occurrences, :faces, "Zones::Occurrences.faces", true],
    [Z, :all, "Zones.all", true],
    [Z::Faces, :all, "Zones::Faces.all", true],
    [P::ProgramPreflight, :call, "ProgramPreflight.call", true],
    [P::ProgramPreflight, :floor_areas, "ProgramPreflight.floor_areas", true],
    [P::ProgramPreflight, :exported, "ProgramPreflight.exported", true],
    [P::ProgramPreflight, :catalog, "ProgramPreflight.catalog", true],
    [P::ProgramPreflight, :read_rows, "ProgramPreflight.read_rows", true],
    [P::ProgramPreflight, :locate_params, "ProgramPreflight.locate_params", true],
    [P::OccupancyState, :read, "OccupancyState.read", true],
    [P::OccupancyReads, :build, "OccupancyReads.build", true],
    [P::OccupancyReads, :zone_row, "OccupancyReads.zone_row", true],
    [P::OccupancyReads, :zone_findings, "OccupancyReads.zone_findings", true],
    [P::OccupancyReads, :across?, "OccupancyReads.across?", true],
    [P::OccupancyReads, :segment_row, "OccupancyReads.segment_row", true],
    [P::OccupancyReads::Inputs, :initialize, "OccupancyReads::Inputs#initialize", false],
    [P::ExportPlan, :findings, "ExportPlan.findings", true],
    [PhComposer::Dispatch, :query, "Dispatch#query", false]
  ].freeze

  module_function

  def install
    return if @installed

    TARGETS.each do |owner, name, label, singleton|
      wrapper = Module.new
      if owner == PhComposer::Dispatch && name == :query
        wrapper.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def query(context, query_name, params, snapshot_reads: nil)
            return super unless S0Probe748.on

            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            begin
              super
            ensure
              elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
              [#{label.dump}, "query:\#{query_name}"].each do |key|
                row = S0Probe748::STATS[key]
                row[0] += 1
                row[1] += elapsed
              end
            end
          end
        RUBY
      else
        wrapper.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}(...)
            return super unless S0Probe748.on

            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            begin
              super
            ensure
              row = S0Probe748::STATS[#{label.dump}]
              row[0] += 1
              row[1] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
            end
          end
        RUBY
      end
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

  def preflight_query(query_name)
    connected = context
    ms, outcome = timed { PhComposer::API.query(:context => connected, :name => query_name) }
    raise "#{query_name} #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    findings = value.fetch("findings")
    repairs = value.fetch("repairs")
    { "ms" => ms, "findings" => findings.length, "repairs" => repairs.length,
      "sha256" => PhComposer::CanonicalJson.digest(value),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h }
  end

  def read_spaces_preflight
    preflight_query("ph_composer.spaces.export_preflight")
  end

  def read_programs_preflight
    preflight_query("ph_composer.programs.export_preflight")
  end

  def read_spaces
    connected = context
    ms, outcome = timed { PhComposer::API.query(:context => connected, :name => "ph_composer.spaces.all") }
    raise "spaces.all #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    { "ms" => ms, "rows" => value.fetch("spaces").length,
      "sha256" => PhComposer::CanonicalJson.digest(value) }
  end

  def export_preflight
    session = PhComposer::Sessions.for(Sketchup.active_model)
    ms, findings = timed { PhComposer::Export.preflight_findings(session) }
    { "ms" => ms, "findings" => findings.length,
      "sha256" => PhComposer::CanonicalJson.digest(findings),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h }
  end

  def api_export_preflight
    connected = context
    ms, outcome = timed { PhComposer::API.export_preflight(:context => connected) }
    raise "API.export_preflight #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    value = outcome.fetch("value")
    findings = value.fetch("findings")
    { "ms" => ms, "findings" => findings.length, "repairs" => value.fetch("repairs").length,
      "sha256" => PhComposer::CanonicalJson.digest(value),
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h }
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
    result.merge("phases" => phases)
  ensure
    self.on = false
  end

  def panel_open
    PhComposerInteractionProbe.install
    PhComposer::Panel.show
    { "session" => PhComposer::Sessions.current.id }
  end

  def panel_start
    model = Sketchup.active_model
    target = model.entities.grep(Sketchup::Group).find { |group| group.name == EDIT_GROUP }
    raise "The edit target is absent." unless target

    started = PhComposerInteractionProbe.start
    begin
      raise "Reopen the panel: its page is not attached." if started[:web_needs_reopen]

      @edit_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
      model.start_operation("Stage0 measure edit", true)
      target.transform!(Geom::Transformation.translation([0, 0, 1.mm]))
      raise "The edit did not commit." unless model.commit_operation
    rescue StandardError
      PhComposerInteractionProbe.stop
      raise
    end
    { "capture" => started[:capture] }
  end

  def panel_stop
    result = PhComposerInteractionProbe.stop
    events = result.fetch(:events)
    after = events.select { |event| event[:at_ms] >= @edit_ms }
    frames = after.select { |event| event[:name] == "web.frame" }
    sum = ->(name) { after.select { |event| event[:name] == name }.sum { |event| event[:ms] }.round(1) }
    last_frame = frames.map { |event| event[:at_ms] }.max

    sections = after.select { |event| event[:name] == "snapshot.section" }
                    .group_by { |event| event[:section] }
                    .transform_values do |rows|
                      {
                        "calls" => rows.length,
                        "ms" => rows.sum { |row| row[:ms] }.round(1),
                        "query" => rows.first[:query],
                        "outcome" => rows.last[:outcome]
                      }
                    end
                    .sort_by { |_section, info| -info["ms"] }
                    .to_h

    handlers = after.select { |event| event[:name] == "query.handler" }
                    .group_by { |event| event[:query] }
                    .transform_values do |rows|
                      {
                        "calls" => rows.length,
                        "ms" => rows.sum { |row| row[:ms] }.round(1),
                        "max_ms" => rows.map { |row| row[:ms] }.max.round(1),
                        "inventory" => rows.any? { |row| row[:inventory] }
                      }
                    end
                    .sort_by { |_query, info| -info["ms"] }
                    .to_h

    builds = after.select { |event| event[:name] == "snapshot.build" }.map do |event|
      { "build" => event[:build], "ms" => event[:ms].round(1), "wall_ms" => event[:wall_ms]&.round(1) }
    end

    {
      "edit_to_last_frame_ms" => last_frame && (last_frame - @edit_ms).round(1),
      "frames" => frames.length,
      "ruby_turns_ms" => sum.call("panel.snapshot.turn"),
      "snapshot_ms" => sum.call("panel.snapshot"),
      "web_receive_ms" => sum.call("web.receive"),
      "inventory_handlers" => after.count { |event| event[:name] == "query.handler" && event[:inventory] },
      "incomplete_snapshots" => after.count { |event| event[:name] == "snapshot.incomplete" },
      "dropped" => result.fetch(:dropped),
      "builds" => builds,
      "sections" => sections,
      "query_handlers" => handlers
    }
  end
end
