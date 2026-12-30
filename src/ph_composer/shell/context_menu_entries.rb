# frozen_string_literal: true

module PhComposer
  # The right-click entries built for one Model session, which hold them for as long as its Model is open. SketchUp
  # keeps the blocks of every menu item it was given (context/SKETCHUP_HOST_BEHAVIOR.md, "Models that have closed"),
  # and a contributor's entry refers to the read it was built from, so SketchUp is given a Held in its place.
  class ContextMenuEntries
    # Stands in for one MenuEntry: the same label, handler and state until its session ends, and then none of them.
    class Held
      attr_reader :label

      def initialize(session, entry)
        @session_id = session.id
        @label = entry.label
        @entry = entry
      end

      # Only the Model the menu was built for: the entry's own references are to that one.
      def handler
        lambda do |session|
          unless @entry && session.id == @session_id
            raise CodedError.new("session.changed", "The active Model changed. Reopen the context menu.")
          end

          @entry.handler.call(session)
        end
      end

      def state
        return unless @entry.nil? || @entry.state

        ->(session) { @entry ? @entry.state.call(session) : MF_GRAYED }
      end

      def release
        @entry = nil
      end
    end

    def self.for(session)
      session.feature_state(:context_menu_entries) { new(session) }
    end

    def initialize(session)
      @session = session
      @held = []
    end

    def hold(entry)
      Held.new(@session, entry).tap { |held| @held << held }
    end

    def detach
      @held.each(&:release)
      @held.clear
    end
  end
end
