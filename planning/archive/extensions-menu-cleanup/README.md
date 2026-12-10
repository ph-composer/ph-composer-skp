# Extensions menu cleanup

DATE: 2026-12-10
STATUS: Complete
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#733](https://github.com/ph-composer/ph-composer-skp/issues/733)

Extensions > PH-Composer lists 28 entries. Most are actions on the current selection, which the
Extensions menu cannot filter: `Commands.install` builds it once at startup from every registered
`menu_item`, while the right-click menu asks each item's `available:` test and drops the ones that
decline. This refactor makes the right-click menu the only home of selection actions and leaves the
Extensions menu with 10 entries: entry points, viewport tools, setup, help and feedback.

No action is removed. Each one keeps its right-click route, its panel route, or both.

## Read order

1. [PLAN.md](PLAN.md): current inventory and where each entry goes, the target menu, the contract
   change, decisions and stages (`EM-01`, `EM-02`).
2. [STATUS.md](STATUS.md): stage ledger.

## Related

- [zones-entry-points](../../features/unscheduled/zones-entry-points/README.md) proposes a Make Zone toolbar button. Adding
  toolbar buttons is a separate question and is not part of this packet.
