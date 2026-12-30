# frozen_string_literal: true

module PhComposer
  # Every window that tells PH-Composer it closed, kept until SketchUp quits. SketchUp 2027 ends without
  # warning when Ruby frees such a window on a server thread (context/SKETCHUP_HOST_BEHAVIOR.md).
  #
  # The block is kept with its window, and so is everything the block refers to, which includes `self` and
  # each local variable where it is written. A window opened many times over a session gives a block that lets
  # go of its work (RuntimeHost).
  module KeptDialogs
    @dialogs = []

    class << self
      # Runs the block when the user or PH-Composer closes `dialog`.
      def on_closed(dialog, &block)
        @dialogs << dialog
        dialog.set_on_closed(&block)
      end
    end
  end
end
