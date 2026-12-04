# Face and Assembly exposure findings

December 4, 2026. [Issue #630](https://github.com/ph-composer/ph-composer-skp/issues/630).

The synthetic model contains three closed Zones and 19 Faces. A continuous
masonry Assembly covers the Ground and Outdoors patches of one wall split at
grade. A floor and ceiling between two stacked Zones form a reciprocal
Surface pair, with one Attached zone Assembly and the ceiling reversed.
A separate Outdoors wall uses an Attached zone Assembly as an example of an
unintended mismatch.

| Face | Candidate preflight result |
| --- | --- |
| Ground patch with Ground Assembly | No exposure warning. |
| Outdoors patch with the same Ground Assembly | The warning names the Outdoors boundary and Ground film choice and explains when to keep the boundary across grade. |
| Authored Surface Floor with Attached zone Assembly | The warning names the Surface boundary and Attached zone film choice and asks the author to verify the shared Assembly and reversed side. |
| Reversed Surface Ceiling | No hint warning. Face readback confirms the same Assembly and a current reciprocal adjacency. |
| Surface pair with the reversal flag cleared | The two members of the inconsistent pair each retain the blocking pair finding and its reassignment instruction. |
| Exposed wall with Attached zone Assembly | The exposure warning still gives a correction path through the Face boundary or assigned Assembly. |

The inconsistent copy was prepared separately by removing only the reversed
flag from the Ceiling record. Baseline and candidate returned the same Face
classifications, assignments, references, finding codes, ordering, Locate
targets and blocking status. The changed data consisted of the exposure
warning messages. The reads preserved the fixture hashes.

SketchUp 26.1.188, Ruby 3.2.2, macOS 26.7.1. The baseline loaded build
`1b989f3c4789` from `1b53074fe770`. The candidate loaded build
`6fe2947388f6` from `50fe64fdaee6`. All 889 installed files matched
each RBZ. The candidate RBZ SHA-256 was
`dc43f89fc6484390c60b82ab05509168aaf27b656f2137c72e68a9c3b0f6eccc`. Each build opened
fresh copies of the same intact and inconsistent SKPs with the panel closed.
The driver called `ph_composer.zones.faces.all` and
`ph_composer.zones.faces.export_preflight`. These are targeted read checks
for the issue. E05 and E17 include separate gesture and export checks.

The focused suite passed on Ruby 2.7.2 and 3.2.2 with 35 tests and 467
assertions on each. Local `make ci` passed with 3,772 Ruby runs (one skip),
1,289 JavaScript tests, and 531 passing Python tests (one skip).
