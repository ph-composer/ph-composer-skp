# frozen_string_literal: true

require "test_helper"
require_relative "../release_check"

class ReleaseCheckTest < PhComposerTestCase
  READS = %w[ph_composer.zones.options.all ph_composer.zones.all ph_composer.zones.faces.all
             ph_composer.windows.units.all].freeze

  def test_two_sessions_that_open_one_template_build_a_model_with_the_same_ids
    first = built_ids
    FileUtils.rm_rf(@agent_home)
    setup
    second = built_ids

    assert_operator first.length, :>, 25
    assert_equal first, second
  end

  def test_ids_are_the_products_own_again_once_the_model_is_built_or_refused
    PhComposerReleaseCheck.build!
    assert_session_ids
    PhComposerMixedUseFixture.stub(:build!, -> { raise "refused" }) do
      assert_raises(RuntimeError) { PhComposerReleaseCheck.build! }
    end
    assert_session_ids
  end

  private

  # Copies of one file share its guid and the ids of its entities.
  def open_template
    Sketchup::Entities.next_persistent_id = 100_000
    Sketchup.active_model.instance_variable_set(:@guid, "template")
    Sketchup.active_model.entities.add_group # its scale figure
  end

  def built_ids
    open_template
    PhComposerReleaseCheck.build!
    context = PhComposerMixedUseFixture.connect
    answers = READS.map { |name| PhComposerMixedUseFixture.query!(context, name) }
    JSON.generate(answers).scan(/\b[a-z]{3,4}_\h{12}\b/).uniq
  end

  def assert_session_ids
    identity = PhComposer::Records::Identity
    refute_equal identity.mint("exp"), identity.mint("exp")
    refute_equal(*%w[a b].map { |session| identity.sequence(session, 1) { {} }.call("exp") })
  end
end
