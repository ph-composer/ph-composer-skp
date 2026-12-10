# Extensions menu cleanup: plan

DATE: 2026-12-10
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#733](https://github.com/ph-composer/ph-composer-skp/issues/733)

## Why the menu is long

`Commands.install` (`src/ph_composer/shell/commands.rb`) builds Extensions > PH-Composer once, from
every registered `menu_item` grouped by its `menu` name. Only `menu_entries` providers are left out.
The right-click menu is built on every click from the same declarations, and it drops each item
whose `available:` test declines. Every selection action therefore appears in both menus, but only
the right-click menu shows it when it applies.

## What the Extensions menu is for

The reasons to keep an entry in the menu bar:

- **Keyboard shortcuts.** SketchUp's Preferences > Shortcuts lists menu-bar commands. Right-click
  items are rebuilt on each click and, as far as we know, cannot take a shortcut. This is not measured
  in this repo. `EM-02` records what the Shortcuts list shows.
- **Accessibility and search.** The menu bar can be reached by keyboard and VoiceOver, and macOS
  Help > Search finds its items.
- **No selection, panel closed.** Help, Feedback and setup work with nothing selected.

These reasons cover entry points, viewport tools and setup. They do not cover selection edits, which
belong on right-click, where SketchUp users look for them.

## Inventory

