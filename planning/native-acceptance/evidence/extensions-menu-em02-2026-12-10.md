# Extensions menu cleanup host check (EM-02), 2026-12-10

Code from `main` at `b1b22290`, which carries [PR #734](https://github.com/ph-composer/ph-composer-skp/pull/734)
and [PR #736](https://github.com/ph-composer/ph-composer-skp/pull/736). SketchUp 26.1.188 on macOS 26.7.1,
Ruby 3.2.2, extension 0.2.0a4. `make install` built and installed `dist/ph_composer.rbz`, SHA-256
`099b752f14b7687aae2015b20029e7d46bcebbc282b733d25f0ce98ac562bef4`; `acceptance_run.py installed-build`
read installed commit `b1b222908b79`, matching HEAD, not dirty.

The fixture was a copy of a synthetic 42-Zone model (SHA-256
`3f5195d68279aca90a31634f74d5a7f610abe3b3813b065485ce56aeffc1ebfb`) with one loose Group. A labelled
development eval drew one loose floor Face, and `ph_composer.spaces.create` made a Space from it through
the public API (`committed`). The bridge set each selection; Claude computer use read the native menus
with `app_menu` and the Shortcuts list in the background, with no full-screen hold. No catalog case
covers this check, so it has no ledger row. Raw captures stay in the private host-run folder.

| Check | Result | Observation |
| --- | --- | --- |
| Extension loads | Pass | `PhComposerHost.state` read `loaded: true` with all 12 features; the Ruby Console showed no PH-Composer error. The Setup submenu built, so the `menu.entries` call #736 removed no longer runs. |
| Extensions menu | Pass | Extensions > PH-Composer read: Open PH-Composer, Colour by, Make Zone, Set Face Type, Set Face Boundary, Place Windows, Thermal bridge, Setup, Help and Diagnostics…, Send Feedback…. Ten entries, the target menu. |
| Setup submenu | Pass | Add Library File…, Add Library Folder…, Approve Export Destination…, Approve Library File…, Approve Library Folder…, Agent Access…, Climate Data on This Computer…. `app_menu` lists titles only, so the separators are pinned by `test_the_built_in_extensions_menu_holds_only_what_works_without_a_selection`, not read here. |
| Extensions submenus | Pass | Place Windows: Place Window…, Stop Place. Set Face Boundary: Outdoors, Ground, To neighbour (no New attached zone…). Thermal bridge: Assign by clicking Edges…, Stop assigning Edges by clicking. |
| Zone Group selected | Pass | Edit > "Group (1 in model)" > PH-Composer: Set Name…, Set Building-Segment…, Set Level…, Set Ground depth…, Solve adjacencies for selected Zones, Repair, Place Windows. |
| Face in a Zone selected | Pass | Edit > "Face" > PH-Composer: Set Face Type, Set Face Boundary, Set Face Assembly, Repair, Place Windows. Set Face Boundary there adds New attached zone…. |
| Space Group selected | Pass | Edit > "Group (1 in model)" > PH-Composer: Set Height, Edit Floor Surface, Set Number…, Set Name…, Set Airflows…, Space labels, Set Weighting Factor, Move to Zone. |
| Space Volume selected | Pass | Edit > "Group (1 in model)" > PH-Composer: Set Height, Edit Floor Surface, Delete Volume, Space labels, Set Weighting Factor. |
| Loose Group selected | Pass | Edit > "Solid Group (1 in model)" > PH-Composer: Make Zone, Set as Shading, Place Windows. |
| Shortcuts list | Recorded | Preferences > Shortcuts filtered on PH-Composer lists every Extensions menu item, Setup items under `Extensions/PH-Composer/Setup/`. Right-click items appear only as `Edit/Context Menu Flyout/<selection>/PH-Composer/<item>` rows for the selection present when Preferences opened (here the loose Group: Make Zone, Set as Shading, Place Windows). Zone, Face and Space items were not listed. |

Not exercised: Convert to Window Type…, Create Space from Floor Surface…, Height from solid…, Add New
Volume to Space, Clear Shading and Hot water piping, whose selections this fixture did not hold. Their
placement is pinned offline by the EM-01 tests.

The Edit selection submenu read "Context Menu Flyout" with no PH-Composer items while SketchUp was in
the background; it filled once System Events put SketchUp frontmost. Focus went back afterwards, and
SketchUp quit cleanly through the bridge without saving the fixture. The installed package is the
`main` build above.
