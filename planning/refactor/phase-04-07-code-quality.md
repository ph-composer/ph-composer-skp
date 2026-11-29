# Code quality review for Climate, Shading, Programs and Mechanical

DATE: 2026-11-29
STATUS: Implemented on branch
AUTHOR: Ed May, BLDGTYP
ISSUE: none (local refactor receipt)

## Scope and acceptance

Review the current contributions of the four archived phases and their directly affected tests,
including contributions in shared code. Use the current contracts and separate the work by
responsibility. Generated data, vendored assets and historical planning examples are reference
material. Refactor for clarity only. Report confirmed defects or performance issues separately.

Keep operation IDs and signatures, schemas, persisted records, reference resolution, missing-value
semantics, refusal order, findings, transaction boundaries, Undo/Redo, panel output and HBJSON
stable. Use focused checks for each changed responsibility and run `make ci` on the final diff.
The native acceptance boundary depends on whether the diff touches host scheduling, entity
mutation, rendering or another host-sensitive path.

## Review order

| Slice | Responsibilities | Archived contract |
| --- | --- | --- |
| Climate | Site and design conditions, record validation, computer settings, station parsing and selection, panel forms and export | [Phase 4](../archive/phase-04-climate/README.md) |
| Shading | Marks, target eligibility, occurrence inventory, Zone exclusion, menus, Colour-by and export | [Phase 5](../archive/phase-05-shading/README.md) |
| Programs | Segment membership and settings, occupancy and airflows, records, library copies, panel views and export | [Phase 6](../archive/phase-06-program/README.md) |
| Mechanical | Equipment records and assignments, Segment settings, piping, ducting, shared line groups, panel views and export | [Phase 7](../archive/phase-07-mechanical/README.md) |

## Review and verification

Baseline `a4e46878`. The phase receipts identify the delivery commits. Compare each contribution
with current source so later code stays outside the review unless it is an immediate consumer.

The inventory used the phase delivery commits from `d49585a9` through `10259332`, including
Shading's follow-up `e0b89817`. The current-tree inventory covered 408 source files, 208 tests
and 42 development-tool files. The counts include existing modules that received a phase
contribution. Vendored assets, fixtures, generated output and archived prototypes were excluded.
RuboCop's diagnostic ABC, cyclomatic and perceived complexity pass inspected the 280 shipping
Ruby files in that inventory. Its 1,015 flags are inspection leads, with no threshold change.

| Slice | Refactor | Checks for the preserved contract |
| --- | --- | --- |
| Climate | Named results for queued folders, directory listings and station series. Named coordinates and units in the limit check. Named the station picker verdict's display fields and separated reported, default and authored values in Site conformance. | Bounded and incomplete folder scans, readable and unreadable station files, limit signs and outcomes, picker refusal and recovery, Site extraction, report and HBJSON round trip. |
| Shading | Shared named eligibility decisions between selection and writes. Named the geometry finding and parsed mark before preflight or export consumes it. | Mixed batches, all-refused batches, no-op assignments, intact mark metadata handling and unchanged Shades extraction. Geometry resolution and the native write step use the same path and transaction contract. |
| Programs | Named resolved occupancy inputs and read results, used one projected Dwelling assignment for validation and deletion, reused the stale-record guard and made the two Single dwelling transitions share the vacated-Dwelling calculation. | A cross-Segment assignment refuses in the same place. References, metadata reports, staged deletion order, Segment settings, Zone read shape and Program export goldens are preserved. |
| Mechanical | Named the Zone equipment and Segment equipment inputs to the heat pump blend. Named the line-group traversal state, while retaining the contributor return shape. Piping reuses one detached Edge conversion for its live schedule and export. | Blends, missing or excluded equipment, piping and ducting run grouping, reference paths, world transforms, per-placement records, schedule and extraction goldens. |

The source comments now state the remaining rule directly or point to the owning engineering
contract. Retained exceptions include the startup rescue around extension registration and the
honeybee-ph mixed-material check in piping translation. The diff review followed each changed
result through its callers and the outward contracts. It caught a compatibility risk at
`LineGroups::Scan.walk`; the three-element contributor return remains intact. The planning
sweep covers this receipt and the master index. The original phase records and their acceptance
results describe their original builds.

## Separate GitHub issues

- [#617](https://github.com/ph-composer/ph-composer-skp/issues/617) reproduces the optional wind
  field refusal using a synthetic station file.
- [#618](https://github.com/ph-composer/ph-composer-skp/issues/618) records the measured
  quadratic scan in heat pump assignment findings.
- [#619](https://github.com/ph-composer/ph-composer-skp/issues/619) records the measured cost
  of obtaining Ventilator balance data when Ducting Schedule needs only Serves membership.

## Verification

- `make ci` exercises Ruby, JavaScript and Python, fixture and API regeneration, runtime manifests
  and pins, the host kit, type checks, and packaged extension contents. The committed extraction,
  HBJSON conformance, report and API goldens stayed byte-identical. The licensed Climate corpus
  check and the map-source check skipped because their optional inputs were absent.
- Focused Ruby 2.7.2 checks covered station scans and parsing, Shading operations and export,
  Dwelling assignment and Program export, heat pumps, and the line-group schedules and exports.
- Six panel preview checks covered the Climate picker, attached climate, folder setup, values
  editor, Programs table, and Zones / Programs. The packaged Chromium 88 translation smoke
  also passed. The panel retained the existing controls, text, requests and visual states.
- A byte-matched installation of the 881-file RBZ ran in SketchUp 2026.1.188 on Ruby 3.2.2.
  The smoke checked five synthetic station files and a bad header, a panel-closed Shading selection
  and mixed assignment with Undo and Redo, the expected Single dwelling refusal, switching the
  setting off, deleting an emptied Dwelling and restoring its exact Zone references with Undo.
  Fresh Piping and Ducting fixtures returned 12 and 4 runs respectively, with no unreadable
  records and the expected linked systems. SketchUp closed with only the scratch fixture open,
  and the previous installed extension was restored. These are targeted native readbacks;
  the archived acceptance runs continue to document their own builds.