| Current entry | Declared in | Goes to |
| --- | --- | --- |
| Open PH-Composer | `shell/commands.rb` | Keep |
| Colour by ▸ | `shell/commands.rb` | Keep |
| Make Zone | `features/zones/zone/menu.rb` | Keep (D-EM-1) |
| Set Name…, Set Building-Segment…, Set Level…, Set Ground depth… | `features/zones/zone/selection.rb` | Right-click only |
| Solve adjacencies for selected Zones | `features/zones/zone/selection.rb` | Right-click only |
| Convert to Window Type… | `features/windows/declarations/convert_route.rb` | Right-click only |
| Create Space from Floor Surface… | `features/spaces/declarations/create_route.rb` | Right-click only |
| Height from solid… | `features/spaces/height_from_solid_menu.rb` | Right-click only |
| Set Height | `features/spaces/set_height_tool.rb` | Right-click only (starts with the selection's Volume already picked) |
| Edit Floor Surface | `features/spaces/edit_floor_surface_menu.rb` | Right-click only |
| Add New Volume to Space | `features/spaces/add_volume_menu.rb` | Right-click only |
| Set as Shading, Clear Shading | `features/shading/declarations/menu.rb` | Right-click only |
| Libraries ▸ (Add Library File…, Add Library Folder…, Approve Export Destination…, Approve Library File…, Approve Library Folder…) | `library/setup_commands.rb`, `shell/location_commands.rb` | Setup ▸ |
| Agent Access ▸ | `agent_access/install.rb` | Setup ▸ |
| Set Face Type ▸ | `features/zones/faces/classify_menu.rb` | Keep: with nothing selected, a choice starts the paint tool |
| Set Face Boundary ▸ | `features/zones/faces/classify_menu.rb` | Keep the boundary values; New attached zone… goes right-click only |
| Repair ▸ | `features/zones/zone/split_identity_menu.rb`, `independence_menu.rb` | Right-click only |
| Place Windows ▸ (Place Window…, Stop Place) | `features/windows/declarations/viewport.rb` | Keep (D-EM-5) |
| Space labels ▸ | `features/spaces/readouts.rb` | Right-click only; the panel's Spaces Labels menu also covers it |
| Thermal bridge ▸ (arm, Stop) | `features/thermal_bridges/declarations/edge_tool.rb` | Keep |
| Climate ▸ | `features/climate/declarations/folders.rb` | Setup ▸ |
| Hot water piping ▸ (arm, Stop) | `features/piping/declarations/pipe_tool.rb` | Right-click only (D-EM-5) |
| Help and Diagnostics…, Send Feedback… | `shell/commands.rb` | Keep |

Shading, Add New Volume to Space and Edit Floor Surface have no panel route. Right-click is their
only route after this change, as it already is in practice.

## Target menu

```
Open PH-Composer
Colour by ▸
Make Zone
Set Face Type ▸
Set Face Boundary ▸
Place Windows ▸
Thermal bridge ▸
Setup ▸        Add Library File…, Add Library Folder…, Approve Export Destination…,
               Approve Library File…, Approve Library Folder…
               ———
               Agent Access…
               ———
               Climate Data on This Computer…
———
Help and Diagnostics…
Send Feedback…
```

The right-click PH-Composer submenu is unchanged.

## Contract change

`Registry#menu_item` (`src/ph_composer/shell/registry.rb`) takes one new keyword,
`extensions_menu:`, with three values:

- `false` (default): right-click only.
- `true`: also in the Extensions menu, under its `menu` name as today.
- `:setup`: also in the Extensions menu's Setup ▸ submenu, grouped by its `menu` name with a separator
  between groups.

`in_setup:` is unchanged and independent: it still lists an item in the panel's Setup view under
its `menu` name. Agent Access and Climate declare both `extensions_menu: :setup` and `in_setup: true`.
Libraries and the three Approve items declare only `extensions_menu: :setup`, because the panel's Libraries page has its own
setup (`html/library/setup.js`).

`menu_entries` providers stay right-click only and take no placement. `Commands.install_feature_menus`
filters on the placement when it is not contextual. `shell/` still names no feature or label, and the
Setup ▸ label is a shell constant like `COLOUR_BY`.

Documents to update in `EM-01`:

- `context/EXTENSIBILITY.md` § Native menu items, § Setup entries (both examples) and § Toolbar items
  if it mentions the Extensions menu.
- `context/CONTRACTS.md` row "Menu item".
- `docs/SHADING.md` line 10 (Set as Shading from Extensions) becomes right-click only.
  `docs/AGENT_ACCESS.md` line 9 becomes Extensions > PH-Composer > Setup > Agent Access….
  `docs/HELP.md` and the Colour by references are unaffected.
- Evidence files under `planning/native-acceptance/` stay as written: they record what was true on
  their date.

## Decisions

- **D-EM-1 (Ed, 2026-12-10):** Keep Make Zone in the Extensions menu. It is the first step in the
  user guide and benefits from a shortcut.
- **D-EM-2:** The default placement is right-click only. A contributor opts into the menu bar. The
  menu then grows only by deliberate choice, including for third-party features.
- **D-EM-3:** Machine setup gets one Setup ▸ submenu, matching the panel's gear Setup view.
- **D-EM-5 (settles Q-EM-1, 2026-12-10):** Place Windows stays; Hot water piping is right-click only,
  because neither of its items does anything from a menu that cannot see whether the bar armed the tool.
- **D-EM-4:** No compatibility. The product is pre-release, and a user shortcut bound to a removed
  item is lost.

## Stages

### EM-01: Placement option, declarations, docs (one PR)

1. Settle Q-EM-1 (STATUS.md) by reading the two handlers. Settle it on the host only if the code
   leaves it open.
2. Add `extensions_menu:` to `Declarations::MenuItem` and `Registry#menu_item`. Registry validation
   accepts `false`, `true` and `:setup` only.
3. `Commands`: filter the static build on placement, and build Setup ▸ from `:setup` items.
4. Set `extensions_menu: true` on Make Zone, the Set Face Type and Set Face Boundary values, Place
   Window… and Stop Place, the Thermal bridge and Hot water piping arm and Stop items. Set `:setup` on
   Libraries, Agent Access and Climate. Every other declaration takes the default.
5. Tests: one in `tests/registry_test.rb` for the keyword and its validation; one commands test that
   the static menu holds exactly the opted-in items with Setup ▸ grouped; one that a default item still
   reaches the contextual build. Update the existing feature menu tests that assert Extensions
   placement (`tests/shading_menu_test.rb`, `tests/spaces_*_menu_test.rb`, `tests/library_setup_commands_test.rb`
   and the others that `grep menu_item tests` lists).
6. Update the documents listed above. Run `make ci`.

### EM-02: Host check and closeout

On macOS SketchUp 26.1.188 with the installed build of `EM-01`'s merge commit:

1. Read Extensions > PH-Composer with `app_menu` and compare it with the target menu.
2. Select a Zone Group, a Face, a Space Volume and a loose Group in turn, and read
   Edit > "<n> <entities>" > PH-Composer through `app_menu`. That route carries the right-click items
   and needs no full-screen hold (`context/NATIVE_CONTROL_CAPABILITIES.md`). Confirm that each removed
   entry is still there when it applies.
3. Open Preferences > Shortcuts, filter on PH-Composer and record whether the menu-bar items are listed
   and right-click items are not.
4. Record evidence under `planning/native-acceptance/evidence/`, run `docs-pass`, archive this packet
   and close #733.
