# frozen_string_literal: true
require "json"
# Issue 751: timings, result digests and walk counts of the preflight and Zones reads. Reads only.
module Probe751
  COUNTS = Hash.new { |hash, key| hash[key] = [0, 0.0] }
  @on = false
  class << self; attr_accessor :on; end
  Z = PhComposer::Zones
  S = PhComposer::Spaces
  TARGETS = [[Z::Occurrences, :scan_zones], [Z::Occurrences, :scan], [Z::Occurrences, :component_findings],
             [Z::Occurrences, :ownership_findings], [Z::Occurrences, :scan_faces], [Z::Repair, :orphans],
             [Z::ExportProjection, :left_out_zones], [S::Occurrences, :scan], [S::ExportProjection, :metadata_findings],
             [S::ExportProjection, :offset_findings], [PhComposer::Export::MetadataCheck, :entity_records],
             [PhComposer::Export::MetadataCheck, :record_carriers],
             [PhComposer::Export::GeometrySnapshot, :capture]].freeze
  module_function

  def install
    return if @installed
    TARGETS.each do |owner, name|
      next unless owner.respond_to?(name, true)
      label = "#{owner.name.sub('PhComposer::', '')}.#{name}"
      wrapper = Module.new
      wrapper.module_eval(<<~RUBY)
        def #{name}(...)
          return super unless Probe751.on
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super
          ensure
            row = Probe751::COUNTS[#{label.dump}]
            row[0] += 1
            row[1] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end
        end
      RUBY
      owner.singleton_class.prepend(wrapper)
    end
    @installed = true
  end

  def context
    PhComposer::API.connect(:session_id => PhComposer::Sessions.current.id, :capabilities => ["read"])
  end

  def value(outcome)
    raise "#{outcome['status']} #{outcome['code']}" unless outcome["status"] == "completed"
    outcome.fetch("value")
  end

  def calls
    ctx = context
    query = ->(name) { -> { value(PhComposer::API.query(:context => ctx, :name => name)) } }
    { "zones.inventory" => query.call("ph_composer.zones.inventory"),
      "zones.export_preflight" => query.call("ph_composer.zones.export_preflight"),
      "spaces.export_preflight" => query.call("ph_composer.spaces.export_preflight"),
      "programs.export_preflight" => query.call("ph_composer.programs.export_preflight"),
      "thermal_bridges.export_preflight" => query.call("ph_composer.thermal_bridges.export_preflight"),
      "windows.export_preflight" => query.call("ph_composer.windows.export_preflight"),
      "Export.preflight_findings" => -> { PhComposer::Export.preflight_findings(PhComposer::Sessions.current) },
      "API.export_preflight" => -> { value(PhComposer::API.export_preflight(:context => ctx)) },
      "Snapshot.build" => -> { PhComposer::Snapshot.build(ctx).fetch("sections").transform_values { |row| row["value"] } } }
  end

  def run(name, times = 5)
    call = calls.fetch(name)
    ms = []
    result = nil
    times.times do
      GC.start
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = call.call
      ms << ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(1)
    end
    sha = PhComposer::CanonicalJson.digest(result) rescue "undigestable"
    install
    COUNTS.clear
    self.on = true
    call.call
    self.on = false
    { "call" => name, "ms" => ms, "median" => ms.sort[ms.length / 2], "sha256" => sha,
      "walks" => COUNTS.to_h { |key, (n, s)| [key, [n, (s * 1000).round(1)]] } }
  ensure
    self.on = false
  end

  def identity
    model = Sketchup.active_model
    { "file" => File.basename(model.path), "bytes" => File.size(model.path), "sketchup" => Sketchup.version,
      "build" => PhComposer::BuildIdentity.recorded,
      "zones" => Z::Occurrences.zones(model).length, "spaces" => S::Occurrences.scan(model).spaces.length }
  end
end
