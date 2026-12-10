# Extensions menu cleanup: status

DATE: 2026-12-10
STATUS: Complete
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#733](https://github.com/ph-composer/ph-composer-skp/issues/733)

## Current state

Complete 2026-12-10: both stages done, packet archived, #733 closed. Scoped 2026-12-10. Ed approved the target menu and the decision to keep Make Zone (D-EM-1), and
authorized `EM-01` the same day. Q-EM-1 is settled (D-EM-5): the Extensions menu has 10 entries.

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| `EM-01` Placement option, declarations, docs | Merged to main | [PR #734](https://github.com/ph-composer/ph-composer-skp/pull/734) | Squash-merged 2026-12-10T13:58Z as `c20fe8b0`; CI green on head `e4259d5c` (Ruby 2.7.2 and 3.2.2). Follow-up [PR #736](https://github.com/ph-composer/ph-composer-skp/pull/736) merged 2026-12-10T15:13Z as `410e9e8d`: the Setup submenu no longer calls `menu.entries`, which SketchUp's `UI::Menu` lacks. Gemini `gemini-4-neon-high` round 1: two P2 and one P3, all fixed in `0aa96e69` (nil placement refused, built-in inventory test, a feature Setup submenu merged); `make ci` passed again; no second round (no P0 or P1). `make ci` passed (JS 201 pass, Python 548 passed / 1 skipped, hostkit 68 runs, RBZ 902 files). New tests: `test_an_item_is_on_the_extensions_menu_only_when_it_asks`, `test_a_menu_item_placement_is_false_true_or_setup` |
| `EM-02` Host check and closeout | Complete | [#733](https://github.com/ph-composer/ph-composer-skp/issues/733) | 2026-12-10 on SketchUp 26.1.188 with the `main` build at `b1b22290`, background control only: the 10-entry Extensions menu and the Setup submenu read as targeted; Zone, Face, Space, Volume and loose Group selections carry their right-click items; Shortcuts lists Extensions items and right-click items only for the selection present. [Evidence](../../native-acceptance/evidence/extensions-menu-em02-2026-12-10.md); host facts folded into `context/SKETCHUP_HOST_BEHAVIOR.md` (Menus) and `context/NATIVE_CONTROL_CAPABILITIES.md` |

## Settled questions

- **Q-EM-1 (settled 2026-12-10, D-EM-5):** Place Window… opens a Window Type picker with nothing
  selected (`choose_from_menu`), so Place Windows stays. Hot water piping's arm item re-arms the last
  type the panel's bar chose and refuses until then, and Stop applies only while the tool runs, so
  Hot water piping is right-click only.
