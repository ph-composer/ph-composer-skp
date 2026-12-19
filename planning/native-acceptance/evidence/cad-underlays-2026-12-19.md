# CAD underlays in SketchUp 2026

On 2026-12-19, Codex tested the normal package on the unmerged branch
`codex/798-cad-underlays` at `9877bb9371ac`, build `c64330289df1`, in SketchUp
26.1.188 on macOS 26.7.1 with Ruby 3.2.2. These checks cover the
[CAD underlay cases](../../archive/cad-underlays/PLAN.md) on that host.
All drawings and models were synthetic. Raw files and traces remain local.

The bridge captured the installed package, active tool, edit path and fixture before
each case. The CU01 and CU02 baselines retained the tool's default controller label,
which names Claude. Codex ran both through the bridge alone. Each case starts with
the session listed in the ledger. Reopen checks and timing comparisons use separate
processes.

## CU01 passed

SketchUp imported a DXF twice and a DWG once. The bridge supplied the file approvals.
Each drawing contained six Edges. The plan and the first upright drawing shared a
9.144 m baseline at Y = 0, Z = 3.2 m. The other upright drawing ran in reverse at
Y = 6.096 m. All six transformed endpoints matched their targets within 1 mm.
Both elevations had local up along +Z and faced opposite directions along Y.

One Undo removed only the last placement, leaving the drawing, lock and tag in place.
One Redo restored all three fits. A fresh SketchUp process reopened the saved SKP
with the same IDs, persistent paths, transforms, tags, locks and geometry.

## CU02 failed the Make Zone timing limit

Each pair started from the same two-Zone model. One copy gained a single locked,
marked Group containing 100,000 Edges. With the panel closed, each process ran 21
extractions, 21 committed edits including deferred work, and 21 Make Zone operations
on successive boxes. Export time combines native collection and the median of 11
calls to the shipped Python translator after warm-up. This measures computation
without the panel, file picker or disk writes.

| Median, three pairs (63 samples per arm) | Plain | Marked | Change |
| --- | ---: | ---: | ---: |
| Committed edit | 0.808 ms | 0.791 ms | −2.1% |
| Make Zone | 12.370 ms | 14.248 ms | +15.2% |
| Collection and translation | 77.632 ms | 75.615 ms | −2.6% |

Make Zone exceeded the 10% limit in this series. In three further pairs using
the [five-call benchmark](../../../tools/hostkit/INTERACTION_PERFORMANCE.md#underlays),
the median of the Make Zone medians was 7.9 ms plain and 6.9 ms marked. The shorter
workload adds fewer Zones and showed no slowdown.

The six native extractions matched byte for byte. Each translation produced 34
publishable objects with none unavailable. HBJSON matched after normalizing generated
UUIDs and ordering resources by identifier. Raw files differed. With UUIDs fixed,
only schedule order differed, including between two translations of the plain model.
No underlay geometry or records appeared in the export.

To check whether drawing creation explained the difference, a second series used
saved copies of both models. Four fresh pairs alternated the launch order. These
runs used the same 21-operation workload and included garbage collection. All eight
extractions matched the original data and all eight normalized exports agreed.

| Median after reopening (84 samples per arm) | Plain | Marked | Change |
| --- | ---: | ---: | ---: |
| Committed edit | 0.8855 ms | 0.8705 ms | −1.7% |
| Make Zone | 12.8705 ms | 14.2725 ms | +10.9% |
| Collection and translation | 79.104 ms | 78.921 ms | −0.2% |

Across each set of 21 Make Zone operations, Ruby recorded 19–25 ms in garbage
collection without the drawing and 36–39 ms with it. The figures include this time.
They do not establish what caused the increase.

A separate diagnostic used one box and one Undo per trial, with 15 trials in
each of two pairs. Each Make Zone created the first Building Version. The two
original Zones remained at the root, as expected for an
[unversioned model](../../../docs/AGENT_GUIDE.md). Undo restored the original
state. Process medians varied from 7.66 to 16.27 ms plain and 6.57 to 7.32 ms
marked. This test only exercises first creation.

A separate Ruby trace detected a deliberate enumeration of the marked Group's
Entities. It recorded no native method calls on that collection during Make Zone
or export collection. This narrows the investigation without explaining the
timing difference. Across the 84 reopened calls per condition, garbage collection
accounted for 91 ms out of 1,124.762 ms plain and 151 ms out of 1,200.001 ms marked.
The 60 ms increase coincided with about 80% of the 75.239 ms difference in total time.

On 2026-12-19 Ed separated CU02 from the merge decision for #798.
[#912](https://github.com/ph-composer/ph-composer-skp/issues/912) retains the individual
measurements and the investigation plan. The failed ledger entry stands.

## CU03 through CU06 passed

Each case used real SketchUp controls and an independent model readback. The bridge
prepared the camera and opened the Underlays dialog. All viewport picks, Rectangle
clicks, file choices, field edits and dialog actions used native controls. Minimizing
and restoring the model window recovered mouse input when macOS could show the
viewport but would not route a click. No tool callbacks were simulated.

| Case | Action | Observed result |
| --- | --- | --- |
| CU03 | Open the DXF in the native picker. Pick its baseline and type the placement. | Frame locked at 1 to 1 on its own tag in CAD Underlays. Its endpoints were (0, 10, 3.2) and (9.144, 10, 3.2) m. |
| CU04 | Open the DWG and match two points to those plan endpoints. | Front shared the exact baseline. The panel said it faced south. Looking north from outside, the L stood upright at lower left with its foot to the right. |
| CU05 | Trace the floor with Rectangle at the Model root. Undo, open the Building Group and repeat. | Each trace snapped to the same four corners at 3.2 m and made a 55.741824 m² Face. Closing the Group confirmed the second Face was inside it. No Face remained at the root. |
| CU06 | Pick grid lines A and B on the west and east edges. Check, use Place again to move 24 mm east, then check and Locate each line. | Both offsets started at zero. Place again marked the check stale. Both lines then read “Off by 24 mm”. Each close-up showed the solid grid west of the dashed drawing edge. Done cleared the overlay. |

CU04 through CU06 each opened a fresh copy of the plan saved in CU03. The CU05
probe initially applied the edit transform twice. Reading the vertices directly
during editing and applying the Group transform once after closing it gave the
same coordinates. For CU06 the grid stayed at X = 0 and 9.144 m. Locate highlighted
the corresponding drawing edges at X = 0.024 and 9.168 m.

## Host closeout

The original package stayed installed throughout the run. All 1,043 installed entries
matched the original RBZ at both checks, with no extras. Its SHA-256 was
`f61cc5198c1d3d863ff98ea57cc269e1f86bce667a9a97f1ffdea17295cbdef3`.
A fresh SketchUp 26.1.188 process (PID 66096) loaded the extension and Underlays
on build `c64330289df1`, commit `9877bb9371ac`. The API reported one session
for the unmodified blank fixture. SketchUp quit cleanly.
