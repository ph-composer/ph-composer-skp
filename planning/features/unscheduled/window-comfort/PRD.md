# Window comfort and condensation checks: what it does

DATE: 2026-12-16
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#796](https://github.com/ph-composer/ph-composer-skp/issues/796)

Phius section numbers are the 2024 Certification Guidebook v25.1.0: 1.3.3.3 (pp. 31-32), 1.4.2.6 (p. 51), N-2
(pp. 208-209) and N-3 (pp. 209-210).

## The job

A Phius consultant has placed the Windows. Phius asks for two things of each: the whole-window U-value must be low
enough for its height and climate, and the inside of the glass and of the frame must stay above a required temperature
factor, fRsi (1.3.3.3). Today the consultant types each size into Phius's tool. They want to see which lites fail while
they can still change them, then run only the governing cases in the tool.

A **lite** is one glazed Element of one placed Window. Comfort is judged one lite at a time, with the height measured
from the finished floor to that lite's head (#796). In a stack, the top lite governs.

## What is published, and what is not

| Value | Where it comes from | In PH-Composer |
| --- | --- | --- |
| Comfort limit for a head height up to 10 ft, and at 16 ft and above | N-3 | Calculated |
| Comfort limit between 10 and 16 ft | Not published; only in Phius's tool | Bracketed by the two published limits |
| Interior film, 0.74 hr·ft²·°F/Btu, and indoor 68 °F | N-3 | Constants |
| ASHRAE 99% heating temperature | ASHRAE. The Phius station files do not carry it | The one typed under Climate, **Design temperatures** |
| What fRsi is | N-2 | Calculated |
| Required fRsi for the location | Only in Phius's tool; 1.4.2.6 says to look it up there | **Typed**, one number for the Model |
| The margin the tool adds to a U-value | Not published | Not copied. Close results say to use the tool |
| Critical CRF, CR and TI ratings | Only in Phius's tool | Not calculated |

Station files carry monthly air temperature and dew point, and peak-load temperatures. None of them is the 99%
temperature, so none is ever used in its place. The monthly values are not enough for the required fRsi either: it also
depends on the indoor humidity, which N-2 describes and gives no numbers for.

## Comfort

`U allowed = ΔT / (0.74 × (68 − T99))`, in Btu/hr·ft²·°F, with the head height H in feet.

| Head height | ΔT, °F | Result |
| --- | --- | --- |
| 10 ft or less | `14.7 − 0.742 × H`, at most 13.3 | Pass at or below the U allowed, otherwise Fail |
| Over 10 ft, under 16 ft | 6.0 as the low limit, 7.28 (the value at 10 ft) as the high one | Pass at or below the low limit, Fail above the high one, otherwise **Check in the Phius tool** |
| 16 ft or more | 6.0 | Pass or Fail |

Example: at 10 °F and 8 ft, 0.204 Btu/hr·ft²·°F (1.16 W/m²K).

**The U-value compared** is the lite's own Uw at its real size, without installation losses, which Windows already
calculates. The user can type a **Rated U-value** for a lite in its place, such as a maker's NFRC whole-window value.
The table marks it "Rated".

**Not judged:** a lite more than 30° from upright reads "Check in the Phius tool", because N-3 gives heights only.

### Head height

The first of these that gives an answer, shown in the table with its source:

1. **Typed.** The user entered a head height for the lite.
2. **Space floor.** Take the Floor Segments of the Spaces in the Window's Zone that lie within 1 m of the lite in plan.
   Use the highest one that is no more than 0.3 m above the lite's bottom. If there is none, use the lowest one below
   its head.
3. **Zone floor.** With no Space floor found, apply the same rule to the Zone's Floor Faces. A Floor Face lies at or
   below the finished floor, so the height reads the same or taller and the limit the same or stricter. A Pass stands. A
   Fail becomes "Check in the Phius tool", with the reason "Measured from the Zone's floor. Add a Space or type the
   height."
4. **Neither.** Not checked: "No floor found for this Window."

