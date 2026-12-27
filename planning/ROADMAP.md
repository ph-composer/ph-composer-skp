# Roadmap

DATE: 2026-10-21
STATUS: Phase 0 and Phase 1 merged to main; Phase 1 archived 2026-09-30. Phase 2 merged to main through PR #15 on 2026-10-01 and archived; its eleven review refactors merged by 2026-10-02 and are archived.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

The high-level order of the core features and where each one stands. [STATUS.md](STATUS.md) is
the index of every tracked item. This file is the sequence. The archived [Phase 1 packet](archive/phase-01-faces-and-zones/README.md)
coordinated the three owning feature plans and their acceptance gates. Feature behavior remains in each PRD.

Cross-cutting choices that need Ed's answer are in [DECISIONS.md](DECISIONS.md). Feature-local
questions remain in their owning PRDs.

Ed inserted [Phase 3a1 agent access](archive/phase-03a1/README.md) after Spaces on 2026-10-17.
It completed on 2026-10-18 and is archived.

Update the State column here when a packet's own STATUS changes. Nothing else in this file
should need regular edits.

## The ordering rule

Build the part nobody has built before first, and prove it end to end before adding breadth.

The predecessor already proved the Assembly Builder, the Window Type editor, the Library tab,
Spaces and units. Those are ports with known cost. What PH-Composer has never done is what
designPH used to do: decide what a Zone is, which faces are envelope, and turn that into a
honeybee model. The first milestone proves two authored Zones through canonical HBJSON and its
report, using a development-only construction fixture. Ed deferred METr export on 2026-09-20
until further feature development; conversion and actual import resume at a later, unscheduled milestone.

Libraries do not come first. A library holds Materials, Frames, Glazings and Psi-Install Types,
and those record kinds are defined by the assemblies and window-types packets. Manual entry is
a complete workflow without any provider. The provider seam lands straight after the first
record kind exists, so it is shaped against a real kind and then reused by the next three.

## Phases

| Phase | Name | Ends when |
| --- | --- | --- |
| 0 | Gates and foundation | The transplanted shell loads in SketchUp, tests pass, and the four spikes have answers |
| 1 | Walking skeleton | A two-Zone model with assigned faces exports a coherent HBJSON/report pair and reloads in honeybee |
| 2 | Envelope | Real assemblies and real windows on that model, with a file library |
| 3 | Rooms and junctions | Spaces and thermal bridges. The model matches what a designPH export gave |
| 4 | Climate | The Model carries a site and a climate chosen from the user's own data |
| 5 | Shading | Faces and Groups tagged as shading reach WUFI-Passive and METr as shading components. No solver |
| 6 | Programs | ProgramTypes, loads and schedules on Zones |
| 7 | Mechanical | Equipment, ducting and piping. METr needs no hand entry before its first run |
| 8 | Post-MVP | Sun path, window overlays, further providers |

Phases 4 to 8 were re-ordered by Ed on 2026-11-15: Climate was promoted from post-MVP, Shading was
reserved, and Programs (was 4a), Mechanical (was 4) and Post-MVP (was 5) took the numbers after
them. Stage, decision, register and roadmap item ids keep their original prefixes (P4-, D4-, P4a-,
4.1 to 4.6, 5.1 to 5.5), so an id's number no longer says which phase it sits in.

Phase 3 closing is the first internal envelope-model release candidate. A consultant can replace
designPH's authoring role with it, but still enters mechanical systems downstream. The Mechanical
phase closing (Phase 7 since 2026-11-15, Phase 4 when D1 was confirmed) is the complete MVP Ed described; Phase 7 closed on 2026-11-28, within its completion boundary (METr export, SketchUp 2023 and Windows stay their own gates), and nothing is released. Ed confirmed both boundaries in D1 on 2026-09-18.

## Phase 0: gates and foundation

