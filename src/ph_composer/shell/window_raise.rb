# frozen_string_literal: true

module PhComposer
  # Brings an open PH-Composer window to the front when its menu item is chosen again.
  #
  # SketchUp 2027 takes the keyboard away from the page when `bring_to_front` reaches the window that already has
  # it. Escape then ends the page without calling `on_closed` (context/SKETCHUP_HOST_BEHAVIOR.md). So the page is
  # asked first, and a window whose page has the keyboard, which is in front already, is left alone.
  module WindowRaise
    CALLBACK = "ph_composer_has_keyboard"
    # A page answers within a few milliseconds, and later while it draws a large table. One that says nothing for
    # this long has stopped, and is raised without an answer.
    ANSWER_WITHIN = 2.0
    @waiting = {}.compare_by_identity

    class << self
      # Lets a window be asked, and answers the window.
      def attach(dialog)
        dialog.add_action_callback(CALLBACK) { |_context, held| answered(dialog, held) }
        dialog
      end

      # Whether SketchUp has ended a window that never reported its close. It cannot be shown again: `show` loads
      # a new page that no longer reaches Ruby.
      def ended?(dialog)
        !dialog.visible?
      end

      def request(dialog)
        @waiting[dialog] ||= UI.start_timer(ANSWER_WITHIN, false) { answered(dialog, nil) }
        dialog.execute_script("sketchup.#{CALLBACK}(document.hasFocus())")
      end

      def reset_for_test
        @waiting.clear
      end

      private

      def answered(dialog, held)
        timer = @waiting.delete(dialog)
        return unless timer

        UI.stop_timer(timer)
        dialog.bring_to_front unless held == true || ended?(dialog)
      end
    end
  end

  on_reset("window_raise") { WindowRaise.reset_for_test }
end