The 0.3 m covers a door or a low sill modelled below the finished floor. A lite that crosses an upper floor is
measured from the floor at its bottom, the stricter reading, and is marked "Crosses a floor".

### Exemptions

N-3 exempts windows in places that are not regularly occupied, and ADA doors. For windows and other doors over 6 ft high it
accepts heat at the perimeter, within 3 ft of the window, in place of the U-value. The user sets one of these on the lites it covers: **Not regularly
occupied**, **ADA door**, **Perimeter heat**. PH-Composer never sets one itself. Perimeter heat counts only where the head height is over 6 ft; a lower
lite is still judged by its U-value, and the tooltip says why. For Perimeter heat the help says that a
supplementary source adds source energy, to be entered in METr (N-3).

## Condensation

Glass and frame are checked separately, and both must pass (1.3.3.3). U-values here are in Btu/hr·ft²·°F; PH-Composer
converts its own W/m²K values first. A Uf of 0.176 (1.0 W/m²K) gives 0.87.

- **Glass:** `1 − 0.74 × Ug`, always estimated.
- **Frame:** the lowest over the lite's four Frames. A Frame's own **Temperature factor (fRsi)** is used when entered.
  Otherwise it is estimated as `1 − 0.74 × Uf`, the Guidebook's first method (1.4.2.6).
- The formula is N-2's definition of fRsi with N-3's film.
- Pass at or above the required value, otherwise Fail. An estimate within 0.02 of it, on either side, reads "Check in
  the Phius tool". That band is PH-Composer's own.
- With no Uf and no fRsi, or no Ug: Not checked, naming what is missing.
- With no required fRsi: every lite reads Not checked, and the calculated fRsi still shows.

Two more choices on a lite: **Whole-door U-value**, which 1.3.3.3 allows for ADA, egress and fire-rated doors and which
uses the U-value compared for both glass and frame; and **Shown by test**, for a CRF, CR or TI rating compared by hand,
which reads "Shown by test" and is not judged.

## Screen: Windows tab, Phius checks

A fourth sub-tab after Schedule.

1. **Inputs**, one row. **99% heating temperature**, read from Climate, with **Open Climate**. **Required fRsi**, a number,
   with an info icon: "Look this up for the project's location in Phius's Window Comfort & Condensation Risk Assessment
   Tool. It is not in the Guidebook."
2. **Counts**: "94 lites. Comfort: 80 pass, 9 fail, 5 to check. Condensation: not checked; enter the required fRsi."
3. **Table**, one row per lite under its Window, Windows under their Window Type. Columns: Window, Zone, Space, Head
   height, U-value, U allowed, Comfort, Frame fRsi, Glass fRsi, Condensation. Estimates read "0.71 est.". A tooltip gives
   the floor's source and the reason for any result that is not Pass.
4. **Show** filters to All, Fail, To check, Not checked or Exempt. Order is stable; failures are not moved up.
5. **Selected rows** give one bar: **Comfort exemption**, **Condensation by**, **Head height**, **Rated U-value**,
   **Locate**. One change is one Undo step over every selected lite.
6. Header actions: **Export table…** and Colour by.

The page reads the Model when it opens and after a Model change while it is open. It never runs with the tab closed.
Windows on a Zone that belongs to no Building Segment are left out, as export leaves them out.

## Colour by

**Phius comfort** and **Phius condensation**. Each lite is filled on its own: Pass blue, Fail red, To check purple,
Exempt or Shown by test grey, Not checked in the service's amber. The legend counts lites.

## Export

**Export table…** writes a UTF-8 CSV in the display units: the table's columns, the source and reason of each value, the
two inputs, and the line "A check against Phius 2024 Guidebook v25.1.0, N-3 and 1.3.3.3. Submit Phius's own tool." The
HBJSON, the Export report and the Export tab do not change.

## Out of scope

- Reading or copying Phius's tool, its station list or its ratings.
- Surface RH at thermal bridges (N-2), and the edge of the glass.
- The source energy of supplementary perimeter heat.
- Opaque doors (#786), and PHI's comfort and hygiene criteria.
- A finding on the Export tab. These results do not change what export writes.
