# frozen_string_literal: true

# The session probe against the stub host: it counts a closed Model's session without dropping it, and names what
# keeps it.
class SessionMemoryTest < PhComposerTestCase
  Probe = PhComposerSessionMemory

  def test_a_closed_session_is_counted_and_what_keeps_it_is_named_until_it_is_dropped
    apart do
      model = Sketchup::Model.new
      PhComposer::Sessions.for(model)
      model.close
    end

    before = Probe.count
    assert_equal [1, 0], before.values_at("closed", "closed_detached"), "counting drops nothing"
    assert_operator before.fetch("ruby_mb"), :>, 0
    chains = Probe.holders.values.first.keys
    assert(chains.any? { |chain| chain.end_with?("PhComposer::Sessions.@sessions > Hash") }, chains.join("\n"))
    assert(chains.none? { |chain| chain.include?("Thread") }, "the probe's own call is left out")

    apart { PhComposer::Sessions.all }

    assert_equal 0, Probe.count.fetch("closed")
    assert_empty Probe.holders
  end

  def test_a_list_of_holders_that_was_cut_short_says_so
    kept = Array.new(Probe::MAXIMUM_CHAINS + 1) { Struct.new(:session).new }
    apart do
      model = Sketchup::Model.new
      session = PhComposer::Sessions.for(model)
      kept.each { |holder| holder.session = session }
      model.close
    end
    self.class.const_set(:KEPT, kept)

    assert_includes Probe.holders.values.first.keys.last, "there may be more"
  ensure
    self.class.send(:remove_const, :KEPT) if self.class.const_defined?(:KEPT)
  end

  private

  # In a fiber, so nothing is left on this stack that refers to the session.
  def apart(&block)
    Fiber.new(&block).resume
    nil
  end
end