The [Phase 0 planning packet](archive/phase-00-foundation/README.md) supplies seven stage plans, contract
designs, frozen source disposition and acceptance checks. Product decisions are resolved.
Ed authorized implementation on 2026-09-18; progress is tracked in the packet's STATUS. All seven
stages and the four spikes ran on 2026-09-18, every acceptance row is met, and Phase 0 was merged
through [PR #1](https://github.com/ph-composer/ph-composer-skp/pull/1). The packet is archived.

| # | Item | Kind | State | Why here |
| --- | --- | --- | --- | --- |
| 0.1 | PHX without Excel, [PHX#157](https://github.com/PH-Tools/PHX/issues/157) | external spike | Complete 2026-09-18, [route viable](archive/phase-00-foundation/evidence/spike-phx.md) | The founding brief's first technical gate. If PHX cannot run in Pyodide, METr export needs a different route and phase 1 changes |
| 0.2 | [Foundation transplant](archive/foundation-transplant.md) | refactor | Complete 2026-09-18, merged through PR #1 | Shell, session, record engine, panel module graph, Pyodide runtime shell and test harness. No user feature lands here |
| 0.3 | [Units](archive/units/README.md) | feature, port | Complete and archived 2026-12-27 | Each feature added its own quantities |
| 0.4 | Overlay fill spike | spike | Complete 2026-09-18, [pass](archive/phase-00-foundation/evidence/spike-overlay.md) | Gates Colour-by, which face-assignment needs in phase 1 |
| 0.5 | Window component host spike | spike | Complete 2026-09-18, [flat component holds, five plan consequences](archive/phase-00-foundation/evidence/spike-window.md) | Gates window-types. Cheap to run with 0.4 |
| 0.6 | Edge identity spike | spike | Complete 2026-09-18, [dictionaries survive, and multiply](archive/phase-00-foundation/evidence/spike-edge.md) | Gates thermal bridges, piping, ducting. Cheap to run with 0.4 |
| 0.7 | Development repository home and MVP license boundary | decisions | Confirmed | D5 keeps the UI kit AGPL and external integrations at file/HTTPS seams. D8 places SketchUp development at `ph-composer/ph-composer-skp`, authorized 2026-10-25; product and runtime identities remain PH-Composer |

The host investigations are complete. Their evidence records the PH-Composer development bridge
and current proving host; feature-specific lifecycle and geometry gates remain with their owners.

## Phase 1: walking skeleton

The [execution plan](archive/phase-01-faces-and-zones/PLAN.md) starts from the merged foundation. P1-A binds entity-owned
records and geometry transactions, P1-B builds Zone/face authoring, P1-C proves two-Zone HBJSON,
P1-D completes authoring behavior, P1-E closes the HBJSON/report handoff, and P1-F records acceptance.
The early proof does not mark the full feature packets complete.

| # | Item | State | Note |
| --- | --- | --- | --- |
| 1.1 | [Zones and adjacency](archive/phase-01-zones-and-adjacency/README.md) | Phase 1 scope merged to main; later-phase scope remains | First, because a boundary condition names what is on the other side |
| 1.2 | [Face assignment](archive/face-assignment/README.md) | Phase 1 scope merged to main and host-verified; assembly assignment implemented; affected integration accepted | Face type and boundary condition first. The Assembly column is delivered on the Phase 2 branch. Brings the Classify tools and the Colour-by component |
| 1.3 | [Validation and export](features/cross-phase/validation-and-export/README.md) | Phase 1 HBJSON/report scope merged to main; METr exporter delivered 2026-12-05 by [METr export](archive/metr-export/README.md) | Owns the export run, findings, Export tab, canonical HBJSON/report pair; the METr exporter is a registered exporter on that pair |

Exit: draw two boxes, make them Zones, classify the faces, export and reload the exact HBJSON. Constructions
use one deterministic development-only placeholder. That placeholder is a vertical-slice fixture,
not a user fallback, and packaged/user builds refuse it. Phase 2 closes the gate with real
assemblies.

METr exporter development, PHX-specific runtime integration and actual consumer acceptance were
deferred with no assigned phase; Ed scheduled them on 2026-12-04 and the [METr export](archive/metr-export/README.md)
packet completed them on 2026-12-05. This change leaves envelope and mechanical feature work in their existing order.

## Phase 2: envelope

The [Phase 2 packet](archive/phase-02-envelope/README.md) coordinates the three feature packets
and the remainder of face assignment. Its [plan](archive/phase-02-envelope/PLAN.md) has seventeen
stages, P2-01 to P2-17, and its [decisions](archive/phase-02-envelope/DECISIONS.md) list what
Phase 1 changed in these packets and the ten choices Ed answered on 2026-09-30.

| # | Item | State | Stages | Note |
| --- | --- | --- | --- | --- |
| 2.1 | [Assemblies and materials](archive/assemblies/README.md) | Accepted, archived and merged to main (PR #15) | P2-01 to P2-06 | The largest port. Completes face assignment's assembly column and closes the Phase 1 construction gate |
| 2.2 | [Libraries](archive/libraries/README.md): file provider, Materials kind | Implemented and accepted with stated provenance | P2-07 to P2-09 | The seam, the envelope format and the first kind. Starter library as a separate download |
| 2.3 | [Window Types and placement](archive/window-types/README.md) | Implemented and accepted on current host | P2-10 to P2-14 | Type editor is a port. Placement is new and builds on spike 0.5 |
| 2.4 | Libraries: Frames, Glazings, Psi-Install Types | Implemented and host-verified | P2-15 | Three more kind adapters on the seam from 2.2 |

Exit: the two-Zone model with authored Assemblies and placed window units exports a canonical
HBJSON/report pair from the normal packaged build, and the four definition kinds copy in from a
library file. METr conversion stayed deferred at Phase 1 and shipped on 2026-12-05 ([METr export](archive/metr-export/README.md)).

## Phase 3: rooms and junctions

| # | Item | State | Note |
| --- | --- | --- | --- |
| 3.1 | [Spaces](archive/phase-03a-spaces/README.md) | Complete 2026-10-17, archived; P3a-01 to P3a-12 merged (#135 to #171); S01 to S11 pass with ledger results; the #179 and #188 regressions fixed and rechecked | Built as planned: records, edit contexts and protection, copies, the Spaces view, Mark floor, the four modes, export and Height from solid. Phase 3a, its own packet |
| 3a1 | [Agent access after Spaces](archive/phase-03a1/README.md) | Complete 2026-10-18, archived; P3a1-01 to P3a1-16 merged (#222 to #243); both CLIs through the integrated scenario; open follow-ups #239, #244 | API corrections, an MCP connection served from Ruby for the Codex and Claude Code CLIs, token grants and host execution, semantic Spaces access, artifact disclosure and visual context. Owns all 14 post-Spaces review findings |
| 3.2 | [Thermal bridges](archive/phase-03b-thermal-bridges/README.md) | Complete 2026-10-26, archived; P3b-01 to P3b-09 merged (#302, #308 to #315); T01 to T09 pass with ledger results | New. Depends on spike 0.6. Brings the edge tool that phase 4 reuses. Phase 3b, its own packet |

Ed originally split Phase 3 on 2026-10-03 into two envelope-feature sub-phases:
[3a Spaces](archive/phase-03a-spaces/README.md) and
[3b thermal bridges](archive/phase-03b-thermal-bridges/README.md). Both are complete (3a on 2026-10-17,
3b on 2026-10-26), so Phase 3 closes with the envelope-model content boundary. That is the internal
release candidate D1 names, not a release claim.

The [3a1 packet](archive/phase-03a1/PLAN.md) was the insertion after Spaces, now complete.
It has its own agent/client acceptance boundary and does not invent a technical prerequisite for
thermal bridges. Coordinate their shared declarations, Zones context and export files before
concurrent work. External-agent support and public distribution remain distinct claims.

## Phase 4a: programs

Ed proposed [Phase 4a Programs](archive/phase-06-program/README.md) on 2026-11-14 as the next
work, ahead of the mechanical stages: honeybee-energy ProgramTypes with their loads and schedules,
assigned to Zones and exported to HBJSON. It is the Zone loads packet equipment Q12 defers to.
Scoped on 2026-11-15, including the Building Segment work it stands on and the Programs tab. Its placement and name are question Q4a-01. Every stage was authorized on 2026-11-20; the phase is complete and archived (2026-11-22).

| # | Item | State | Note |
| --- | --- | --- | --- |
| 4a | [Programs](archive/phase-06-program/README.md) | Complete 2026-11-22, archived; [PLAN](archive/phase-06-program/PLAN.md) stages P4a-01 to P4a-12 merged (PRs #539 to #552), the host sitting's fixes in #554 to #557; PG01 to PG12 pass on the host | Supplies the Zone ventilation load Spaces inherits, the People load PHX needs, airtightness, dwellings and per-Zone occupancy counts, and the appliances (Equipment Sets) that Phase 4a Q4a-03 moved out of 4.6 |

## Phase 7: mechanical (was Phase 4; items 4.1 to 4.6)

The [Phase 4 coordinating packet](archive/phase-07-mechanical/README.md) was planned in detail on
2026-10-21: stages P4-01 to P4-15, decisions D4-01 to D4-12 answered as recommended, register M01 to M15. Families 3
to 7, piping and ducting were gate stubs until their interviews. Ed authorized every stage on 2026-11-23, run through
the pr-loop with merge on green and host gates batched by milestone; P4-01 (#564), P4-02 (#565) and P4-03 (#566) merged, and P4-04 (#567), closing MS1 offline; P4-05 to P4-14f merged (#568 to #588; #584 is the issue #585 closed), which completes the implementation, and the post-cap review fixes merged (#590). P4-15's offline part merged (#591), and the closeout (#607). The MS1 to MS3 sittings and the final sitting of 2026-11-27 to 2026-11-28 ([phase-07-final](native-acceptance/evidence/phase-07-final.md)) give every applicable M case a host Pass (M12 superseded, M14b covered by the line-group cases); the evidence merged in #608. Phase 7 is complete and archived (2026-11-28), with its open follow-ups in the [P4-15 evidence](archive/phase-07-mechanical/evidence/p4-15-acceptance.md#follow-ups). Its closing reaches the MVP boundary D1 set, within the packet's completion boundary: the METr file and its import stay with metr-export, the simplified hot water methods wait on honeybee_ph#135, and SketchUp 2023 and Windows remain their own gates. Not released.

Reviewed on 2026-11-22 after Phase 6 Programs
([DECISIONS, Part 4](archive/phase-07-mechanical/DECISIONS.md#part-4-review-after-programs-2026-11-22)):
the packet is corrected to the code as built, stage P4-08b and register row M16 carry the Building
Segment's mechanical cooling, mechanical room temperature and summer ventilation that Phase 6 handed
over, and seven decisions, D4-21 to D4-27, were answered the same day as recommended and bound
into the packet. Phase 3b's stages, which several rows below name as needs, all merged by
2026-10-26.

| # | Item | State | Note |
| --- | --- | --- | --- |
| 4.1 | [Equipment](archive/phase-07-mechanical/equipment/README.md): shared shape and Ventilators | Complete 2026-11-28, archived: Ventilators authored, served and exported offline (P4-01 to P4-04, #564 to #567), and on the Mechanical tab with their balance (P4-05, #568); hot water Systems, Heaters and Tanks authored and exported offline (P4-06, #569) and on the Mechanical tab's Hot Water subtab (P4-07, #570); heat pumps and their per-Segment blend (P4-08, #571); the Building Segment's mechanical settings (P4-08b, #572); electric heaters (P4-09, #573); pumps (P4-10, #574); fans (P4-11, #575); host cases pass (the final sitting, 2026-11-28) | Closes the HBJSON half of the two-Zone, two-ventilator proof; the PHX half is a round trip here (D4-25), and the METr file and its import are metr-export's. Owns the balance by ventilator (Spaces shows balance by Zone only), which counts a By Program Zone at its Program's flow (D4-24). The feature is `ph_composer.mechanical` (D4-22). No Phase 3b dependency |
| 4.2 | [ERV ducting](archive/phase-07-mechanical/erv-ducting/README.md) | Complete 2026-11-28, archived: interviewed 2026-11-23 (D4-37), planned in full 2026-11-24 as P4-14a to P4-14f; Duct Types merged (P4-14a, #581); the shared line-group layer merged (P4-14b, #582); Ducting groups and the duct assignment merged (P4-14c, #583); the line-group operations consolidated (P4-14c2, #585); duct runs and the schedule merged (P4-14d, #586); the ducting export merged (P4-14e, #587); the Ducting pills, the Ventilators columns and Colour-by merged (P4-14f, #588), the last sub-stage; host cases pass (the final sitting, 2026-11-28) | Needs 4.1 and 4.4; Phase 3b's P3b-03, P3b-06, P3b-07 and P3b-08 are merged; a Ducting pill under Ventilation on the Mechanical tab (D4-13) |
| 4.3 | Equipment: hot water system, tanks, heaters | Complete 2026-11-28, archived: Systems, Heaters and Tanks (P4-06, #569) and the Hot Water subtab (P4-07, #570), interviewed 2026-10-21 (H1 to H7); host cases pass (the final sitting, 2026-11-28) | The simplified piping methods wait on [honeybee_ph#135](https://github.com/PH-Tools/honeybee_ph/issues/135) (H5) |
| 4.4 | [Hot water piping](archive/phase-07-mechanical/hot-water-piping/README.md) | Complete 2026-11-28, archived: planned in full 2026-11-24 as P4-13a to P4-13e; Pipe Types merged (P4-13a, #576); Piping groups and assignment merged (P4-13b, #577); the tree and schedule merged (P4-13c, #578); the export merged (P4-13d, #579); the Piping pills, Colour-by and the pipe tool merged (P4-13e, #580); host cases pass (the final sitting, 2026-11-28) | Needs 4.3 and its interview; Phase 3b's P3b-03, P3b-04, P3b-06, P3b-07 and P3b-08 are merged; a Piping pill under Hot Water on the Mechanical tab (D4-13) |
| 4.5 | Equipment: heat pumps, electric heaters | Complete 2026-11-28, archived: heat pumps and their per-Segment blend merged (P4-08, #571); electric heaters merged (P4-09, #573); heat pumps settled at the wireframe review of 2026-11-15 (D4-14 to D4-16), electric heaters interviewed 2026-11-23 (D4-33); host cases pass (the final sitting, 2026-11-28) | The blended heat pump is one per Building Segment (D4-23). Stage P4-08b adds the Building Segment's mechanical settings from the Phase 6 handoff |
| 4.6 | Equipment: pumps, fans, appliances | Complete 2026-11-28, archived: pumps merged (P4-10, #574), fans merged (P4-11, #575), interviewed 2026-11-23 (D4-34, D4-35); host cases pass (the final sitting, 2026-11-28) | Appliances moved to [Phase 4a](archive/phase-06-program/README.md) as Equipment Sets on 2026-11-14 (Q4a-03, revising equipment Q12); pumps and fans remain here |

## Phase 8: post-MVP (was Phase 5; items 5.1 to 5.5)

Climate data (5.1) is now [Phase 4](archive/phase-04-climate/README.md) and
[Phase 5: shading](archive/phase-05-shading/README.md) was scoped on 2026-11-19 and archived complete on 2026-11-20; neither has a section above yet.

| # | Item | State | Note |
| --- | --- | --- | --- |
| 5.1 | [Climate data](archive/phase-04-climate/README.md) | Promoted to Phase 4 on 2026-11-15; [PLAN](archive/phase-04-climate/PLAN.md) stages P4c-01 to P4c-12 authorized 2026-11-17; P4c-01 to P4c-12 merged (PRs #512 to #523), the review fixes in PR #524 (`73ef7ba9`); complete and archived 2026-11-18, with host acceptance open for Ed's verification pass. The site, one Phius climate per Model and the design temperatures ship; the hourly weather file is deferred | Ships no datasets. Reuses honeybee-ph EPW-to-monthly conversion for preliminary work; user-supplied peak loads are required for climate-bearing METr export per D9 |
| 5.2 | [Sun-path view](features/phase-08-post-mvp/sun-path-view/README.md) | Requested, PRD drafted, [#1012](https://github.com/ph-composer/ph-composer-skp/issues/1012) | Can ship on SketchUp geolocation alone, before 5.1 |
| 5.3 | [Window performance overlays](features/phase-08-post-mvp/window-performance-overlays/README.md) | Requested, PRD drafted, [#1013](https://github.com/ph-composer/ph-composer-skp/issues/1013) | Needs 5.1 for radiation. A U-w ramp needs nothing and could come earlier |
| 5.4 | Further library kinds and providers | Not drafted | Thermal Bridge Types, Pipe and Duct Types, equipment, climates |
| 5.5 | PV and site | Photovoltaics built, on hold for METr, [#776](https://github.com/ph-composer/ph-composer-skp/issues/776). The site shipped with Phase 4 | Named in the founding brief |
| 2.5 | [Libraries: generic connection seam](features/phase-08-post-mvp/phases/p2-16-connection-provider.md) | Un-deferred by D5-1, 2026-11-02: generic connection seam, merged to main the same day (PR #329); the PH-Elements connector is the first extension | [#328](https://github.com/ph-composer/ph-composer-skp/issues/328); deferred by D2-8 on 2026-10-01 |

## Production-support release prerequisite

Ed accepted the support direction and a six-stage plan on 2026-10-19. A second review the same
day cut the [production-support packet](archive/production-support/README.md) to
five stages, PS-01 to PS-05: failure context in the log, honest lost-reply and silent-runtime
states with checked configuration writes, Help & Diagnostics with a previewed text report,
shipped help with a bug template, and integrated native acceptance. Ed accepted that revision
the same day. Transparency and ease of use govern the user experience.

All five stages merged (#246 to #253) and PS-05's native acceptance passed on 2026-10-20, with
one accepted host deviation (PS-D11); the packet is archived. Phase 3 closing remains the
first internal envelope-model candidate. SketchUp 2023, Windows and certification gates remain
separate. This adds no prerequisite to thermal-bridge development.

The separate [developer-observability packet](archive/developer-observability/README.md), complete and
archived 2026-10-20, delivered DV-01 to DV-04: browser failure evidence, bounded host waits, a development
diagnostic reader and named fault controls. DV-03 reads production PS-01's log.
Production support acceptance does not wait for developer conveniences. Both packets have their
own ledger and can be assigned to separate chats, with shared-file coordination.

## Dependencies

```
0.1 PHX in Pyodide ─┐
0.2 transplant ─────┼─ 1.1 zones ── 1.2 faces ── 1.3 export ══ skeleton
0.3 units ──────────┘                  │
0.4 overlay spike ─────────────────────┘
                                       ├─ 2.1 assemblies ── 2.2 library seam ── 2.4
0.5 window spike ──────────────────────┼─ 2.3 window types ──────────────────┘
                                       ├─ 3.1 spaces
                                       │       └─ 3a1 agent access (planned insertion)
0.6 edge spike ────────────────────────┴─ 3.2 thermal bridges ─┬─ 4.2 ducting
                                                              └─ 4.4 piping
                                          4.1 ventilators ─────── 4.2 ducting
                                          4.3 hot water ───────── 4.4 piping
```

## Phase 1 completion and next scope

P1-A through P1-F are complete and merged to main through PR #3 and PR #6 (2026-09-30); the
packet is archived. The
[execution plan](archive/phase-01-faces-and-zones/PLAN.md) and [final evidence](archive/phase-01-faces-and-zones/evidence/p1-e-export-workflow.md)
record authoring, export tasks, the pinned wheel payload and fresh integrated acceptance.
The normal build safely refuses without authored Assemblies; successful Phase 1 translation uses
an explicit tools-only provider. Phase 2 supplies real Assembly/material authoring and its gates.
SketchUp 2023/Windows host proof and public distribution remain separate. The METr decisions were
made by the [METr export](archive/metr-export/README.md) packet (DM-01 to DM-12), and METr import was
accepted on 2026-12-05.

## Ledger

Post-merge refresh on 2026-09-20: added Phase 1 execution/feature plans, replaced completed
prerequisites and carried B1/B2 conditions into the next phase.

| Date | Event |
| --- | --- |
| 2026-09-18 | Drafted with the proposed order. |
| 2026-09-18 | Review added the foundation and validation/export scopes, explicit Phase 1 placeholder boundary and cross-cutting decision register. |
| 2026-09-18 | Ed confirmed the Phase 3 internal-release and Phase 4 MVP boundaries, the Systems navigation, MVP license boundary, and development repository home. |
| 2026-09-18 | D9 confirmed the EPW monthly-work boundary and the user-supplied peak-load gate for METr climate export. |
| 2026-09-20 | Ed deferred METr exporter development and consumer acceptance until further feature development. Phase 1 closes on canonical HBJSON/report; return milestone unscheduled. |
| 2026-09-20 | P1-B implemented the Zone/Face authoring core, public operations and minimal Overview UI; native save/reopen and Undo/Redo acceptance passed. |
| 2026-09-20 | P1-D D7 built the Overview Zone tree and faces table, the panel Colour-by legend and the Classify palette, on a sixth contribution seam for viewport-state commands. Its host gate is outstanding. |
| 2026-09-20 | P1-C implemented whole-wall adjacency and the two-Zone HBJSON proof. Ed authorized P1-D, which is delivered in slices; D1 and D2 are implemented. |
| 2026-09-30 | Phase 1 merged through PR #3 and PR #6, closing #2; Ed accepted R05 on offline coverage; the packet is archived. |
| 2026-09-30 | Phase 2 planned in detail: a coordinating packet with seventeen stages. Feature packets regrouped into phase directories under `features/`. Ed answered Phase 2 decisions D2-1 to D2-10. No implementation authorized. |
| 2026-10-01 | Ed revised Phase 2 decision D2-1: features sit in three layers, definitions below Zones and placed things above. |
| 2026-10-03 | Spaces planned in detail in the Phase 3 coordinating packet: twelve stages, P3a-01 to P3a-12, and twelve decisions for Ed. Thermal bridges not planned. No implementation authorized. |
| 2026-10-03 | Thermal bridges planned in detail in the same packet: nine stages, P3b-01 to P3b-09, and twenty-one decisions plus the PRD's interview questions for Ed. No implementation authorized. |
| 2026-10-03 | Phase 3 split into two sub-phase packets, `phase-03a-spaces/` and `phase-03b-thermal-bridges/`, with ids restarted per sub-phase (P3a-, D3a-; P3b-, D3b-). |
| 2026-10-15 | Spaces re-baselined against `main` at `87bdc62`: findings re-read, two decisions added (D3a-14, D3a-15), foundation stages corrected, screen stages held for a UI and UX discussion. No implementation authorized. |
| 2026-10-15 | Spaces UI and UX settled with Ed: the Zones / Faces tab becomes Zones, with Faces and Spaces as views and loads and equipment views to follow; Spaces stages P3a-06 to P3a-08 restructured. No implementation authorized. |
| 2026-10-15 | Spaces decisions D3a-1 to D3a-18 all answered and the interview record confirmed; the packet waits for its phase issue and Ed's go on P3a-01. |
| 2026-10-15 | Spaces phase issue [#133](https://github.com/ph-composer/ph-composer-skp/issues/133) created; the packet waits for Ed's go on P3a-01. |
| 2026-10-15 | Ed authorized the Spaces packet, one stage per pull request; P3a-01 merged through PR #135. |
| 2026-10-16 | Spaces P3a-01 to P3a-11 merged through PR #167; P3a-12's integrated host run ran on 26.1.188. Ed answered the four closure calls the same day; D3a-19 and D3a-20 merged (#173, #172) and the acceptance rerun passed S01 to S11 (#186); closure waits on #179. |
| 2026-10-16 | #179 fixed through #187 and rechecked on the host: A09 passes; UXR-PAINT's narrow clause fails on #188 (the selection bar crowds the table: Solve under the footer at 420 px, header covered at 360 x 520). Phase 3a closure is Ed's call on #188. |
| 2026-10-17 | #188 fixed through #190 and rechecked on the host: A09, UXR-SOLVE and UXR-PAINT pass. No acceptance case blocks Phase 3a closure; closing is Ed's call (ZO-O7 fails on #181 as a follow-up). |
| 2026-10-17 | Ed closed Phase 3a (Spaces); its packet is archived as `phase-03a-spaces`. Phase 3 stays open for 3b, thermal bridges. |
| 2026-10-22 | Thermal bridges P3b-01 merged to main through PR #302 after its T01 host gate; P3b-02 waits for Ed's go. |
| 2026-10-21 | Thermal bridges phase issue [#301](https://github.com/ph-composer/ph-composer-skp/issues/301) created after the re-baseline and the D3b-22, D3b-23 answers; waits on Ed's go for P3b-01. |
| 2026-10-21 | Thermal bridges re-baselined against `main` at `420c783a`: findings re-read (F27 to F36 added), CONTRACTS answered from code where it could be, stages corrected, D3b-22 and D3b-23 added for Ed. No implementation authorized. |
| 2026-10-21 | Phase 4 packets re-baselined against `main` at `420c783a`: stale foundation and remote blockers removed, each PRD opens with what `main` supplies, piping and ducting dependencies named per Phase 3b stage, METr acceptance moved to metr-export. No implementation authorized. |
| 2026-10-21 | Equipment shared shape interviewed: Q1 to Q12 answered as recommended; fans and appliances traced through PHX. Families not interviewed; no implementation authorized. |
| 2026-10-21 | Equipment Ventilators interviewed: V1 to V6 answered as recommended. Families 2 to 7 not interviewed; no implementation authorized. |
| 2026-10-21 | Equipment hot water interviewed: H1 to H7, as recommended except H3. Families 3 to 7 not interviewed; no implementation authorized. |
| 2026-10-21 | Phase 4 planned in detail in its coordinating packet: fifteen stages, twelve decisions for Ed, register M01 to M15 with a reference model. P4-08 to P4-14 are gate stubs. No decision answered, no stage authorized. |
| 2026-10-21 | Ed answered D4-01 to D4-12, all as recommended. Phase 4 waits on its issue and the go on P4-01. |
| 2026-10-26 | Thermal bridges P3b-01 to P3b-09 merged (PRs #302, #308 to #315), T01 to T09 pass; the packet is archived as `phase-03b-thermal-bridges`, with geometry-contribution-contracts. Both Phase 3 sub-phases are complete, so Phase 3 closes. |
| 2026-11-15 | Phase 4 Mechanical tab wireframes reviewed with Ed: D4-13 to D4-20 answered (a Mechanical tab with subtabs by system, heat pumps as four tables with one blended export by the Phius estimator's method, hot water as Systems, Heaters and Tanks). Heat pumps now need Climate first; Phase 4's bindings and stages P4-05 to P4-11 owe re-planning. |
| 2026-11-15 | Ed re-ordered the later phases and their folders: Climate promoted to `phase-04-climate`, `phase-05-shading` reserved as a placeholder, Programs to `phase-06-program` (was 4a), Mechanical to `phase-07-mechanical` (was 4), Post-MVP to `phase-08-post-mvp` (was 5). Ids keep their prefixes. Climate tab wireframes drawn the same day, not reviewed. |
| 2026-11-18 | Climate (Phase 4) P4c-01 to P4c-12 merged (PRs #512 to #523), the review fixes in PR #524 (`73ef7ba9`); the packet is archived at `archive/phase-04-climate/` with host acceptance open for Ed's verification pass (CM06 to CM12) and CM04 to CM12 reading `needs_recheck`. Not released. |
| 2026-11-19 | Phase 5 Shading scoped: tag Faces and Groups, export as honeybee orphaned Shades, no solver. Packet written with stages P5s-01 to P5s-07; none authorized. |
| 2026-11-19 | Ed authorized every Shading stage. P5s-01 to P5s-06 merged (PRs #527 to #532); P5s-07 implemented. Host acceptance SD01 to SD07 owed to one batched pass, then Ed's check of the WUFI-Passive and METr files. Not released. |
| 2026-11-20 | Shading (Phase 5) P5s-01 to P5s-07 merged (PRs #527 to #533, last `906a102c`); SD01 to SD07 pass on `906a102c`, Ed's check of the WUFI-Passive and METr files included. The packet is archived at `archive/phase-05-shading/`; Ed confirmed D5s-11a and the Window Unit refusal row on 2026-11-20; three follow-ups stay in the master STATUS row. Not released. |
| 2026-11-22 | Programs (Phase 6) P4a-01 to P4a-12 merged (PRs #539 to #552); the batched host sitting of 2026-11-21 (#553) and its fixes in #554 to #557, the last two pinning PHX 1.59.3 and 1.59.4 for PH-Tools/PHX#171 and PH-Tools/PHX#175 (last `e0be139d`); PG01 to PG12 pass on the host, and Ed approved the host UI polish for PG02, PG09, PG11 and PG11b. The packet is archived at `archive/phase-06-program/`; its deferred follow-ups stay in the master STATUS row. Not released. |
| 2026-11-22 | Phase 7 Mechanical reviewed against `main` at `8c710412` after Programs was archived: the packet's stale Phase 3b gates, pins, composition order, Spaces read names, units and export rules corrected; stage P4-08b and register row M16 added for the Building Segment's mechanical settings; decisions D4-21 to D4-27 opened and unanswered. Planning only; nothing authorized. |
| 2026-11-22 | Ed answered Phase 7's D4-21 to D4-27, all as recommended; the packet's CONTRACTS, ACCEPTANCE, PLAN and stage documents are re-bound to them. The feature is `ph_composer.mechanical`, Serves is a payload on the Zone record, and each export stage adds a PHX round trip. Planning only; nothing authorized. |
| 2026-11-23 | Ed authorized implementation of Phase 7 Mechanical, every stage through the pr-loop with merge on green; host cases go to the milestone sittings MS1, MS2 and MS3. P4-01 (contracts, lint and the Pyodide seam) in review. |
| 2026-11-25 | Phase 7 Mechanical: P4-01 to P4-14f merged (#564 to #588); P4-15's offline part (acceptance and handoff) in review. Every host case is owed to the MS1, MS2 and MS3 sittings, so the phase and the MVP boundary are not closed. |
| 2026-11-28 | Phase 7 Mechanical: P4-15 (#591) and the closeout (#607) merged; the final host sitting, 2026-11-27 to 2026-11-28, passed every M case, `M15` included, with `S10` blocked on its fixture ([phase-07-final](native-acceptance/evidence/phase-07-final.md)). The archive PR is owed, so the phase and the MVP boundary are not yet closed. |
| 2026-11-28 | Phase 7 Mechanical complete and archived at `archive/phase-07-mechanical/` after #608 merged (`0707beca`). Ed's decisions of 2026-11-28: `T04` and `T08` count once, `M08`'s copy checked in Excel, `M13e`'s pick reach a note (follow-up 57), the `ZO-O7` crash non-blocking as #609, `S10` blocked on its fixture (follow-up 56), and follow-up 71 not blocking. The MVP boundary D1 set is reached within the packet's completion boundary; open follow-ups stay in the P4-15 evidence. Not released. |
| 2026-12-05 | METr export complete and archived as `metr-export`: S2 to S6 merged (#668 to #673), S7 host cases and METr consumer import pass on `851e875b`. Phase 1 row A15 closed; DM-11 (g) decided by Ed (an HBJSON-only export leaves the METr file as is). |
