# Extensions menu cleanup: status

DATE: 2026-12-10
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#733](https://github.com/ph-composer/ph-composer-skp/issues/733)

## Current state

Scoped 2026-12-10. Ed approved the target menu and the decision to keep Make Zone (D-EM-1).
Implementation is not authorized yet.

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| `EM-01` Placement option, declarations, docs | Scoped | [#733](https://github.com/ph-composer/ph-composer-skp/issues/733) | Settle Q-EM-1 first |
| `EM-02` Host check and closeout | Scoped | [#733](https://github.com/ph-composer/ph-composer-skp/issues/733) | Background control is enough (see PLAN) |

## Open questions

- **Q-EM-1:** Hot water piping's arm item re-arms the last pipe type, and does nothing until the
  panel's bar has armed one. Place Window…'s availability depends on what is selected. `EM-01` checks
  both from the Extensions menu with nothing selected. A submenu whose only useful item is Stop moves
  to right-click only, and the target drops to 9 or 10 entries. Thermal bridge's arm item is settled:
  `arm_from_menu` asks for a type and quantity in an input box and needs no selection.
