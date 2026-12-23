# frozen_string_literal: true

require_relative "../test_helper"

# The page and Ruby agree on their messages by convention; these cases turn the convention into a check,
# so a misspelled type fails offline rather than in the host. The panel files are found by glob.
class PanelMessagesTest < PhComposerTestCase
  Messages = PhComposer::PanelMessages
  HTML = File.join(SOURCE_ROOT, "ph_composer", "html")
  FEEDBACK_INBOUND = {
    "feedback.context" => %w[request_id active_tab incident preview],
    "feedback.submit" => %w[request_id category message reply_to active_tab include_diagnostics capture_id incident],
    "feedback.cancel" => %w[request_id],
    "feedback.mailto" => %w[category message active_tab]
  }.freeze
  FEEDBACK_OUTBOUND = {
    "feedback.open" => %w[incident],
    "feedback.context" => %w[request_id about target_label fallback_email preview_capture],
    "feedback.result" => %w[request_id status code message]
  }.freeze

  def test_every_message_the_page_sends_is_one_ruby_accepts
    sent = sources.flat_map { |source| source.scan(/\b(?:send|transport)\("([a-z]+\.[a-z_.]+)"/).flatten }
    # A request channel sends whichever message it was made with, so the map of the ones it carries is
    # where those types are written down.
    sent += File.read(File.join(HTML, "request.js"))[/var SLOTS = \{(.*?)\};/m, 1].scan(/"([a-z_.]+)":/).flatten
    channels = File.read(File.join(HTML, "sections", "export.js"))[/var CHANNELS = \{(.*?)\};/m, 1]
    sent += channels.scan(/: "([a-z.]+)"/).flatten
    sent = sent.uniq

    assert_includes sent, "action.invoke"
    assert_empty sent - Messages::INBOUND.keys, "the page sends a type Ruby does not accept"
    assert_empty Messages::INBOUND.keys - sent, "Ruby accepts a type no page file sends"
  end

  def test_the_page_handles_exactly_the_messages_ruby_publishes
    source = File.read(File.join(HTML, "panel.js"))
    handlers = source.scan(/var (?:SHELL_)?HANDLERS = \{(.*?)\n  \};/m).flatten
                     .flat_map { |table| table.scan(/"([a-z_.]+)":/) }.flatten

    assert_equal Messages::OUTBOUND.keys.sort, handlers.sort
  end

  def test_feedback_messages_declare_the_service_wire_keys
    FEEDBACK_INBOUND.each do |type, keys|
      assert_equal keys, Messages::INBOUND[type]
      payload = keys.to_h { |key| [key, nil] }
      assert_equal [type, payload], Messages.parse(JSON.generate("type" => type, "payload" => payload))
      assert_raises(Messages::Malformed) do
        Messages.parse(JSON.generate("type" => type, "payload" => payload.merge("model_path" => "/example.skp")))
      end
    end
    FEEDBACK_OUTBOUND.each do |type, keys|
      assert_equal keys, Messages::OUTBOUND[type]
      assert_raises(ArgumentError) { Messages.script(type, "model_path" => "/example.skp") }
    end
  end

  def test_an_outbound_payload_carries_only_its_declared_keys
    script = Messages.script("panel.notice", "session" => "s", "message" => "m", "tone" => "info")

    assert_equal 'PhComposerUI.get("panel").receive({"type":"panel.notice","payload":' \
                 '{"session":"s","message":"m","tone":"info"}})', script
    assert_raises(ArgumentError) { Messages.script("panel.notice", "session" => "s", "surprise" => 1) }
    assert_raises(ArgumentError) { Messages.script("action.invoke", {}) }
  end

  def test_typescript_panel_contracts_match_panel_messages
    contracts = File.read(File.expand_path("../../types/panel-contracts.d.ts", __dir__))
    named_payloads = {
      "PanelSnapshotPayload" => parse_ts_interface_keys(contracts, "PanelSnapshotPayload"),
      "PanelDeltaPayload" => parse_ts_interface_keys(contracts, "PanelDeltaPayload"),
      "PanelRequestResultPayload" => parse_ts_interface_keys(contracts, "PanelRequestResultPayload")
    }
    ts_inbound = parse_ts_message_map(contracts, "PanelInboundMessages", named_payloads)
    ts_outbound = parse_ts_message_map(contracts, "PanelOutboundMessages", named_payloads)

    assert_equal Messages::INBOUND.transform_values(&:sort), ts_inbound.transform_values(&:sort)
    assert_equal Messages::OUTBOUND.transform_values(&:sort), ts_outbound.transform_values(&:sort)
  end

  def test_resync_accepts_explicit_empty_and_model_bases_and_refuses_invalid_ones
    encode = ->(payload) { JSON.generate("type" => "panel.resync", "payload" => payload) }
    [{ "session" => nil, "base_sequence" => 0 }, { "session" => "session", "base_sequence" => 12 }].each do |payload|
      assert_equal ["panel.resync", payload], Messages.parse(encode.call(payload))
    end
    [{ "base_sequence" => 0 }, { "session" => "", "base_sequence" => 0 }, { "session" => nil, "base_sequence" => -1 },
     { "session" => nil, "base_sequence" => 0.5 }].each do |payload|
      assert_raises(Messages::Malformed) { Messages.parse(encode.call(payload)) }
    end
  end

  def test_visibility_requires_one_known_state
    encode = ->(payload) { JSON.generate("type" => "panel.visibility", "payload" => payload) }
    %w[hidden visible].each do |state|
      payload = { "state" => state }
      assert_equal ["panel.visibility", payload], Messages.parse(encode.call(payload))
    end
    invalid = [{}, { "state" => nil }, { "state" => false }, { "state" => "occluded" },
               { "state" => "hidden", "session" => "s" }]
    invalid.each do |payload|
      assert_raises(Messages::Malformed) { Messages.parse(encode.call(payload)) }
    end
  end

  private

  # The panel's own scripts. The runtime page (html/runtime/) speaks to RuntimeHost, and the Agent Access and
  # Help & Diagnostics pages to their own dialogs, not the panel; agent_access_tokens_test.rb and
  # support_dialog_test.rb check those.
  def sources
    panel_files = Dir[File.join(HTML, "**", "*.js")].reject do |path|
      path.match?(%r{/html/(runtime|agent_access|support)/})
    end
    panel_files.sort.map { |path| File.read(path) }
  end

  def parse_ts_interface_keys(source, name)
    body = extract_ts_block(source, "interface #{name}")
    body.lines.filter_map do |line|
      match = line.match(/^\s{2}([a-z_]+)\??:/)
      match && match[1]
    end
  end

  def parse_ts_message_map(source, name, named_payloads)
    body = extract_ts_block(source, "interface #{name}")
    entries = {}
    body.scan(/^\s{2}"([a-z_.]+)":\s*(\{.*?^\s{2}\}|[A-Za-z0-9_<>,\s]+);/m) do |type, spec|
      entries[type] = if spec.start_with?("{")
                        spec.lines.filter_map { |line| line[/^\s{4}([a-z_]+)\??:/, 1] }
                      elsif spec.strip == "Record<string, never>"
                        []
                      else
                        named_payloads.fetch(spec.strip)
                      end
    end
    entries
  end

  def extract_ts_block(source, header)
    start = source.index("#{header} {")
    raise "Missing TypeScript interface #{header}" unless start

    depth = 0
    cursor = source.index("{", start)
    while cursor < source.length
      case source[cursor]
      when "{" then depth += 1
      when "}"
        depth -= 1
        return source[source.index("{", start) + 1...cursor] if depth.zero?
      end
      cursor += 1
    end
    raise "Unterminated TypeScript interface #{header}"
  end
end
