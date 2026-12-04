# Planning Status

DATE: 2026-10-21
STATUS: Active index of tracked planning work.
AUTHOR: Ed May, BLDGTYP

Master index. Every active item gets a row; archived items move to
`archive/README.md`.

The order the work is planned in is in [ROADMAP.md](ROADMAP.md).

Phase 0, its four completed investigations, Phase 1, Phase 2, Phase 3a (Spaces), Phase 3b (thermal bridges), Phase 4 (Climate, whose host gate stays an active row below), Phase 5 (Shading, whose open items stay an active row below), Phase 6 (Programs, whose deferred follow-ups stay an active row below), Phase 7 (Mechanical, whose open follow-ups stay an active row below), the Ruby readability
program, production support, developer observability and agent workflow completeness are in [the archive](archive/README.md).
Feature packets are grouped in phase directories under `features/`; the Phase column below is
the roadmap phase as re-ordered on 2026-11-15 (ids keep their older prefixes), `cross` spans phases, `none` is unscheduled and `n/a` is not a feature packet.
The remote exists. Historical `none (no remote)` issue cells below mean no issue was recorded;
reconcile them at each packet's intake rather than treating the old reason as a current blocker.

## Active work

| Phase | Item | Kind | State | Issue | Pointer |
| ----- | ---- | ---- | ----- | ----- | ------- |
| none | GitHub open-issue sweep, November 2026 | workflow | Code complete 2026-11-11: 19 PRs merged (the #493 Scale and Rotate guard added PR #494 and PR #495, Rotate host-checked 2026-11-12), #438 closed as host behavior; host pass run 2026-11-11; 2026-11-12: #491 merged (PR #496), LH1 passed, #455 fixed by PR #498 (merged); #492 closed, every row pass; #490 (PR #499) and #497 (PR #500) merged; every sweep issue closed | [#492](https://github.com/ph-composer/ph-composer-skp/issues/492) (host pass, closed) | [github-issue-sweep-2026-11](features/unscheduled/github-issue-sweep-2026-11.md) |
| none | GitHub organization and SketchUp repository migration | workflow | Implemented and native-verified 2026-10-25; merge tracked in PR #306 | [#305](https://github.com/ph-composer/ph-composer-skp/issues/305) | [migration plan](features/unscheduled/github-organization-migration.md) |
| 6 | Programs: ProgramTypes, loads and schedules on Zones (the Zone loads packet) | feature | Complete 2026-11-22 and archived: P4a-01 to P4a-12 merged to main (PRs [#539](https://github.com/ph-composer/ph-composer-skp/pull/539) to [#552](https://github.com/ph-composer/ph-composer-skp/pull/552)); the host sitting of 2026-11-21 ([#553](https://github.com/ph-composer/ph-composer-skp/pull/553)) and its fixes, [#554](https://github.com/ph-composer/ph-composer-skp/pull/554) (PG09), [#555](https://github.com/ph-composer/ph-composer-skp/pull/555) (eleven visual defects), [#556](https://github.com/ph-composer/ph-composer-skp/pull/556) (PHX 1.59.3, PH-Tools/PHX#171) and [#557](https://github.com/ph-composer/ph-composer-skp/pull/557) (PHX 1.59.4, PH-Tools/PHX#175), last `e0be139d`; PG01 to PG12 pass on the host; Ed approved the host UI polish for PG02, PG09, PG11 and PG11b on 2026-11-22; not released. Deferred follow-ups, each its own authorization: the F4a-13 honeybee-ph and PHX fix, the METr attached-zone reduction factor and the rest in its STATUS. Includes Building Segments and absorbs Phase 4 appliances (Q4a-03) | [#538](https://github.com/ph-composer/ph-composer-skp/issues/538) | [archive/phase-06-program/](archive/phase-06-program/README.md); final state in its [host sitting](archive/phase-06-program/STATUS.md#host-sitting), deferred items in its [follow-ups](archive/phase-06-program/STATUS.md#follow-ups) |
| 7 | Mechanical: equipment (six families), Building Segment mechanical settings, hot water piping and ERV ducting | phase | Complete 2026-11-28 and archived: P4-01 to P4-15 merged to main (PRs [#564](https://github.com/ph-composer/ph-composer-skp/pull/564) to [#591](https://github.com/ph-composer/ph-composer-skp/pull/591); P4-12 superseded by Phase 6's Equipment Sets), then [#592](https://github.com/ph-composer/ph-composer-skp/pull/592), the line-group create fix [#600](https://github.com/ph-composer/ph-composer-skp/pull/600) and the hold fixes and closeout [#604](https://github.com/ph-composer/ph-composer-skp/pull/604) to [#607](https://github.com/ph-composer/ph-composer-skp/pull/607) (last code `e6f664df`); host sittings recorded in #595 to #597, #599, #601, #602 (hold 2 review #603) and [#608](https://github.com/ph-composer/ph-composer-skp/pull/608) (`0707beca`): every applicable M case Pass at the final sitting of 2026-11-27 to 2026-11-28, `PG03` and `T05` pass, `S10` blocked on its fixture; Ed's decisions of 2026-11-28 recorded (count-once for `T04` and `T08`, `M08`'s copy checked in Excel, follow-up 71 not blocking); follow-ups 17 to 20 and 22 to 71 in the archive. Follow-up 55 completed the [`ZO-O7` isolation](native-acceptance/evidence/shared-placement-isolation-2026-12-03.md) on 2026-12-03; not released | [#562](https://github.com/ph-composer/ph-composer-skp/issues/562) | [archive/phase-07-mechanical/](archive/phase-07-mechanical/README.md); [closure](archive/phase-07-mechanical/STATUS.md#closure-2026-11-28) and [follow-ups](archive/phase-07-mechanical/evidence/p4-15-acceptance.md#follow-ups) |
| 8 | Libraries: generic connection seam (P2-16, roadmap 2.5) | feature | Merged to main 2026-11-02 ([PR #329](https://github.com/ph-composer/ph-composer-skp/pull/329), `5df489e5`); un-deferred by D5-1; host gate passed 2026-11-03 (case LH1 run 2, all sixteen assertions; [evidence](native-acceptance/evidence/lh1-hosted-library-2026-11-03-run2.md)) | [#328](https://github.com/ph-composer/ph-composer-skp/issues/328) | [p2-16](features/phase-08-post-mvp/phases/p2-16-connection-provider.md) |
| none | Libraries view: rows a load left out | feature | Implemented on branch `feature/library-skipped-rows`; host case pending, runs with PH-Elements #137 stage 5 | [#379](https://github.com/ph-composer/ph-composer-skp/issues/379) | [library-skipped-rows](features/unscheduled/library-skipped-rows.md) |
| 4 | Climate: Ed's verification pass and rechecks | host gate | Complete 2026-11-18 and archived: P4c-01 to P4c-12 merged to main (PRs #512 to #523), the review fixes in PR #524 (merged 2026-11-19 UTC as `73ef7ba9`); host acceptance not complete: CM06 to CM12 wait on Ed's verification pass, CM04 to CM12 read `needs_recheck` (Ed decides what is rerun), SketchUp's Add Location not run; not released | [#511](https://github.com/ph-composer/ph-composer-skp/issues/511) | [archive/phase-04-climate/](archive/phase-04-climate/README.md); open items in its [closure](archive/phase-04-climate/STATUS.md#closure-2026-11-18) |
| 5 | Shading: three follow-ups | follow-ups | Complete 2026-11-20 and archived: P5s-01 to P5s-07 merged to main (PRs #527 to #533, last `906a102c`); SD01 to SD07 pass on `906a102c`; not released. Ed confirmed the two conductor extensions (D5s-11a and the Window Unit refusal row) on 2026-11-20. The three host-pass follow-ups are fixed by [#536](https://github.com/ph-composer/ph-composer-skp/pull/536): the Colour-by rebuild plus refresh at 5,000 Shading Faces is now about 190 ms at the median (163 + 27), under the 200 ms target there, though 6 of 21 measured pairs exceed 200 ms (worst about 224 ms); a display-units change repaints the legend at once; the Classify tool says a Face outside its Zone's envelope is not part of it. Checked on the host on `63730e18` under background control and on `e25886b6` under a full-screen hold (panel units toggle, Reset display preferences, Classify tooltips) ([evidence](archive/phase-05-shading/evidence/followups-colour-by-timing.md)) | [#526](https://github.com/ph-composer/ph-composer-skp/issues/526) | [archive/phase-05-shading/](archive/phase-05-shading/README.md); open items in its [closure](archive/phase-05-shading/STATUS.md#closure-2026-11-20) |
| 8 | Sun-path view | feature, post-MVP | Requested, PRD drafted | none (no remote) | [features/phase-08-post-mvp/sun-path-view/](features/phase-08-post-mvp/sun-path-view/README.md) |
| 8 | Window performance overlays | feature, post-MVP | Requested, PRD drafted | none (no remote) | [features/phase-08-post-mvp/window-performance-overlays/](features/phase-08-post-mvp/window-performance-overlays/README.md) |
| cross | Validation and export | feature | In progress; Phase 1 HBJSON/report scope merged to main; later feature scope remains | none (local planning draft) | [features/cross-phase/validation-and-export/](features/cross-phase/validation-and-export/README.md); [evidence](archive/phase-01-faces-and-zones/evidence/p1-e-export-workflow.md); authored Assemblies required in normal composition |
| cross | Units: SI and IP display | feature | In progress; shared infrastructure and Assembly/Window follow-ups merged | none (local planning draft) | [features/cross-phase/units/](features/cross-phase/units/README.md); audited 2026-10-07; Ruby volume/airflow groundwork merged through PR #84; Spaces integration/layout/performance and later feature quantities remain; U1-F1 repaint fix (F1, F2) merged to main 2026-10-21 (PR #289) for [#154](https://github.com/ph-composer/ph-composer-skp/issues/154), 161 ms with every row open against a 200 ms target; host 169 ms Zones open and 311 ms every row open, accepted by Ed and #154 closed 2026-11-12 |
| none | Full panel refresh cost on larger Models | bug follow-up | Merged in [PR #654](https://github.com/ph-composer/ph-composer-skp/pull/654) and archived. The 167-Zone current-state script fell from 1,877,239 to 249 bytes and the formal timing guardrails passed. | [#638](https://github.com/ph-composer/ph-composer-skp/issues/638) | [Full panel refresh cost](archive/panel-refresh-inventory-cost.md) |
| none | Chromium repaint time in dense Zones views | bug follow-up | Merged in [PR #653](https://github.com/ph-composer/ph-composer-skp/pull/653). Native median Face-selection feedback on 167 Zones fell from 300.8 to 148.6 ms with zero whole-inventory reads. | [#639](https://github.com/ph-composer/ph-composer-skp/issues/639) | [Matched native evidence](native-acceptance/evidence/geometry-viewport-repaint-2026-12-03.md) |
| none | Panel command refresh after view, setup and edit | bug follow-up | Merged in [PR #655](https://github.com/ph-composer/ph-composer-skp/pull/655). On SketchUp 26.1.188, dense Face selection feedback fell from 899.6 to 275.4 ms. Stale, retained and missed-publication recovery passed. | [#644](https://github.com/ph-composer/ph-composer-skp/issues/644) | [Matched native evidence](native-acceptance/evidence/panel-command-publication-2026-12-03.md) |
| none | Model true north in HBJSON | feature | Merged in [PR #656](https://github.com/ph-composer/ph-composer-skp/pull/656). Legacy default, panel edit, Undo and Redo, fresh reopen, HBJSON geometry and mechanical conformance passed on SketchUp 26.1.188. | [#629](https://github.com/ph-composer/ph-composer-skp/issues/629) | [Native true-north evidence](native-acceptance/evidence/model-true-north-2026-12-03.md) |
| none | Heat pump assignment finding cost | bug follow-up | Implementation and review in [PR #658](https://github.com/ph-composer/ph-composer-skp/pull/658). The 1,000-unit helper median fell from 259.2 to 1.9 ms. Complete Blended and preflight responses matched on 167 Zones in SketchUp. | [#618](https://github.com/ph-composer/ph-composer-skp/issues/618) | [Native and isolated checks](native-acceptance/evidence/heat-pump-assignment-findings-2026-12-04.md) |
| none | Face and Assembly exposure findings | authoring follow-up | Preflight names the Face boundary and Assembly Builder film choice, with guidance for grade splits and reciprocal Surface pairs. SketchUp verified the warning and blocking paths on matched fixtures. | [#630](https://github.com/ph-composer/ph-composer-skp/issues/630) | [Native findings](native-acceptance/evidence/assembly-exposure-findings-2026-12-04.md) |
| none | Shared Zone placement crash isolation | investigation | Completed on SketchUp 26.1.188. All 30 double-clicks and 10 Edit Component entries succeeded across five conditions. The Phase 7 crash cause remains unknown. | [#609](https://github.com/ph-composer/ph-composer-skp/issues/609) | [Native isolation evidence](native-acceptance/evidence/shared-placement-isolation-2026-12-03.md) |
| none | Make Zone entry points | feature | Requested; toolbar button and Classify-tool inline offer, carried from zones-and-adjacency | none (local planning draft) | [features/unscheduled/zones-entry-points/](features/unscheduled/zones-entry-points/README.md) |
| none | ph-composer-standards repository: one home for starter and standards library files | workflow | Scoped 2026-11-15: PRD and stages S1 to S4; S3 waits on Phase 4a P4a-07; repository needs Ed's go | none (local planning draft) | [features/unscheduled/ph-composer-standards/](features/unscheduled/ph-composer-standards/README.md) |
| none | Brand and public documentation: mark, palette, type, in-app re-skin, landing site and docs | workflow | In progress 2026-11-30: Track 1 authorized under [#613](https://github.com/ph-composer/ph-composer-skp/issues/613); `BR-01` pushed (`ph-composer/brand@f8744ea`), `BR-03` ([PR #614](https://github.com/ph-composer/ph-composer-skp/pull/614), `605ef7d4`) and `BR-02` ([PR #615](https://github.com/ph-composer/ph-composer-skp/pull/615), `a4e46878`) merged to main; macOS SketchUp `26.1.188` host sitting passed 2026-11-29 ([evidence](native-acceptance/evidence/brand-track1-2026-11-29.md)); `BR-04` awaits Claude Design artifact sync; Track 2 complete 2026-11-30 (`BR-05`/`BR-06` live at `https://ph-composer.com` from `ph-composer/ph-composer.github.io@5dfc4f8`, `BR-07` links pushed to `PH-Tools.github.io@d7e0ef5` and `ph-docs@bcf0f39`); Track 3 deferred | [#613](https://github.com/ph-composer/ph-composer-skp/issues/613) | [features/unscheduled/brand-and-docs/](features/unscheduled/brand-and-docs/README.md) |
| none | Zones outside every Building Segment exported as shading | feature | Requested; brief only (2026-11-15); SH-3 and SH-4 closed by Phase 5 (2026-11-19) | none (local planning draft) | [features/unscheduled/zone-shading.md](features/unscheduled/zone-shading.md) |
| none | METr export | feature | Deferred; return milestone unscheduled | none (local planning draft) | [features/unscheduled/metr-export/](features/unscheduled/metr-export/README.md); Phase 1 row A15; Ed deferred until further feature development on 2026-09-20 |
| none | SketchUp 2023 floor verification | feature, host gate | Requested | none (local planning draft) | [features/unscheduled/sketchup-2023-floor/](features/unscheduled/sketchup-2023-floor/README.md); no 2023 host run yet |
| none | Windows support verification | feature, host gate | Requested | none (local planning draft) | [features/unscheduled/windows-support/](features/unscheduled/windows-support/README.md); first release candidate is macOS-only |
| none | Legend hover-to-highlight | feature | Requested | none (local planning draft) | [features/unscheduled/legend-hover-highlight/](features/unscheduled/legend-hover-highlight/README.md); fourth Q18 legend affordance, deferred from Phase 1 D7 on cost |
| none | Panel keyboard focus and announcements | feature | Requested; seven items carried from the UI and UX refinement on 2026-10-03 | none (local planning draft) | [features/unscheduled/panel-keyboard-focus/](features/unscheduled/panel-keyboard-focus/README.md) |
| n/a | GitHub issue delivery queue | workflow | Complete; all eleven issues closed, review and CI passed, branches cleaned; no manual steps | [receipt](archive/github-issue-sweep.md) | [archive/github-issue-sweep.md](archive/github-issue-sweep.md) |
| n/a | A copied Zone cannot be edited and the refusal locks Zones / Faces | bug | Complete 2026-10-12 on `fix/copied-zone-edit-refusal`, archived; merges with PR #97 after review and CI | [PR #97](https://github.com/ph-composer/ph-composer-skp/pull/97) | [archive/copied-zone-edit-refusal/](archive/copied-zone-edit-refusal/README.md) |
| n/a | Native acceptance tooling | workflow | Implemented; historical evidence indexed, observed-result validation and dependency screening | none (local tooling work) | [native-acceptance/](native-acceptance/README.md); tools and skills remain development-only |
| n/a | UI baseline from the predecessor's six screens | reference | Scoped | none (no remote) | [ui-baseline/](ui-baseline/README.md) |
| n/a | PHX dependency packaging | external follow-up | Deferred; Phase 0 runtime route proved | [PH-Tools/PHX#157](https://github.com/PH-Tools/PHX/issues/157) | [B1 disposition](archive/phase-00-foundation/evidence/spike-phx.md); METr integration deferred; retain pinned-wheel evidence for resumption |
| n/a | Cross-cutting decisions | decision register | D1-D12 confirmed; contributor architecture and external-agent priority recorded | none (no remote) | [DECISIONS.md](DECISIONS.md); [contributor architecture](../context/EXTENSIBILITY.md); [agent interface](../context/AGENT_INTERFACE.md) |

States: `Requested` · `Scoped` · `In progress` · `Blocked` · `In review` ·
`Implemented on branch` · `Merged to main` · `Complete` · `Deferred` ·
`Superseded`


## Recently merged

One shared deep-freeze helper [merged through PR #83](https://github.com/ph-composer/ph-composer-skp/pull/83)
on 2026-10-07 as `7fbd8fd` and is [archived](archive/shared-deep-freeze.md). All ten settings and
registry copy-then-freeze call sites use `DeepCopy.frozen`; both private helpers are removed.
Coverage, bounded review and local/remote `make ci` on Ruby 2.7.2 and 3.2.2 passed. Not released.

UI and UX refinements are [complete and archived](archive/ui-ux-refinements.md#current-native-acceptance).
Implementation merged through PR #79/#80, Design System sync is complete, and all six bounded
current-host cases passed on 2026-10-07; [native evidence](native-acceptance/evidence/ui-ux-refinements-2026-10-07.md).
Release and platform gates remain separate.

Zones / Faces table-first layout merged to main on 2026-10-04 through
[PR #73](https://github.com/ph-composer/ph-composer-skp/pull/73) (merge commit `5ef2d7d`), host-accepted and
[archived](archive/zones-table-first/README.md); the bug it superseded is
[archived](archive/locate-outside-zone-selection.md). Its follow-ups merged the same day: PR #74, PR #75 and PR #76.

Agent-authorized file access merged to main on 2026-10-03 through
[PR #70](https://github.com/ph-composer/ph-composer-skp/pull/70) (merge commit `e0b61f3`), issue
[#36](https://github.com/ph-composer/ph-composer-skp/issues/36) closed, and is
[archived](archive/agent-authorized-file-access/README.md). Agents can now export and add libraries
through locations the user approved; binding an approval to a named connection waits for the
unscheduled agent connection and access-grant packet. That packet also owns the listener's port-squatting
fix; the options are recorded in the archived
[SH-05](archive/security-hardening/phases/sh-05-listener-binding.md).

Phase 2 envelope is [accepted and archived](archive/phase-02-envelope/STATUS.md), issue
[#14](https://github.com/ph-composer/ph-composer-skp/issues/14) closed. [PR #15](https://github.com/ph-composer/ph-composer-skp/pull/15)
merged to main on 2026-10-01 as merge commit `c687a73`. E01–E15/E17 pass with stated provenance; E16 is
Phase 5. The archive records acceptance, not release or platform support. The independent review's
eleven findings were each merged on their own branch by 2026-10-02 and
[archived](archive/phase-02-envelope-review/README.md). Phase 3 remains
the next planned feature scope and requires its own implementation authorization.

Managed Zone options completed on `codex/zone-field-options` on 2026-10-05; offline, review and
current-host acceptance passed, including Ed’s final normal-panel visual confirmation.
[Archived packet](archive/zone-field-options/STATUS.md); [PR #80](https://github.com/ph-composer/ph-composer-skp/pull/80)
merged at `81f5426` after the inline corrections and dual-Ruby GitHub CI passed. The private Design
System reading aid was synchronized to `main@4f51621` on 2026-10-05, with current styles and fifteen
static component renditions; see the [sync receipt](archive/ui-ux-refinements.md#design-system-sync-receipt).
