# frozen_string_literal: true

require_relative "mixed_use_fixture"

# The Ruby half of release_check.py: the same synthetic Model, with the same ids, in any SketchUp version.
module PhComposerReleaseCheck
  # A new record's id comes from the session's id or from random letters, and the exports list records in the order of
  # their ids, so two Models built alike would differ everywhere. This leaves the session and the random letters out of
  # them. Copies of one template then get the same ids, and every difference between their exports is a real one. It
  # acts only while `build!` runs.
  module FixedIds
    class << self
      attr_accessor :position
    end

    def mint(prefix)
      return super unless FixedIds.position

      derived(prefix, { "release_check" => FixedIds.position += 1 })
    end

    def sequence(session_id, revision, &)
      super(FixedIds.position ? "release-check" : session_id, revision, &)
    end
  end

  module_function

  def identity
    { "sketchup" => Sketchup.version, "build" => PhComposer::BuildIdentity.recorded }
  end

  # Empties the open Model, a copy of a SketchUp template, and builds the mixed-use fixture in it.
  def build!
    Sketchup.active_model.entities.clear!
    ids = PhComposer::Records::Identity.singleton_class
    ids.prepend(FixedIds) unless ids.include?(FixedIds)
    FixedIds.position = 0
    PhComposerMixedUseFixture.build!
  ensure
    FixedIds.position = nil
  end
end
