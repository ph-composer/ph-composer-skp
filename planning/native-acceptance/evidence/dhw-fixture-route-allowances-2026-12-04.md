# Preliminary DHW fixture route allowances

December 4, 2026. [Issue #628](https://github.com/ph-composer/ph-composer-skp/issues/628)
and [PR #665](https://github.com/ph-composer/ph-composer-skp/pull/665).

SketchUp 26.1.188, Ruby 3.2.2. The candidate loaded build `11f2d319f6f7`
from `5c101f21048b`. All 889 installed files matched its RBZ, SHA-256
`66f2bad754b386402f4855efae6db0f5973a6c3eb649de9edc416e1682f83247`.
The native check used public operations through the development bridge on a disposable copy of
the synthetic M06 Model. The bridge set up the test geometry and scratch Export destination.

| Check | Observation |
| --- | --- |
| Disconnected Branches | Two Groups contained Branch lines that overlapped for 3 m. The schedule read the full lengths of 3.0 m and 4.5 m independently. Preflight reported two blocking `piping.branch_unconnected` findings. |
| Save and reopen | After removing those test Groups, the guarded System update stored both lengths alongside eight tap points. The full System row matched after reopening the saved SKP in a different SketchUp process. Mechanical preflight gave one nonblocking allowance finding for that System, with a total of 7.5 m. |
| Preliminary export | Export completed. The report gave two routes totaling 7.5 m. Reloading the HBJSON with the pinned honeybee-ph stack gave eight tap points and an empty distribution tree on the served Room. |
| Connected export | With the same allowances still stored, authoring a 2.0 m Trunk with two Branches passed the piping preflight. The report still showed the 7.5 m allowance total. The served Room reloaded with eight tap points, one 2.0 m Trunk and two Branches of 3.0 m and 4.5 m. |
| Clear | A guarded null update removed the allowance field. The catalog read confirmed it was absent and the disposable Model had been saved. |

The browser preview checked mixed unit entry, positive-length validation, clearing and focus return
on Save, Cancel and Escape at 1280, 420 and 360 px. Local `make ci` passed on the candidate.
