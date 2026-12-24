# Agent instructions: checks first, then the text that earns its place

DATE: 2026-12-24
STATUS: AT-01 and AT-02 implemented.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#977](https://github.com/ph-composer/ph-composer-skp/issues/977)

Follows [#900](https://github.com/ph-composer/ph-composer-skp/issues/900) and
[#923](https://github.com/ph-composer/ph-composer-skp/issues/923), which turned the first rules into checks.

| Stage | Scope | State |
| --- | --- | --- |
| AT-01 | Checks for rules that were only written down; `make verify` | Implemented ([#978](https://github.com/ph-composer/ph-composer-skp/pull/978)) |
| AT-02 | Measure the instruction text with `tools/agent_eval.py`, then trim what changes nothing | Implemented |

[LEDGER.md](LEDGER.md) lists each rule and what holds it. [RESULTS.md](RESULTS.md) says which text changed what an
agent did.

## Scope

In: `AGENTS.md`, `REVIEW.md`, `.agents/`, the coding standards, the development guide and the tool indexes, about
150 KB. There are no Cursor rules and no tracked `CLAUDE.md`.

Out: the other engineering documents (contracts, host behavior, architecture, glossary), which agents read as
reference; the generated API reference and shipped agent guide; user documentation; archived planning.
