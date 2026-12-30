# frozen_string_literal: true

require_relative "../test_helper"

# What SketchUp keeps after a Model closes must not keep the Model's session (context/SKETCHUP_HOST_BEHAVIOR.md,
# "Models that have closed"). The stub lets go of a closed Model's overlays, observers and menus, and SketchUp does
# not, so each test keeps what the host was given.
class ClosedSessionMemoryTest < PhComposerTestCase
  Commands = PhComposer::Commands
  Sessions = PhComposer::Sessions

  def test_a_closed_model_is_let_go_with_no_panel_open_and_nothing_read
    model = Sketchup::Model.new
    session = Sessions.for(model)
    watch_active_model

    model.close
    UI.run_timers

    refute_includes Sessions.send(:sessions).values.map(&:id), session.id
  end

  def test_the_colour_by_overlay_does_not_keep_a_closed_models_session
    assert_session_freed do |model, session|
      exportable_zone(:model => model)
      PhComposer::ColourBy.for(session).activate(PhComposer::Zones::Faces::ColourModes::BY_FACE_TYPE)
      model.overlays.to_a
    end
  end

  def test_the_locate_overlay_does_not_keep_a_closed_models_session
    assert_session_freed do |model, session|
      PhComposer::Zones::Faces.locate_highlight(session).show_lines([[0, 0, 0], [1, 0, 0]])
      model.overlays.to_a
    end
  end

  def test_the_container_and_zone_name_observers_do_not_keep_a_closed_models_session
    assert_session_freed do |model, session|
      exportable_zone(:model => model)
      session.settle
      zone = model.entities.grep(Sketchup::Group).find { |group| PhComposer::Zones::ZONE_STORE.read(group) }
      [model.entities, zone].flat_map { |entity| entity.instance_variable_get(:@observers).dup }
    end
  end

  def test_a_right_click_menu_does_not_keep_a_closed_models_session
    assert_session_freed do |model, session|
      Sketchup.active_model = model
      [context_menu(session)]
    end
  end

  # The Extensions menu is built once, while the first Model is open, and lasts until SketchUp quits.
  def test_the_extensions_menu_does_not_keep_the_first_models_session
    assert_session_freed do |model, _session|
      Sketchup.active_model = model
      menu = UI::Menu.new("Extensions")
      Commands.install_feature_menus(menu)
      refute_empty menu.entries
      [menu]
    end
  end

  # An entry's own blocks refer to the read it was built from, so the shell cannot leave them to SketchUp.
  def test_a_right_click_item_chosen_after_its_model_closed_does_nothing
    model = Sketchup::Model.new
    chosen = []
    notices = []
    Sessions.on_notice { |_session, message, _tone| notices << message }
    entry = PhComposer::Declarations::MenuEntry.new(:label => "Item", :handler => ->(session) { chosen << session },
                                                    :state => ->(_session) { MF_CHECKED })
    menu = UI::Menu.new("Context")
    Commands.send(:add_menu_entries, menu, [entry], Sessions.for(model))
    model.close
    Sessions.all

    menu.entries.first.last.call

    assert_equal ["The active Model changed. Reopen the context menu."], notices
    assert_equal MF_GRAYED, menu.validation_procs.fetch(0).call
    assert_empty chosen
  end

  private

  # The block sets a Model up and answers what SketchUp keeps of it.
  def assert_session_freed
    freeable = ObjectSpace::WeakMap.new
    kept = nil
    # In a fiber, so nothing is left on this stack that refers to the session.
    Fiber.new do
      model = Sketchup::Model.new
      session = Sessions.for(model)
      kept = yield(model, session)
      refute_empty kept
      freeable[session] = true
      Sketchup.active_model = nil
      model.close
      Sessions.all
    end.resume
    GC.start

    # `keys`, because Ruby 3.4 still counts a freed entry in `size`.
    assert_empty freeable.keys.map(&:class), "still in memory, held by one of #{kept.map(&:class).uniq}"
  end

  def context_menu(session)
    held = session.model
    entry = PhComposer::Declarations::MenuEntry.new(:label => "Item", :handler => ->(_session) { held },
                                                    :state => ->(_session) { session.id })
    UI::Menu.new("Context").tap { |menu| Commands.send(:add_menu_entries, menu, [entry], session) }
  end
end
