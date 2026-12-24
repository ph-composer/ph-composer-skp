# PH-Navigator catalog handoff

December 4, 2026. [Issue #624](https://github.com/ph-composer/ph-composer-skp/issues/624).

The source is an in-memory synthetic PH-Navigator schema 11 project. The
current local PH-Navigator Pydantic models at `0fb0b31c` accepted the complete
Project JSON and saved-version envelope. The fixture uses explicit layer
and segment order with the JSON arrays reversed. It contains a stud wall
with repeated timber and a continuous insulation layer, and an unequal
two-column opening with separate head, jamb, sill, and mull Frames.

SketchUp 26.1.188 loaded PH-Composer build `952104c7fd4a` from
`4cc4179cdfdc`. The package check matched all 889 entries. The import via
registered public authoring operations created two Materials, four Frames,
one Glazing, two Psi-Install Types, one Assembly, and one Window Type.

| Check | Observation |
| --- | --- |
| Study the transfer | Both input formats planned the same counts. The report identified the wool's vapor resistance factor, the opening's sill height, the left pane's NFRC value, and other non-transferred fields. |
| Assembly | Respecting PH-Navigator's `order`, the layers are 144 and 64 mm. The stud layer has 40, 360, and 40 mm segments sharing the timber on both sides and insulation with the continuous layer. The original orientation and interior air-barrier designation carried through. |
| Window Type | Stored columns are 0.62 and 0.78 m and the row is 1.4 m. Both original element spans, all eight Frame references, shared Glazing, swing directions, and the implied Fixed operation read back. |
| Install references | The saved 0.031 W/mK default and the explicit 0.056 W/mK sill type resolved to their original perimeter sides. The two mull sides retained the derived shared-edge behavior. |
| Review guards | An unreviewed input and a missing source Glazing were refused before the Model changed. |
| Save, reopen and edit | All local IDs, values, and source metadata matched in a fresh process. The normal Assembly update renamed the Assembly with its local and source IDs intact. |

Verification used an in-memory PH-Navigator document and disposable SKPs.
The procedure it followed is `docs/PH_NAVIGATOR_CATALOG_HANDOFF.md` at `03dc89ec`; the script was removed after
that commit, in favour of [Import from library](../../../docs/PH_NAVIGATOR_IMPORT.md) (#791).
