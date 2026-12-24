# Rule ledger: agent instructions

DATE: 2026-12-24
STATUS: Complete. [RESULTS.md](RESULTS.md) holds the measurements behind the rows marked "reader".

Each row is one rule, however many files state it. **Held by** names what fails when the rule is broken.
"Reader" means no check can decide it. Rows about facts of the host, the domain or a public contract are left
out: those documents are reference, not instructions.

| Rule | Stated in | Held by |
| --- | --- | --- |
| Foundation names no feature; features declare `requires` | Standards, extensibility, review | `lint-architecture` |
| Pure files reach no host or browser global | Standards, review | `lint-architecture`, ESLint, `panel-manifest-check` |
| Transactions, transparent operations, `active_path=`, `Model#delete_attribute` | Standards, tech stack, review | `lint-architecture` |
| No `Panel`, handler request or record write shortcut in features | Tech stack, review | `lint-architecture` |
| Error classes: no string, `StandardError` or bare `Error` raise | Standards, review | `lint-architecture` (new) |
| Ruby 2.7 syntax plus `Data.define` | Standards, review | `lint-architecture` (new) |
| "Nothing was written." once on a refused mutation, never on a read | Standards, review | `Outcome.refused` adds or removes it; dispatch tests |
| Ruby layout, line, method and class length, frozen strings, semicolons | Standards, development guide | RuboCop |
| No placeholder comment or unexplained `rubocop:disable` | Standards | `lint-architecture` |
| Declared globals, loose equality, `alert`, `eval`, a direct `NodeList.forEach`, `.innerHTML`, feature timers, `sketchup` | Standards, UI skill, review | ESLint |
| One syntax style per JavaScript file | Standards | ESLint (new) |
| The panel's own tooltip, never a native `title` | UI patterns | ESLint (new); two older uses are exempt, see #985 |
| Rounded boxes and partial borders; raw colours; highlight tokens declared once | Standards, UI skill, tech stack, review | `lint-css` |
| Typed Python parameters and returns; lazy `stack.load` | Standards | Ruff |
| `from __future__ import annotations` | Standards | Ruff (new) |
| Shipped code cites no planning document or identifier | Standards | `lint-citations` |
| A cited section of an engineering document exists | Standards | `lint-docs` (new) |
| Instructions name real targets, files, kit functions and tokens | None | `lint-docs` (new) |
| Public docs hold no dash | Stage brief | `lint-docs` (new) |
| Each skill is linked for Claude Code | Development guide | `lint-docs` (new); CI checked changed skills only |
| Each packet has its index row | Planning conventions | `lint-docs` (new) |
| Instruction files stay small | None | `lint-docs` byte budgets (new) |
| No home path or private folder in the tree | AGENTS, review | `lint-paths` |
| DCO sign-off | AGENTS, development guide, stage brief | `commit-msg` hook, CI |
| No code pushed straight to `main` | Development guide, stage brief | `pre-push` hook |
| Panel change carries a screenshot | AGENTS, UI skill, review, stage brief | `pr_guard.py` |
| Pull request states `Risk:` and `Rollback:` | Stage brief | `pr_guard.py` (new) |
| Public operation change moves the API minor version | Stage brief, review, contracts | `ci-diff`; a tool schema is left to the reader |
| Guide, reference and goldens regenerated | Stage brief, development guide | `fixtures-check` |
| Panel and runtime manifests regenerated | Verify skill, development guide | `panel-manifest-check`, `runtime-check`; `make verify` writes them (new) |
| JavaScript tests run below the memory guard | Verify skill, development guide | The DOM stub refuses to load without it (new) |
| Which checks a changed file needs | Verify skill, UI skill, development guide | `make verify` (new) |
| Native results are append-only and recovery is recorded | Native acceptance skill | `ledger-check`, CI |
| A new or changed test is seen failing | Verify skill | Reader; the text helps |
| `Data.define` for plans and values, `Struct` only when mutated | Standards | Reader; the text decides it |
| `fetch` for a required key | Standards | Reader; the code teaches it |
| Names carry the domain meaning, units and identity | Standards | Reader; the code teaches the units |
| A blocked action says why, beside it, with the kit's reason button | UI skill | Reader; the code teaches it |
| New panel module carries its role suffix | Standards | Reader; `ci-diff` prints an advisory line |
| Which documents a public change needs | Stage brief | Reader; the guide and contracts held without the text, the interface document did not. `make verify` reminds |
| Stage only named paths | Stage brief | Reader |
| Hierarchy, disclosure, notices, drawing interaction | UI skill | Reader |
| Severity calibration | Review instructions | Reader; the text decides it |
| Host sitting etiquette and approval cards | Native acceptance skill | Reader |
