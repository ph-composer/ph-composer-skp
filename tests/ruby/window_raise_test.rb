# frozen_string_literal: true

require_relative "../test_helper"

# Choosing the menu item of a PH-Composer window that is already open (context/SKETCHUP_HOST_BEHAVIOR.md).
class WindowRaiseTest < PhComposerTestCase
  WINDOWS = [PhComposer::Panel, PhComposer::AgentAccess::Dialog, PhComposer::SupportDialog].freeze

  def test_a_window_whose_page_has_the_keyboard_is_left_alone
    each_open_window do |window, dialog|
      dialog.keyboard = true

      assert_same dialog, window.show
      stop_waiting
      assert_equal 0, dialog.bring_to_front_count
    end
  end

  def test_a_window_without_the_keyboard_is_raised_once
    each_open_window do |window, dialog|
      assert_same dialog, window.show
      stop_waiting
      assert_equal 1, dialog.bring_to_front_count
    end
  end

  def test_a_page_that_does_not_answer_is_raised_after_a_moment
    each_open_window do |window, dialog|
      dialog.keyboard = nil

      2.times { window.show }
      assert_equal 0, dialog.bring_to_front_count
      stop_waiting
      assert_equal 1, dialog.bring_to_front_count
    end
  end

  def test_a_window_that_ended_without_closing_is_opened_again
    each_open_window do |window, dialog|
      dialog.end_without_closing
      opened = window.show

      refute_same dialog, opened
      assert opened.visible?
      refute_empty opened.callbacks, "#{window} reaches Ruby"
      assert_equal 0, dialog.bring_to_front_count
    end
  end

  def test_a_window_that_ends_before_its_answer_is_not_raised
    each_open_window do |window, dialog|
      dialog.keyboard = nil
      window.show
      dialog.end_without_closing
      stop_waiting

      assert_equal 0, dialog.bring_to_front_count
    end
  end

  def test_a_notice_for_a_panel_that_ended_waits_for_the_next_one
    session = PhComposer::Sessions.current
    ended = PhComposer::Panel.show
    ready(ended)
    ended.end_without_closing

    PhComposer::Panel.notice(session, "Export finished.", :info)
    opened = PhComposer::Panel.show
    ready(opened)

    assert_empty ended.scripts.grep(/Export finished/)
    assert_equal 1, opened.scripts.grep(/Export finished/).length
  end

  private

  def ready(dialog)
    dialog.fire("ph_composer_message", JSON.generate("type" => "panel.ready", "payload" => {}))
  end

  # The page's time to answer is up. No other timer runs: Help & Diagnostics closes a page that never loads.
  def stop_waiting
    UI.run_timer(UI.timer_intervals.key(PhComposer::WindowRaise::ANSWER_WITHIN))
  end

  def each_open_window
    WINDOWS.each { |window| yield window, window.show }
  end
end
