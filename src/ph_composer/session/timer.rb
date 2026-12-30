# frozen_string_literal: true

module PhComposer
  # One pending one-shot UI timer at most, zero-delay unless asked: repeated requests before it fires
  # coalesce into one run. Work that reads a Model names its session: SketchUp can close the Model before the
  # timer fires, every reader of a closed Model then answers nil (context/SKETCHUP_HOST_BEHAVIOR.md), and the
  # session stays registered until the next ordinary read. The work is dropped then.
  class CoalescedTimer
    def initialize(session = nil)
      @session = session
      @timer = nil
    end

    def schedule(delay: 0.0, &block)
      return false if pending?

      @timer = UI.start_timer(delay, false) do
        @timer = nil
        block.call unless @session && !@session.valid?
      end
      true
    end

    def cancel
      return false unless pending?

      self.class.stop(@timer)
      @timer = nil
      true
    end

    def pending?
      !@timer.nil?
    end

    def self.stop(timer)
      UI.stop_timer(timer) if timer && UI.respond_to?(:stop_timer)
    end
  end
end
