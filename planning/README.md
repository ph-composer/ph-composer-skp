# planning/

Working plans for PH-Composer. See [`.instructions.md`](.instructions.md) for
the rules and folder contract (canon lives in the `planning-conventions`
skill).

**To work on something,** start from the [open issues](https://github.com/ph-composer/ph-composer-skp/issues). Each one links the
packet here that holds its plan. An issue whose scope is not settled needs the maintainer's go before code: comment there.

**Read order:** [`STATUS.md`](STATUS.md) first, then [`ROADMAP.md`](ROADMAP.md) for the sequence,
[`DECISIONS.md`](DECISIONS.md) for the open cross-cutting choices, then
[`FOUNDING_BRIEF.md`](FOUNDING_BRIEF.md) for why the repository exists and what it inherits.

## Layout

```
planning/
  README.md            # this file
  STATUS.md            # master index of active work
  ROADMAP.md           # phase order of the core features, high level
  DECISIONS.md         # cross-cutting choices that need Ed's answer
  FOUNDING_BRIEF.md    # origin, transplant tables, decisions, naming record
  native-acceptance/   # real-host acceptance cases, results ledger and tooling notes
  features/            # new-capability packets, grouped by roadmap phase
    phase-NN-<name>/   #   one directory per roadmap phase (features/phase-NN-<name>/<slug>/);
                       #   the active phase's directory is also its coordinating packet
    cross-phase/       #   packets delivered in slices across several phases
    unscheduled/       #   packets with no roadmap phase yet
  refactor/            # cross-cutting refactors    (refactor/<slug>.md or <slug>/)
  bugs/                # reproduced defects         (bugs/<slug>.md + README index)
  archive/             # completed/superseded work  (archive/<slug>/ + README index)
```

Folders are created on first need. An absent folder means no work of that kind yet.
