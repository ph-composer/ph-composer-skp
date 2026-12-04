# Model true north in HBJSON

December 3, 2026. SketchUp 26.1.188 on macOS. [Issue #629](https://github.com/ph-composer/ph-composer-skp/issues/629).

The legacy SKP was authored and saved with build `41e47c235eb2` from
`9a7079fd7fc9`. It has an offset rectangular Zone, one two-element Window Unit
on its east Face, one detached Shade, an unmanaged north arrow 25° west of
world +Y, and manually entered monthly climate data. Its SHA-256 stayed
`4fb44e783e2a487f03be99de2eaf2074c14cb4b2e4cd5ec5fabb8e9b485c5232`.

The installed candidate was build `3e0a2f2d7a6b` from clean source
`862ee02c547c025389357161052f323aaca4daec`. All 889 package entries matched
RBZ SHA-256 `0838c4c1210007faf4344ec53c1bb05d26be4b05f36ef7e9092930dc13d9f4c6`.
The candidate opened a disposable copy of the legacy SKP in a fresh process.
The native export workflow completed for the old build, candidate at the
implicit 0° default, and candidate at +25°. Each run wrote one HBJSON and one
Export report. The driver supplied the destination and verified the reported
artifact sizes and SHA-256 hashes.

| Check | Observation |
| --- | --- |
| Legacy default | The opened SKP had no true-north dictionary. Reading 0° still left that dictionary absent. Candidate and legacy HBJSON matched after sorting Honeybee energy catalogs and masking generated Honeybee-PH default UUID fields. |
| Installed panel | At viewport widths 650, 560 and 360 px the angle, Save and Cancel controls fit in the panel. Entering 181° disabled Save. Saving 25° reported 25° in the Site summary. |
| Undo and reopen | One Undo returned 0° and one Redo returned 25°. Saving and reopening in a separate SketchUp process returned 25°. The SKP axes, Zone and Shade geometry, unmanaged arrow, and Window Unit readbacks matched the legacy fixture. |
| Geometric rotation | All six Faces, both Apertures and the detached Shade matched a single −25° rotation about the world origin to within `1e-9 m` per vertex. East Face, Apertures and Shade normals read from HBJSON all moved from 90° to 115° azimuth. |
| Climate payload | Legacy, default and rotated exports retained the same Site inputs and directional monthly radiation, after masking generated default UUID fields. |
| Mechanical conformance | Synthetic cases M13d and M14d each exported at 0°, +25° and −25°. The complete DHW and Ventilation system payloads in their respective two Rooms matched across all three exports. M13d retained 19 recirculation hours at 54.090909 °C. The original fixture hashes matched before and after the runs. |

The independent review reproduced an export refusal from a hot water digest
mismatch when mechanical systems were rotated with the envelope. It also
reproduced a recirculation schedule falling from 18 h to 17 h through
floating-point truncation in the pinned stack. The regression tests use the
same 18 h vector at both angle signs. The corrected exporter orients the
envelope geometry before it attaches the hot water and ventilation systems.
Piping and ducting use their authored drawing coordinates.

The sign check also used the pinned Honeybee Core 1.64.65 to rotate and reload
a Room with an east Aperture and an offset detached Shade. Its model and
Face transforms give the geometry result used above.
[Honeybee Model implementation](https://www.ladybug.tools/honeybee-core/docs/_modules/honeybee/model.html)
· [Honeybee Face implementation](https://www.ladybug.tools/honeybee-core/docs/_modules/honeybee/face.html)
