# frozen_string_literal: true

module PhComposer
  # The native commands: the Extensions submenu entries that open the panel or support tools, the
  # Colour by menu built from whatever modes are registered, and the feature submenus.
  #
  # Nothing here names a feature or carries a feature's words. A feature that wants a native menu
  # declares `menu_item` in its own `install`, and it appears in the viewport context menu, and here when
  # it asks for `extensions_menu`, with no line added below (context/EXTENSIBILITY.md).
  module Commands
    OPEN_PANEL = "Open PH-Composer"
    # SketchUp drops "&" (and "&&") from menu titles, so the menu spells the window's name out.
    HELP = "Help and Diagnostics…"
    SEND_FEEDBACK = "Send Feedback…"
    COLOUR_BY = "Colour by"
    COLOUR_BY_OFF = "Off"
    SETUP = "Setup"
    ICONS_DIR = File.expand_path("../icons", __dir__)
    OPEN_PANEL_ICON = "mark"

    class << self
      attr_reader :open_panel, :help, :colour_by_menu, :feature_menus, :toolbar, :toolbar_commands

      def install
        return if @installed

        @open_panel = UI::Command.new(OPEN_PANEL) { Panel.show }
        @open_panel.menu_text = OPEN_PANEL
        @open_panel.tooltip = OPEN_PANEL
        @open_panel.status_bar_text = "Open the PH-Composer panel for the active Model"
        assign_vector_icon(@open_panel, icon_path(OPEN_PANEL_ICON))
        submenu = UI.menu("Extensions").add_submenu(EXTENSION_NAME)
        submenu.add_item(@open_panel)
        install_colour_by(submenu)
        @feature_menus = install_feature_menus(submenu)
        track_extensions_menu(submenu)
        # Both commands are reachable when there is no Model and the panel is closed.
        submenu.add_separator
        @help = submenu.add_item(HELP) { SupportDialog.show }
        submenu.add_item(SEND_FEEDBACK) { Panel.open_feedback }
        @toolbar = install_toolbar
        # The same submenus on a right-click, which is where a modal painting tool is reached from
        # in SketchUp's own grammar. A contextual build asks each item whether it applies to what is
        # there, and a submenu whose items all decline does not appear at all.
        UI.add_context_menu_handler { |menu| install_feature_menus(menu, :contextual => true) }
        @installed = true
      end

      # One PH-Composer toolbar holding Open PH-Composer first, followed by any feature-declared
      # `toolbar_item` contributions in registration order. Restores prior visibility across restarts
      # and shows on first install (TB_NEVER_SHOWN).
      def install_toolbar
        bar = UI::Toolbar.new(EXTENSION_NAME)
        bar.add_item(@open_panel)
        @toolbar = bar
        @toolbar_commands = {}
        append_toolbar_items(Registry.current.toolbar_items.values)
        bar.get_last_state == TB_NEVER_SHOWN ? bar.show : bar.restore
        bar
      end

      # Appends newly published toolbar items to the live toolbar, so a third-party extension that
      # calls `Registry.install` after PH-Composer starts gets its buttons without recreating the bar.
      # Failures are isolated per item so a native toolbar error never leaves a registration batch
      # half-published or prevents sibling buttons from attaching.
      def append_toolbar_items(declarations)
        return unless @toolbar

        declarations.each do |declaration|
          next if @toolbar_commands.key?(declaration.name)

          attach_toolbar_item(declaration)
        end
      end

      def attach_toolbar_item(declaration)
        command = build_toolbar_command(declaration)
        @toolbar.add_item(command)
        @toolbar_commands[declaration.name] = command
        @toolbar.add_separator if declaration.separator_after
      rescue *CONTRIBUTED_ERRORS => error
        Diagnostics.log("toolbar_failed", "operation" => declaration.name, "error_class" => error.class.name)
      end

      def build_toolbar_command(declaration)
        command = UI::Command.new(declaration.label) do
          if declaration.requires_session
            with_session { |session| declaration.handler.call(session) }
          else
            declaration.handler.call
          end
        end
        command.menu_text = declaration.label
        command.tooltip = declaration.tooltip || declaration.label
        command.status_bar_text = declaration.status_bar_text || command.tooltip
        icon = Sketchup.platform == :platform_osx ? declaration.icon_mac : declaration.icon_win
        assign_vector_icon(command, icon)
        if declaration.state || declaration.requires_session
          command.set_validation_proc { toolbar_state_check(declaration) }
        end
        command
      end

      def toolbar_state_check(declaration)
        session = Sessions.current
        return MF_GRAYED if declaration.requires_session && !session
        return MF_ENABLED unless declaration.state

        contributed(declaration, MF_UNCHECKED) { declaration.state.call(session) }
      end

      def assign_vector_icon(command, path)
        command.small_icon = path
        command.large_icon = path
      end

      # SketchUp vector toolbar icons: PDF on macOS, SVG on Windows (context/SKETCHUP_HOST_BEHAVIOR.md).
      def icon_path(stem)
        ext = Sketchup.platform == :platform_osx ? "pdf" : "svg"
        File.join(ICONS_DIR, "#{stem}.#{ext}")
      end

      # Built from whatever modes are registered, in registration order, so a feature that declares
      # one reaches this menu without a line here. Turning a mode on writes nothing to the Model, so
      # these are menu items rather than registered actions.
      def install_colour_by(submenu)
        @colour_by_menu = submenu.add_submenu(COLOUR_BY)
        @colour_by_names = []
        @colour_by_section = :modes
        append_colour_modes(Registry.current.colour_modes.values)
        off = @colour_by_menu.add_item(COLOUR_BY_OFF) { colour_by(&:deactivate) }
        @colour_by_menu.set_validation_proc(off) { colour_by_check(nil) }
        append_colour_readouts(Registry.current.colour_readouts.values)
      end

      # Adds newly published modes and readouts to the live menu, so an extension that calls
      # `Registry.install` after PH-Composer starts gets its items. SketchUp adds only at a menu's end
      # (context/SKETCHUP_HOST_BEHAVIOR.md, "Menus"), so they follow what is already there.
      def append_colour_by(modes, readouts)
        return unless @colour_by_menu

        append_colour_modes(modes)
        append_colour_readouts(readouts)
      end

      def append_colour_modes(modes)
        modes.each do |mode|
          attach_colour_by_item(:modes, mode, -> { colour_by_check(mode.name) }) do
            colour_by { |service| service.activate(mode.name) }
          end
        end
      end

      # Each readout is checked while it is on; they are independent of the mode, so choosing one never
      # turns a mode on or off.
      def append_colour_readouts(readouts)
        readouts.each do |readout|
          attach_colour_by_item(:readouts, readout, -> { readout_check(readout.name) }) do
            colour_by { |service| service.readout(readout.name, :on => !service.readouts_on.include?(readout.name)) }
          end
        end
      end

      # One mode or readout, added once however often its feature is installed, after a separator where
      # modes and readouts meet. The menu cannot be read back, so what it holds is kept here. The feature
      # is already published, so an item SketchUp refuses is logged and costs only itself.
      def attach_colour_by_item(section, declaration, check, &choose)
        return if @colour_by_names.include?(declaration.name)

        @colour_by_menu.add_separator unless @colour_by_section == section
        @colour_by_section = section
        item = @colour_by_menu.add_item(declaration.label, &choose)
        @colour_by_names << declaration.name
        @colour_by_menu.set_validation_proc(item, &check)
      rescue *CONTRIBUTED_ERRORS => error
        Diagnostics.log("menu_failed", "operation" => declaration.name, "error_class" => error.class.name)
      end

      # One submenu per declared `menu` name, its items in registration order; a menu named EXTENSION_NAME
      # is no submenu, its items sit directly in the extension's own menu. The right-click menu holds all of
      # it under one PH-Composer submenu, which appears only when something in it applies. The Extensions
      # menu, blind to the selection, holds only the items that asked for it, then a Setup submenu of the
      # `:setup` items, one separated group per submenu name; `append_extensions_items` adds to it later.
      # The submenu name and every label come from the declaring feature; this groups them and knows
      # nothing else.
      def install_feature_menus(parent, contextual: false)
        session = Sessions.current
        groups = feature_groups(session, contextual) { |item| item.extensions_menu == true }
        setup = contextual ? [] : feature_groups(session, false) { |item| item.extensions_menu == :setup }
        return {} if groups.empty? && setup.empty?

        root = contextual ? parent.add_submenu(EXTENSION_NAME) : parent
        menus = groups.to_h do |name, entries|
          menu = name == EXTENSION_NAME ? root : root.add_submenu(name)
          add_menu_entries(menu, entries, session)
          [name, menu]
        end
        unless setup.empty?
          shared = menus.key?(SETUP)
          menus[SETUP] = install_setup(shared ? menus[SETUP] : root.add_submenu(SETUP), setup, session, shared)
        end
        menus
      end

      # Items in the extension's own menu first, then each named submenu, in registration order. A
      # contextual build keeps what is available; a static one keeps what `placed` accepts.
      def feature_groups(session, contextual, &placed)
        resolved_scope = nil
        scope_for = -> { resolved_scope ||= Scope.active(session.model) if session }
        groups = Registry.current.menu_items.each_value.group_by(&:menu).filter_map do |name, declarations|
          declarations = if contextual
                           declarations.select { |item| available?(item, session, :scope => scope_for) }
                         else
                           declarations.select(&placed)
                         end
          entries = declarations.flat_map { |item| menu_entries(item, session, :scope => scope_for) }
          [name, entries] unless entries.empty?
        end
        groups.partition { |name, _entries| name == EXTENSION_NAME }.flatten(1)
      end

      # A feature's own submenu named Setup is the same submenu: the `:setup` groups follow its items.
      # SketchUp's UI::Menu cannot be read back, so the caller says whether items are already there.
      def install_setup(menu, groups, session, follows_items)
        groups.each_with_index do |(_name, entries), index|
          menu.add_separator if index.positive? || follows_items
          add_menu_entries(menu, entries, session)
        end
        menu
      end

      # What the live Extensions menu holds, kept here because a UI::Menu cannot be read back: the names of
      # the items placed at startup, and the last group in Setup.
      def track_extensions_menu(submenu)
        placed = Registry.current.menu_items.values.select(&:extensions_menu)
        @extensions_menu = submenu
        @extensions_names = placed.map(&:name)
        @setup_group = placed.select { |item| item.extensions_menu == :setup }.map(&:menu).uniq.last
        @setup_group ||= SETUP if @feature_menus.key?(SETUP)
        @extensions_menu_extended = false
      end

      # Adds newly published `extensions_menu` items to the live menu, so an extension that calls
      # `Registry.install` after PH-Composer starts gets them. SketchUp adds only at a menu's end
      # (context/SKETCHUP_HOST_BEHAVIOR.md, "Menus"), so each follows what its submenu already holds.
      def append_extensions_items(declarations)
        return unless @extensions_menu

        added = declarations.select { |item| item.extensions_menu && !@extensions_names.include?(item.name) }
        added.group_by { |item| [item.extensions_menu, item.menu] }.each_value do |group|
          group.each { |item| attach_extensions_item(item) }
        end
      end

      # The feature is already published, so an item SketchUp refuses is logged and costs only itself.
      def attach_extensions_item(item)
        @extensions_names << item.name
        add_menu_entries(late_menu(item), [item], nil)
      rescue *CONTRIBUTED_ERRORS => error
        Diagnostics.log("menu_failed", "operation" => item.name, "error_class" => error.class.name)
      end

      # Where a late item goes: the submenu it names, made when there is none, or the extension's own menu.
      # A Setup group other than the last one there starts after a separator.
      def late_menu(item)
        name = item.extensions_menu == :setup ? SETUP : item.menu
        return extended_menu if name == EXTENSION_NAME

        menu = (@feature_menus[name] ||= extended_menu.add_submenu(name))
        if name == SETUP
          menu.add_separator if @setup_group && @setup_group != item.menu
          @setup_group = item.menu
        end
        menu
      end

      # The extension's own menu, with one separator between Send Feedback and everything added later.
      def extended_menu
        @extensions_menu.add_separator unless @extensions_menu_extended
        @extensions_menu_extended = true
        @extensions_menu
      end

      def add_menu_entries(menu, entries, session)
        entries.each do |declaration|
          item = menu.add_item(declaration.label) do
            with_session do |current|
              if declaration.is_a?(Declarations::MenuEntry) && !current.equal?(session)
                raise CodedError.new("session.changed", "The active Model changed. Reopen the context menu.")
              end

              declaration.handler.call(current)
            end
          end
          menu.set_validation_proc(item) { item_check(declaration) } if declaration.state
          menu.add_separator if declaration.separator_after
        end
      end

      # Only the context menu carries entry providers, and it has already tested each one's `available`.
      def menu_entries(item, session, scope: nil)
        return [item] unless item.entries
        return [] unless session

        entries = contributed(item, []) { item.entries.call(read_request(item, session, :scope => scope)) }
        unless entries.is_a?(Array) && entries.all? { |entry| valid_menu_entry?(entry) }
          raise InternalError, "#{item.name} returned invalid native menu entries."
        end

        entries
      end

      # A MenuEntry with a label to show, a callable handler, and a callable state when it has one.
      def valid_menu_entry?(entry)
        entry.is_a?(Declarations::MenuEntry) && entry.label.is_a?(String) && !entry.label.strip.empty? &&
          entry.handler.respond_to?(:call) && (entry.state.nil? || entry.state.respond_to?(:call))
      end

      # An item with no `available` is always offered. One that declines is left out of the
      # viewport menu entirely rather than greyed, because a right-click menu is already long.
      def available?(item, session, scope: nil)
        return false unless session
        return true unless item.available

        contributed(item, false) { item.available.call(read_request(item, session, :scope => scope)) }
      end

      # A contributor's test or provider that raises costs only its own item: it is logged and left
      # out, so one defect cannot remove every other feature's context menu. The entry shape check
      # above still raises, because an invalid shape is a contract violation the suite must catch.
      def contributed(item, omitted)
        yield
      rescue *CONTRIBUTED_ERRORS => error
        Diagnostics.log("menu_failed", "operation" => item.name, "error_class" => error.class.name)
        omitted
      end

      # Availability tests and entry providers read the Model the way a query handler does, under
      # their owner's declared dependencies, without issuing a caller handle.
      def read_request(item, session, scope: nil)
        active_scope = scope.respond_to?(:call) ? scope.call : scope
        HandlerRequest.for(session, :owner => item.owner, :name => item.name, :scope => active_scope)
      end

      def item_check(declaration)
        session = Sessions.current
        session ? declaration.state.call(session) : MF_UNCHECKED
      end

      def with_session
        session = Sessions.current
        return unless session

        yield session
      rescue UserError => error
        session.notice(error.message, :tone => :warning)
      end

      def colour_by
        with_session { |session| yield ColourBy.for(session) }
      end

      def colour_by_check(name)
        session = Sessions.current
        active = session && ColourBy.for(session).mode_name
        active == name ? MF_CHECKED : MF_UNCHECKED
      end

      def readout_check(name)
        session = Sessions.current
        session && ColourBy.for(session).readouts_on.include?(name) ? MF_CHECKED : MF_UNCHECKED
      end

      def reset_for_test
        @installed = false
        @open_panel = nil
        @colour_by_menu = nil
        @colour_by_names = nil
        @colour_by_section = nil
        @feature_menus = nil
        @extensions_menu = nil
        @extensions_names = nil
        @setup_group = nil
        @extensions_menu_extended = nil
        @toolbar = nil
        @toolbar_commands = nil
      end
    end
  end

  on_reset("commands") { Commands.reset_for_test }
end
