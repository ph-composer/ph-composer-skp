# frozen_string_literal: true

load File.expand_path("../s3/s3_probe.rb", __dir__)

# The #742 swap residual: S3Probe's `units.swap_type` preview of every tenth Unit, with timing wrappers that
# are inert until `profiled` turns them on. Each wrapper times its method inclusive of what it calls, so the
# rows nest rather than add. Previews write nothing; `S3Probe.setup` commits the swap-target Type, as in s3.
# Load with `host_bridge.py eval "load '<this file>'; SwapProbe.identity"`.
module SwapProbe
  STATS = Hash.new { |hash, label| hash[label] = [0, 0.0] }
  @on = false
  @walks = nil

  class << self
    # `walks` is the what-if's per-call cache of `Occurrences.all`, set only while `Repairs.targets` runs.
    attr_accessor :on, :patched, :walks
  end

  U = PhComposer::Windows::Units
  P = PhComposer::Windows::Placement
  # [owner, method, label, singleton?]
  TARGETS = [
    [PhComposer::Dispatch, :check_params!, "Dispatch#check_params!", false],
    [U::Repairs, :swap_type, "Repairs.swap_type (handler)", true],
    [U::Repairs, :targets, "Repairs.targets", true],
    [U::Repairs, :projected_records, "Repairs.projected_records", true],
    [U::Mutation, :prepare, "Mutation.prepare", true],
    [U::Occurrences, :all, "Occurrences.all", true],
    [U::Occurrences, :resolve, "Occurrences.resolve", true],
    [U::Occurrences, :assert_leaf!, "Occurrences.assert_leaf!", true],
    [U::ReadContext, :initialize, "ReadContext.new", false],
    [U::ReadContext, :outsider_outlines, "ReadContext#outsider_outlines", false],
    [U::ReadContext, :polygon, "ReadContext#polygon", false],
    [U::ReadContext, :host, "ReadContext#host", false],
    [P::Hosts, :context, "Hosts.context", true],
    [P::Hosts, :writable, "Hosts.writable", true],
    [U::SwapStep, :initialize, "SwapStep.new", false],
    [U::SwapStep, :admit_type!, "SwapStep#admit_type!", false],
    [U::SwapStep, :prepare_item, "SwapStep#prepare_item", false],
    [U::SwapStep, :source_plan, "SwapStep#source_plan", false],
    [U::SwapStep, :instance_row, "SwapStep#instance_row", false],
    [U::SwapStep, :check_fit!, "SwapStep#check_fit!", false],
    [U::SwapStep, :descriptor, "SwapStep#descriptor", false],
    [U::NativeUnit, :resolve!, "NativeUnit.resolve!", true],
    [U::HostGuard, :capture, "HostGuard.capture", true],
    [U::HostGuard, :outsiders!, "HostGuard.outsiders!", true],
    [U::HostGuard, :fit!, "HostGuard.fit!", true],
    [U::MutationScope, :capture, "MutationScope#capture", false],
    [U::DefinitionIndex, :read, "DefinitionIndex.read", true],
    [U::DefinitionIndex, :resolve, "DefinitionIndex.resolve", true],
    [U::DefinitionPlan, :build, "DefinitionPlan.build", true],
    [U::DefinitionGeometry, :matches?, "DefinitionGeometry.matches?", true],
    [U::WorldGeometry, :map, "WorldGeometry.map", true],
    [U::WorldGeometry, :reanchor, "WorldGeometry.reanchor", true],
    [U, :validate!, "Units.validate!", true],
    [U, :read, "Units.read", true],
    [PhComposer::Operations::Proposal, :digest, "Proposal#digest", false],
    [PhComposer::Operations::Proposal, :affected, "Proposal#affected", false],
    [PhComposer::CanonicalJson, :digest, "CanonicalJson.digest", true],
    [PhComposer::DeepCopy, :call, "DeepCopy.call", true]
  ].freeze

  module_function

  def install
    return if @installed

    TARGETS.each do |owner, name, label, singleton|
      target = singleton ? owner.singleton_class : owner
      hidden = target.private_method_defined?(name)
      wrapper = Module.new
      wrapper.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        def #{name}(...)
          return super unless SwapProbe.on

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super
          ensure
            row = SwapProbe::STATS[#{label.dump}]
            row[0] += 1
            row[1] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end
        end
      RUBY
      wrapper.send(:private, name) if hidden
      target.prepend(wrapper)
    end
    @installed = true
  end

  # The proposed fix, tried in this process only: `Repairs.targets` resolves every reference against one
  # walk of the Model rather than one walk each. Occurrences.resolve is unchanged; inside `targets` only,
  # `Occurrences.all` answers the walk it made first. Inert unless `patched` is set.
  def install_what_if
    return if @what_if

    U::Repairs.singleton_class.prepend(Module.new do
      def targets(...)
        return super unless SwapProbe.patched

        SwapProbe.walks = {}
        super
      ensure
        SwapProbe.walks = nil
      end
    end)
    U::Occurrences.singleton_class.prepend(Module.new do
      def all(model)
        walks = SwapProbe.walks
        return super unless walks

        walks[model] ||= super
      end
    end)
    @what_if = true
  end

  def identity
    S3Probe.identity
  end

  def setup
    S3Probe.setup
  end

  # S3Probe.preview_swap's params: every tenth Unit, in entity-path order, to the S3 target Type.
  def swap_params
    units = S3Probe.query("ph_composer.windows.units.all").fetch("units").map { |row| row.fetch("reference") }
    picked = units.sort_by { |reference| reference.fetch("entity_path") }.each_slice(10).map(&:first)
    { "units" => picked, "type_id" => S3Probe.type_named("S3 target").fetch("id") }
  end

  # One swap preview, timed alone: the read that picks its Units runs before the clock and the wrappers start.
  def preview(profile, patched: false)
    params = swap_params
    connected = S3Probe.context
    install if profile
    install_what_if if patched
    STATS.clear
    self.patched = patched
    self.on = profile
    ms, outcome = S3Probe.timed do
      PhComposer::API.preview(:context => connected, :name => S3Probe::SWAP, :params => params)
    end
    self.on = false
    S3Probe.summary(ms, outcome).merge("rows" => params.fetch("units").length, "patched" => patched)
  ensure
    self.on = false
    self.patched = false
  end

  # The swap preview with the wrappers off (or not yet installed): its time against `profiled`'s is their cost.
  def plain(patched: false)
    preview(false, :patched => patched)
  end

  def profiled(patched: false)
    result = preview(true, :patched => patched)
    phases = STATS.sort_by { |_label, (_calls, seconds)| -seconds }.to_h do |label, (calls, seconds)|
      [label, { "calls" => calls, "ms" => (seconds * 1000.0).round(1) }]
    end
    result.merge("phases" => phases)
  end
end
