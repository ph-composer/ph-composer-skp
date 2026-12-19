# frozen_string_literal: true

require "digest"
require "json"

# Stage 3 of #742: times the batch Window changes on one open measurement file (a copy), and hashes their
# outcomes for the before/after parity check. Previews write nothing. `setup` commits one new Window Type,
# the swap target, and `commit_type_change` commits a Type widening and then undoes it; the driver quits
# without saving. Load with `host_bridge.py eval "load '<this file>'; S3Probe.identity"`.
module S3Probe
  TYPE = "ph_composer.windows.types.update"
  SWAP = "ph_composer.windows.units.swap_type"
  # Volatile across builds and runs: the digest changes by design, the revision with the run's own writes.
  VOLATILE = %w[proposal_digest revision].freeze

  module_function

  def identity
    path = Sketchup.active_model.path
    { "file" => File.basename(path), "bytes" => File.size(path), "sha256" => Digest::SHA256.file(path).hexdigest,
      "sketchup" => Sketchup.version, "ruby" => RUBY_VERSION, "extension" => PhComposer::VERSION,
      "build" => PhComposer::BuildIdentity.recorded }
  end

  def session
    PhComposer::Sessions.for(Sketchup.active_model)
  end

  def context
    PhComposer::API.connect(:session_id => session.id)
  end

  def timed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    value = yield
    [((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0).round(1), value]
  end

  def query(name, params = {})
    outcome = PhComposer::API.query(:context => context, :name => name, :params => params)
    raise "#{name} #{outcome['status']}: #{outcome['code']}" unless outcome["status"] == "completed"

    outcome.fetch("value")
  end

  def invoke(name, params, digest = nil)
    @sequence = (@sequence || 0) + 1
    request = { "sequence" => @sequence, "expected_revision" => session.revision }
    request["proposal_digest"] = digest if digest
    PhComposer::API.invoke(:context => context, :name => name, :params => params, :request => request)
  end

  def types
    query("ph_composer.windows.types.list").fetch("records")
  end

  def type_named(name)
    types.find { |row| row.fetch("values").fetch("name") == name }
  end

  # The swap target: a 0.9 m by 1.5 m Window Type. Committed once per process, never saved.
  def setup
    return { "target" => type_named("S3 target").fetch("id"), "created" => false } if type_named("S3 target")

    created = invoke("ph_composer.windows.types.create", "values" => { "name" => "S3 target" })
    raise "types.create #{created['code']}" unless created["status"] == "completed"

    id = created.fetch("value").fetch("id")
    values = types.find { |row| row.fetch("id") == id }.fetch("values")
    updated = invoke(TYPE, "id" => id, "values" => { "columns_m" => [0.9], "rows_m" => [1.5] },
                           "expected_values" => values)
    raise "types.update #{updated['code']}" unless updated["status"] == "completed"

    { "target" => id, "created" => true }
  end

  # One outcome summarized: time, status, code, findings, the blocked Units and the hash without VOLATILE keys.
  def summary(ms, outcome)
    detail = outcome["detail"] || {}
    blocked = detail.is_a?(Hash) ? Array(detail["blocked_units"]) : []
    { "ms" => ms, "status" => outcome["status"], "code" => outcome["code"],
      "affected" => Array(outcome["affected"]).length,
      "findings" => Array(outcome["findings"]).map { |row| row["code"] }.tally.sort.to_h,
      "blocked" => blocked.length, "blocked_codes" => blocked.map { |row| row["code"] }.tally.sort.to_h,
      "blocked_sha256" => PhComposer::CanonicalJson.digest(blocked),
      "sha256" => PhComposer::CanonicalJson.digest(outcome.reject { |key, _| VOLATILE.include?(key) }) }
  end

  def bv_window
    type_named("BV window")
  end

  def type_params(width_m)
    type = bv_window
    { "id" => type.fetch("id"), "values" => { "columns_m" => [width_m] }, "expected_values" => type.fetch("values") }
  end

  # A preview of the BV window Type at `width_m`: 1.1 m fits every Unit, 2.1 m overlaps each neighbour.
  def preview_type_change(width_m)
    params = type_params(width_m)
    ms, outcome = timed { PhComposer::API.preview(:context => context, :name => TYPE, :params => params) }
    summary(ms, outcome).merge("width_m" => width_m)
  end

  # A preview swapping every tenth Unit, in entity-path order, to the S3 target Type.
  def preview_swap
    units = query("ph_composer.windows.units.all").fetch("units").map { |row| row.fetch("reference") }
    picked = units.sort_by { |reference| reference.fetch("entity_path") }.each_slice(10).map(&:first)
    params = { "units" => picked, "type_id" => type_named("S3 target").fetch("id") }
    ms, outcome = timed { PhComposer::API.preview(:context => context, :name => SWAP, :params => params) }
    summary(ms, outcome).merge("rows" => picked.length)
  end

  def read_windows
    ms, value = timed { query("ph_composer.windows.units.all") }
    { "ms" => ms, "rows" => value.fetch("units").length, "sha256" => PhComposer::CanonicalJson.digest(value) }
  end

  # Commits the 1.1 m widening against its preview's digest, reads every Unit, then undoes it and reads again.
  def commit_type_change(width_m = 1.1)
    params = type_params(width_m)
    preview = PhComposer::API.preview(:context => context, :name => TYPE, :params => params)
    ms, outcome = timed { invoke(TYPE, params, preview.fetch("proposal_digest")) }
    after = read_windows
    Sketchup.undo
    undone = read_windows
    summary(ms, outcome).merge("after" => after, "undone" => undone)
  end
end
