# frozen_string_literal: true

require_relative "../test_helper"

# The clipboard text a PH-Composer window gets for the user's paste key: only through the window's own callback,
# only soon after a key press, and only as an argument to the shared page module.
class ClipboardKeysTest < PhComposerTestCase
  ClipboardKeys = PhComposer::ClipboardKeys

  # `read` counts the times the text was asked for.
  class Clipboard
    attr_reader :read
    attr_accessor :seconds_since_key

    def initialize(text, seconds_since_key: 0.1)
      @text = text
      @seconds_since_key = seconds_since_key
      @read = 0
    end

    def text(limit)
      @read += 1
      raise @text if @text.is_a?(Exception)

      @text if @text && @text.bytesize <= limit
    end
  end

  def answer(text, request: 7, **options)
    @clipboard = ClipboardKeys.clipboard = Clipboard.new(text, **options)
    dialog = UI::HtmlDialog.new
    ClipboardKeys.attach(dialog)
    dialog.fire(ClipboardKeys::CALLBACK, request)
    dialog.scripts
  end

  def test_the_text_goes_to_the_page_module_as_one_json_string
    text = "Façade \"3' 6\\\"\"\n</script>\u2028"
    scripts = answer(text.b)
    assert_equal 1, scripts.length
    sent = scripts.first[/\APhComposerUI\.get\("clipboard_keys"\)\.receive\(7, (".*")\)\z/m, 1]
    assert_equal text, JSON.parse(sent)
  end

  NO_TEXT = ["PhComposerUI.get(\"clipboard_keys\").receive(7, null)"].freeze

  def test_nothing_is_read_unless_a_key_was_just_pressed
    assert_equal NO_TEXT, answer("text", :seconds_since_key => 2.1)
    assert_equal 0, @clipboard.read
    assert_empty answer("text", :request => "7); other(")
    assert_equal 0, @clipboard.read
  end

  def test_an_empty_or_very_large_clipboard_pastes_nothing
    assert_equal NO_TEXT, answer(nil), "the page is told, so the next press asks again"
    assert_equal NO_TEXT, answer("x" * (ClipboardKeys::MAX_BYTES + 1))
    assert_equal 1, answer("caf\xE9").length, "a stray byte is replaced, not refused"
  end

  def test_a_failed_read_is_logged_without_its_text
    events = []
    PhComposer::Diagnostics.stub(:log, ->(event, fields = {}) { events << [event, fields] }) do
      assert_equal NO_TEXT, answer(RuntimeError.new("SYNTHETIC SECRET"))
    end
    assert_equal ["clipboard_read"], events.map(&:first)
    refute_includes events.inspect, "SECRET"
  end

  # On a pasteboard of its own, so the clipboard of whoever runs this is neither read nor changed.
  def test_the_mac_reader_answers_plain_text_only
    skip "The reader is macOS only." unless RUBY_PLATFORM.include?("darwin")

    reader = ClipboardKeys::MacClipboard.new("ph-composer-test-#{Process.pid}")
    board = reader.send(:board)
    hold = lambda do |text, type|
      reader.send(:send_message, board, "clearContents")
      reader.send(:send_message, board, "setString:forType:", *[text, type].map { |word| reader.send(:nsstring, word) })
    end
    hold.call("Façade 3′ 6″", "public.utf8-plain-text")
    assert_equal "Façade 3′ 6″".b, reader.text(100).b
    assert_nil reader.text(5), "longer than the limit"
    hold.call("{\\rtf1 SYNTHETIC}", "public.rtf")
    refute_includes reader.text(100).to_s, "rtf1", "macOS may give the words of RTF, never its source"
    assert_operator reader.seconds_since_key, :>=, 0
  ensure
    reader.send(:send_message, board, "releaseGlobally") if board
  end

  def test_the_three_windows_offer_it_on_macos_only
    { :platform_osx => true, :platform_win => false }.each do |platform, offered|
      Sketchup.platform_value = platform
      [PhComposer::Panel, PhComposer::AgentAccess::Dialog, PhComposer::SupportDialog].each do |window|
        window.reset_for_test
        window.show
        dialog = window.instance_variable_get(:@dialog)
        assert_equal offered, dialog.callbacks.key?(ClipboardKeys::CALLBACK), "#{window} on #{platform}"
      end
    end
  end
end
