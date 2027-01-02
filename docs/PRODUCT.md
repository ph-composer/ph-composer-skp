# Model a building in PH-Composer

Open a SketchUp model of the building. Work through the envelope and Spaces, then save the
SKP and write HBJSON, or HBJSON and a METr or WUFI-Passive file, from the Export tab.

## Set the site and the design temperatures

Open the **Climate** tab, the first tab in the row. The panel still opens on Zones. The cards on
the left show each part's state; at a narrow panel width they become one list above the page.

1. Choose **Site location**, then **Set Location**. Type the latitude, longitude and elevation.
   All three are needed to set the site. The climate zone and the hours from UTC are for export
   and may stay unset; the Export tab names an unset one. **Read from SketchUp Geolocation**
   fills the latitude and longitude when SketchUp reports the Model as geolocated, and otherwise
   says it has no geolocation. It does not fill the
   elevation or the hours from UTC, and it writes nothing back to SketchUp. The outline map beside
   the fields places the site too: drag to pan, scroll or use the zoom buttons, and click to fill
   the latitude and longitude. The map ships with PH-Composer and loads nothing from the internet.
   With a station attached, the map shows it and its 50 mile ring, and Set Location warns before
   a site that would put the station outside the Phius limits; the site can still be set. Set
   Location is one Undo step.
2. In **Site location**, choose **Edit True North** to set the angle before or after entering a location.
   Use degrees from −180° to 180°, measured counterclockwise from the SketchUp world green axis (+Y)
   as seen from above. Enter 25° when the north arrow points 25° west of the green axis. At 0°, the green
   axis points to true north. **Save** creates one Undo step. Export aligns the envelope, windows, Spaces
   and detached shading with geographic north in HBJSON. Piping and ducting keep their drawing coordinates
   to preserve their lengths and calculated schedules. Your SketchUp geometry, drawing axes and geolocation
   stay in place. To match SketchUp's own shadows to the site, choose **Apply to SketchUp…** under
   **SketchUp shadows** once the site is set. The dialog shows SketchUp's current values beside the new
   ones before writing. Applying updates SketchUp's geolocation and shadow north angle in one Undo step
   and restores the previous shadow values on Undo. SketchUp's city, country and elevation stay unchanged.
3. Choose **Design temperatures** and type the ASHRAE 99% heating and 1% cooling dry bulbs, with
   an optional source note. Each field saves when you press Enter or leave it, as its own Undo
   step. Clear a field to unset it. A heating value at or above the cooling value is saved with a
   warning. The design temperatures stay in the Model; export does not wait on them.

4. Choose **Project details**, then **Edit Project Details**, to enter the project's name, the building's
   name, address and year of construction, and the client, owner and designer with their contact details.
   Tick **Owner = Client** when the owner is the client, and enter the designer's license number. All of them
   are optional. **Save** is one Undo step. METr and WUFI-Passive show the designer as the responsible
   person.

   These are people's names and addresses. They are saved in the SketchUp file and leave with every export:
   the HBJSON, and any METr or WUFI-Passive file made from it. The Export report lists which fields were
   written and shows no value, but its file embeds a copy of the HBJSON, so share it as you would the
   HBJSON.

   The project's name goes to METr only: WUFI-Passive has no field for it. With no name entered, METr reads
   Project. PH-Composer never uses the name of your SketchUp file as a project name.

Values follow the IP and SI switch and are stored in SI. The **Phius climate data** card shows
the state of the Model's climate and opens the station picker (see "Choose a Phius station"), and
the **Hourly weather file** card is planned.

## Set up climate data on this computer

PH-Composer includes no climate data. Phius licenses its climate files to you, so they stay on
your computer, and PH-Composer reads them where you keep them. It copies nothing and shares
nothing: your licence covers your own use of the files, and PH-Composer never sends them anywhere.

Open **Climate Data on This Computer** from the Climate tab's page header, or from the Setup view
behind the gear at the right end of the tab row, where its line says how many folders and stations
there are. With no folder set up, the **Phius climate data** card offers **Choose Climate Data
Folder** as well.

1. Choose **Add Folder** and type the dataset name, such as the publisher and the year. It is the name
   the Model, the Export report and the exported files show. The pencil beside it changes it later.
2. Choose **Choose Folder** and pick the folder that holds your Phius station files. Subfolders are
   read too; a station's state is the name of the folder its file sits in.
3. Each folder's row shows where it is, the format found, the number of stations and states, and
   the files it did not read, by kind. A folder that also holds spreadsheets or other files is not
   at fault: those are counted and left alone.

The counts are read each time the dialog opens, so a file you add or change shows up the next time,
with nothing to rescan or import. A folder that cannot be found, because it moved or is on a drive
that is not connected, keeps its row: **Locate** points the setting at its new place, and
**Remove** forgets it. Its stations are left out of the station picker until then. PH-Composer
never removes a folder setting itself, and removing one never changes a Model.

What is kept where: each folder's location and dataset name in a PH-Composer settings file in your
user folder, outside SketchUp's own folders, so every SketchUp version on this computer reads it;
the station files, read when they are needed; and in a Model, only the station you attach, never a
folder location. Climate data folders are available on macOS for now.

## Choose a Phius station

With a climate data folder set up and the site set, choose **Phius climate data**, then **Choose
Station**. The picker shows every station of one dataset on the outline map and in a list, with
each station's distance from the site, its elevation above or below the site, and a Pass or Fail
result. It opens on the dataset of the station already attached, else the one you used last, sorted
by distance, with State on All and the map framed on a 50 mile ring around the site.

- **Dataset** changes the folder, and the picker opens on it next time. **State** narrows the list
  and the map to one state folder, and the search field narrows them by name. **Find Nearest** goes
  back to the opening view with the nearest station selected.
- Click a station on the map or in the list to select it in both. Hover over a station on the map
  for its name, distance, elevation difference and result. In the list, the arrow keys move the
  selection.
- Under the map and the list, the selected station is compared with both limits. **Attach** copies
  its values into the Model, as one Undo step.

A station passes when it is within 50 miles (80 km) of the site and within 400 feet (122 m) of the
site's elevation. Outside either limit it fails. Both limits are Phius's (Certification Guidebook
2024, section 1.4.4.2). A failing station can still be attached, with no extra step: the picker says
before Attach that Phius asks for a custom dataset there unless an exception applies, and the card,
the pane and the Export report then show the climate as outside the Phius limits. PH-Composer
reports the result and does not approve or refuse a station; Phius decides.

With a climate already in the Model, the page header offers **Replace**. The picker then shows the
current and the selected station side by side, with their dataset, distance, elevation difference
and result, and says how many edited values replacing would discard. **Replace** is one Undo step.

## Read an attached climate

With a climate in the Model, **Phius climate data** shows it in full, read from the Model alone:

- The station's name, its dataset and place, and its marks: Pass or Outside Phius limits, Edited,
  Incomplete, and Source changed.
- The Phius limit check: the distance and elevation difference from the site, each against its
  limit, with the result. It is worked out again whenever the site changes. A station outside the
  limits says so above the values, with a line that Phius asks for a custom dataset there.
- The monthly temperatures and radiation, and the peak loads for Heating 1, Heating 2 and Cooling 1.
  Ground temperatures and a second cooling case are not part of a Phius station file and are shown
  as such. On a narrow panel each table scrolls sideways inside its own box.
- The station elevation, the daily temperature swing and the wind speed. The wind speed starts as
  the mean of the file's January and July values when both are available. If the file supplies
  one value, PH-Composer uses that value. If both are missing, the field starts blank. Type a value
  and press Enter to change it. Changing it does not count as an edit.
- **Where this lives**: what the Model holds, whether the station file is on this computer, and what
  the climate is ready for.

A value that differs from the station file is marked in its table; hover over it for the file's
value. A line above the values names the edits, and **Restore Original Values** puts the file's
values back as one Undo step. The Model keeps the values as read, so this works without the folder.

When the station file on this computer differs from the copy in the Model, Where this lives says
**Source changed**, and **Update from File** opens the picker in Replace on that station. Nothing
updates on its own.

On another computer, or one with no climate data folder, the pane reads in full with no notice, and
Where this lives says the source is not on this computer. **Replace** then explains that there is no
folder and offers **Choose Climate Data Folder**. **Clear**, in the page header's **More climate
actions** menu, removes the climate as one Undo step with no confirmation; the site and the design
temperatures stay.

## Enter or edit climate values by hand

**Enter Values by Hand** opens one editor with a grid in the order of a Phius climate file: outdoor
temperature, the north, east, south, west and global radiation, dewpoint and sky temperature, by
month, then the Heating 1, Heating 2 and Cooling design values. It needs no climate data folder and
no site. Use it for a custom dataset from Phius, or for a station outside the USA, which Phius
supplies only as an Excel workbook. A climate entered this way exports as user-defined.

1. Type a name and the station elevation; both are needed to save. Type the daily temperature
   swing and the average wind speed. Latitude and longitude are optional: without them the Phius
   limit check reads "Not checked, entered by hand".
2. In the workbook, select the eight series rows of the block in your unit system, from the label
   column or the first month to the last design column, and copy. From a station file, copy the
   eight series lines. Click the first cell of the grid and paste. The labels are left out, a value
   that is not a number is left empty and counted, and a block that does not fit from the cell you
   chose fills nothing. Do not include the month and day rows above the series.
3. Type or correct any cell. The arrow keys and Enter move between cells.
4. **Save** stores the climate as one Undo step. Empty cells may be saved: the card then reads
   Incomplete, the pane lists what is missing, and export leaves the climate out until it is
   complete. The dewpoint and sky temperature of the design columns may stay empty.

**Edit Values**, in the page header with a climate in the Model, opens the same editor on its
values. For a station, the name and coordinates stay as its file gave them; **Replace** changes the
station. For a station, each value you change is marked as edited, and **Restore Original Values**
puts the file's values back. If the climate changed elsewhere while the editor was open, saving refuses and your
values stay in the grid.

A Model holds one climate. To type a climate by hand in place of an attached station, **Clear** it
first.

## Bring in CAD drawings

Place cleaned plans, elevations and sections in 3D, at the right size, and draw Zones on them. Each drawing comes from a
DXF or DWG file. Clean it first: PH-Composer does not remove furniture or hatches. A sheet that holds several views can
be [split into views](#split-a-sheet-into-views) once it is imported. The dialog works with no Zone in the Model.

1. Open **CAD underlays** from its icon in the Zones page header, or choose **Extensions > PH-Composer > CAD
   Underlays…**.
2. Choose **Import drawing…** and pick one file. While SketchUp reads it, the dialog says so. The drawing lies flat at
   the origin, as drawn, and the **Place** step opens.
3. Choose the **Kind**: **Plan**, or **Elevation or section**.
4. Under **Two points on the drawing**, choose **Pick on the drawing** and click two ends of lines on it in SketchUp,
   such as two grid crossings. The tool takes points on this drawing only, the end of a line nearest the pointer,
   and numbers them 1 and 2. A click on the middle of a long line takes nothing. Escape in SketchUp takes point 1
   back, then stops picking; orbiting, Undo or a change to the Model between the two clicks also takes point 1 back.
   For an elevation or section, pick two points at one height in the drawing, such as two grid lines on one floor
   line. Picking again keeps **Place** unavailable until the new pair is complete; **Stop picking** keeps the
   points you had.
5. Under **Where they go**, either:
   - **Match in the Model**: choose **Pick in the Model** and click the same two points in the Model, usually on a
     placed plan. A plan stands at the **Height** you type. An elevation or section takes the height of its two
     points.
   - **Type it**: X, Y and the height of point 1, and the true distance from point 1 to point 2. A plan keeps its
     direction **As drawn** or takes an **Angle** from the red axis. An elevation or section always needs the angle
     of its line. In IP units, type feet and inches.
6. Before anything is written, the dialog shows the **Scale**: "1 to 1", a unit mix-up such as "Drawn in feet, read
   as inches. Scale 12.", or, in amber, "This drawing is scaled by 1.013. Check the two points." A scale within 0.1%
   of 1 or of a unit mix-up is taken as exactly that. It also warns, in amber, when an elevation's two points are
   not quite level or point 2 lands more than 1.6 mm (1/16 in) from its target.
7. Choose **Place**. The drawing moves, turns and scales into place in one Undo step and stays locked.
   **Cancel import** removes the drawing you just imported, also in one Undo step. Closing the step any other way,
   with Escape or the close icon, leaves the drawing where it is, listed as **Not placed**. If the Model changes
   while the step is open, Place and Cancel import do not act on what has changed: if the drawing was placed
   meanwhile, the step starts again from where it now stands and its **Cancel** leaves it there.

The first drawing of a project is usually typed and the rest matched to it. The height field remembers the last
height used.

An elevation reads the right way round for someone standing in front of it: its left-to-right runs from its left
point to its right one, whichever you picked first. Matching the points in the other order turns it to face the
other way. It is never mirrored.

Each drawing is one locked Group at the Model root, outside every Building Version, on a tag of its own in the
**CAD Underlays** tag folder. SketchUp still snaps to it. Faces, text and the file's own layers are dropped, so only
lines remain. Make Zone, Set as Shading and the Place tool refuse it, and no PH-Composer scan or export reads inside
it.

The list shows each drawing's kind, height, the way an elevation faces and its scale, and how far point 2 landed
from its target when that is more than 1.6 mm (1/16 in). Its row actions are
**Show** or **Hide** (its tag), **Locate**, **Place again** (which starts from the points it was placed with, and
whose **Cancel** leaves it as it was), **Rename** (the Group and its tag) and **Remove**, which asks first, then
erases the Group, and its tag when nothing else uses it, in one Undo step. A drawing imported by hand or by a script stays as it is: select its root
Group of lines in SketchUp and choose **Mark selected Group** to lock, tag and mark it where it stands.

### Split a sheet into views

A sheet often holds two elevations or three sections, and each needs its own place in 3D. Import the sheet once, then
split it. Each view becomes a drawing of its own.

1. Choose **Import drawing…** and pick the sheet. In the **Place** step, choose **Split into views…**. For a sheet you
   imported earlier and have not placed, choose **Place** on its row first.
2. Choose **Pick a view** and click two opposite corners round one view in SketchUp. The corners can be on blank paper,
   and a box follows the pointer. Escape in SketchUp takes the first corner back, then stops picking.
3. Type the view's name. Its row shows how many lines the view holds. A view takes every line with an end inside its
   corners, so a grid line that runs past the box still comes whole. A line that crosses the box with both ends outside
   does not, so draw the box wide enough to hold the ends of the lines you need.
4. Choose **Pick another view** and repeat for each view on the sheet.
5. Choose **Split into 2 views**. The views replace the sheet in one Undo step. Lines outside every view, such as the
   border and title block, are removed, and a message says how many. **Cancel** goes back to the **Place** step and
   changes nothing.

The views are listed as **Not placed**. Choose **Place** on each row to scale it and stand it in the Model. They keep the
name of the file they came from.

### Check drawings against the grid

The dialog's **Grid** tab holds the project's own reference lines, kept in the Model: **grid lines**, each a label
and two points in plan, and **height lines**, each a label and a height. The check reports and never moves a
drawing; the nearest line may be a wall, so you decide what to change.

1. Choose **Add grid line**. The label starts at the next free letter. Choose **Pick in the Model** and click two
   points on the line in SketchUp, usually the ends of a grid line on a placed plan, or type X and Y of both
   points. Choose **Add grid line** to save it in one Undo step.
2. Choose **Add height line** and type its label and height, such as First floor at 3.2 m.
3. Each label is used once among grid lines and once among height lines. Hover a line for **Edit** and
   **Remove**; Remove applies at once, in one Undo step.
4. Choose **Check drawings**. For each line, PH-Composer looks on every placed drawing for the longest run of drawn
   lines within 0.5° of it and within 300 mm (12 in), and gives the distance between them. A plan is checked
   against the grid lines. An elevation or section is checked against the grid lines that cross its plane, as
   upright lines, and against every height line, as a level line.

Each line then reads **Agrees** (within 1.6 mm, 1/16 in), **Off by 24 mm**, or **No line found**, when nothing is
drawn near it. Each drawing's row on the **Drawings** tab shows its worst result. Hover a checked line and choose
**Locate** to see the grid line, solid, and the line found on the drawing, dashed, in the viewport; a selection
change, any change to the Model or closing the dialog clears them. When a drawing is placed again or moved, the
grid changes, or anything is changed in SketchUp outside PH-Composer, the result no longer holds: its row says
**Check again** and its lines can no longer be located. Renaming, showing or hiding a drawing keeps the result.

Points picked for a grid line belong to the Model as it was when you picked them. If the Model changes before you
save, pick them again or type them.

### Exclude CAD tags

If your Model holds large CAD drawings that you did not import through CAD underlays, put those Groups on their own
SketchUp tags or inside a tag folder and exclude them in **Setup** (the gear at the right end of the tab row).

1. Open **Setup** and look under **This Model** (saved in your `.skp` file, above **This computer**).
2. Under **Excluded SketchUp tags**, choose **Choose tags…**.
3. Tick the tags or tag folders that hold your CAD drawings, then choose **Exclude**. Ticking a folder covers every
   tag and subfolder inside it, now and later. Untagged cannot be excluded. Each save is one Undo step.

PH-Composer skips Groups and components on an excluded tag outside every Zone. Everything inside a Zone is always read,
and any Group on an excluded tag that holds PH-Composer data (such as a Zone or marked shading) is still read and
exported. Setup lists those kept Groups with **Locate**, and Export lists them under **Worth checking** with **Locate**
and **Open Setup**. Loose Edges at the Model root on an excluded tag are still read.

Renaming a chosen tag or folder in SketchUp keeps it excluded under its new name. Deleting a chosen tag or folder
leaves a **Missing** row in Setup until you choose **Remove**.

On the **Export** tab, if an unexcluded tag holds record-free Groups outside Zones with many Edges, PH-Composer offers
a neutral suggestion box above the export buttons with **Exclude**, **Choose tags…** and **Don't suggest again**.
**Don't suggest again** is saved in the Model as its own Undo step.

## Make Zones and classify the envelope

When your thermal Zone shells are in Rhino, use the [Rhino geometry handoff](RHINO_HANDOFF.md)
to create the Groups and preserve the original Face identities.

1. Select a Group or loose geometry. Right-click and choose **PH-Composer > Make Zone**. Each
   Zone becomes one Honeybee Room.
2. Place each Zone in a Building Segment. Every Zone view groups the Zones under a heading row for
   each Segment, with Zones in no Segment last. To move Zones, check their rows and choose a
   Segment, **New Building Segment** or **No Building Segment** under **Building Segment** in the
   selection bar. The **+** icon beside the Zone count makes a new Segment and opens its name. A
   heading row's settings icon opens the Segment's settings: its name, colour, whether new Zones
   join it, and the settings other features add. Its delete icon asks where its Zones go. Set the
   optional Level in the Level column, whose menu manages the Levels and their colours.
3. In each Segment's settings, set its **Occupancy** (Single dwelling, and the house's counts), its
   **Phius certification** (whether the Segment is **Included in Passive House certification**, building category,
   program, use, status and type, and the **Number of
   floors**: every full-height floor, a basement included), its **Airtightness**
   (the blower-door result as n50 or q50, and the wind exposure), read its **Comfort** set points,
   which come from its Zones' Programs, set its **Mechanical** settings (whether the building has
   mechanical cooling, the mechanical room temperature, **Summer heat recovery** and the summer air changes), and
   set its **Heat pump** heating coverage when the share its electric heaters leave is not the one you want,
   and its **Dehumidification** (see "Add heat pumps").
   Save writes every section in one Undo step. With no blower-door result, the Zones keep their
   Program's infiltration. The export checks warn when mechanical cooling is switched on and no heat
   pump serving the Segment cools, or off while its heat pumps cool. A Segment with no number of
   floors exports as one floor, and the checks warn when its Zones are on more than one Level. The
   settings say how many Levels its Zones are on, but do not enter that number, because a Level is not
   always a full-height floor. A new Segment starts at Phius 2021 CORE, so choose **Phius 2024 CORE** or
   **Phius 2024 ZERO** where the project certifies under Phius 2024. The export report lists each Segment's
   program. METr has both 2024 programs. WUFI-Passive has neither, so a WUFI-Passive file made from the HBJSON
   names the Phius 2021 program of the same level, and the source energy target it shows is not the Phius
   2024 one.
   Each Segment exports the source energy and CO2e factors of its certification program. For grid electricity
   the source energy factor is 2.014 under Phius 2024, 1.832 under Phius 2021 and 2.8 under Phius 2018, which
   are the factors Phius publishes for the United States. **Factors by fuel** shows them in its blank fields.
   To use another number, such as the factor for a site in Canada, enter it there and say where it comes from
   in **Source of entered factors**. The export checks warn when an entered factor is not the program's, and
   when a Segment is set to Phius 2015, for which no published factor is known and 1.8 is exported. The export
   report lists every Segment's factors and their sources.
   Enter the Segment's **Performance limits** from the project's Phius calculator: annual heating and cooling demand,
   peak heating and cooling load, and source energy, per person for a residential Segment and per floor area for a
   non-residential one, each with its source. PH-Composer does not work them out. A blank space conditioning limit
   exports the default shown in its field, which is not the project's, and the export checks warn. METr and
   WUFI-Passive receive the four space conditioning limits; neither has a field for source energy, which the export
   report lists. To have METr calculate the four limits, choose **Calculate from climate data in METr** under
   **Space conditioning limits**. This choice does not block export. In METr, **Check data** will stop until you
   supply heating degree days (base 65°F), cooling degree days (base 50°F) and the marginal state electricity price.
   After import, select the project's approved station with all three values. This loads the station's weather.
   For Phius 2024 certification, keep **Calculate from climate data** for a standard station. For custom climate
   data, the current exception allows **User defined** under **PH Case > Target Data**. Enter the four verified
   limits from the project-specific Phius calculator. Run **Check data** again.
   Every Segment starts **Included in Passive House certification** (checked). Uncheck it for a conditioned
   neighbour outside certification scope; its heading row shows a **Not certified** tag, and certification export
   warnings skip that Segment. The METr climate warning disappears, but the Segment keeps its choice and limits.
   It gets no case of its own in METr or WUFI-Passive, and its exterior Faces still shade
   the other Segments. METr and WUFI-Passive need at least one certified Segment, so with none both exports are blocked. When two Building Segments share paired Surface Faces, both certified Segments export
   the shared Faces as **Zone 1** (code 1), leaving them out of gross envelope area and airtightness; if one
   Segment is not certified, the other's Variant exports them as **Space with the same inner conditions** (code -3),
   keeping them in gross envelope area and airtightness. The Export report's **Building Segments** section lists
   each Segment's certification scope and a **Shared faces between Building Segments** table with the face pair
   count, shared area, exported outer exposure and whether each pair counts toward envelope area.
4. Set Face Type, Face Boundary and Face Assembly from the context menu. To paint a value onto
   several Faces, use the paint icon beside it in the column menu. An Attached zone, such as
   a garage or attic, defines a boundary with a temperature reduction factor.
   For exterior (Outdoors) opaque Faces (Wall, Roof or ceiling, Floor), the **Shading** column and
   the Geometry selection bar set an optional METr solar shading reduction factor from `0` (fully
   shaded) to `1` (no reduction). Leave it blank for **Default (1.0)** so METr uses its default
   opaque shading factor. An explicit `1` is stored separately from Default (1.0) and keeps the
   Face distinct from adjacent Faces with a different factor even when they share an Assembly.
   Clear the field or click its reset icon to return to Default (1.0). If a shaded Face is
   reclassified off Outdoors manually, the stored factor is flagged as ignored and left out of
   export until you clear it or set the boundary back to Outdoors. **Solve** strips the factor from
   paired interior Surface Faces while keeping it on exterior remainders, and **Split walls at
   grade** keeps it above grade and strips it below grade. Windows, separate Shading objects and
   shared Assemblies do not inherit a Face's opaque shading factor. WUFI-Passive XML has no
   opaque shading reduction factor field and reports affected Faces as a non-blocking export notice.
5. Check the Zones you want to pair and choose **Solve**. Include both Zones in a shared
   adjacency. Solve cuts partial overlaps and assigns the Surface boundary to the paired regions. The
   Faces can be L-shaped or U-shaped or have a courtyard, and two Faces can share several separate
   regions. Solve leaves a pair uncut, with a warning, when a piece would be under 0.01 m² or 10 mm
   wide, or when the cut would run round a hole the Face already has. Solve treats an overlap no deeper
   than 0.0254 mm anywhere as a touch. Zones that only touch and Faces already paired get no warning.
   If SketchUp does not make a cut as planned, Solve stops, changes nothing and names the two Zones
   and Faces.

Make Zone runs Suggest classification by default. The Geometry view's settings let you change
that behavior and the roof and floor tilt thresholds. Review the suggestions with **Colour by**
and use column filters to see the matching Faces. **Locate** frames the chosen geometry.

A native copy of a Zone at the model root gets its own identity. Use **Make Zone independent**
when SketchUp keeps a copied Zone shared or PH-Composer flags an ambiguous Zone.

## Split walls at grade

A basement wall on a sloped site is Ground below grade and Outdoors above it. Make Zone classifies each Face whole,
so these walls start Outdoors. **Split walls at grade** cuts every Outdoors and Ground wall the grade crosses, in one
Undo step.

1. Draw the finished grade outside every Zone, ideally in its own Group: one sloped Face, several, or a terrain. It
   may run through the building. Draw a window well or a stair pit as a step down in it. On a flat site you need
   no surface.
2. In the Zones tab, check the Zones to split, or none for all of them, and choose the **Split walls at grade** icon
   in the page header.
3. Under **Grade**, choose **Height** and type it, measured on the SketchUp blue axis, or choose **Drawn surface**,
   select the surface in SketchUp and choose **Use selection**. The dialog opens on the grade you used last.
4. The dialog says how many walls will be cut, how many are wholly Ground or Outdoors, how many change boundary, and
   the Ground wall area. It lists Outdoors Floors below grade, which it does not change, with **Locate**. In the
   viewport the grade line shows on each wall: solid where it will cut, dashed on a wall left whole.
5. **Left whole** lists each wall that cannot be cut, with the reason and what to do, such as a window reaching
   below grade, a wall still touching another Zone (run **Solve** first), or a surface that does not reach it.
6. To keep a wall on an open areaway Outdoors, select it in SketchUp and choose **Leave out selected walls**. It is
   listed under **Left out**, and the choice is saved on the wall. The remove icon puts it back.
7. Choose **Split walls**. Below the line is Ground and above it Outdoors. Each piece keeps the wall's Assembly and
   data and has its own Face id, and Windows stay on the piece above. The notice offers **Select Ground walls**, so
   you can assign an Assembly for below grade next. Only Ground walls inside the Group open for editing are
   selected; if some Ground walls are outside it or cannot be resolved (for example, a duplicate Face or Zone id),
   a notice says how many and why. One Undo puts everything back.

When the grade changes, run it again. The pieces of each wall are joined and cut at the new line; the piece above
keeps the Assembly and data it had, and the same below. A wall the grade no longer crosses is one Face again. The
same grade again changes nothing, and **Split walls** says so. A Thermal Bridge on the old grade line keeps that
wall in its pieces until you clear it.

## Build and assign Assemblies

Create Materials in the Library. Enter thermal properties on the Material and thickness on each
Assembly layer that uses it. In **Assemblies**, use the Builder to lay out layers and segments.
Check thickness and U-value in the Builder header. Fill the required inputs before export.
The Assembly's exterior choice sets the surface film on its far side for the U-value with films. Choose
**Interior** for a partition or a floor between two Zones. Left at **None**, the film is the outdoor one.

Assign the Assembly from a Face's context menu or from the Geometry selection bar. Editing an
Assembly updates its assigned Faces. To change part of the envelope, duplicate the Assembly
and assign the new definition to those Faces. Before deleting a Material or Assembly in use,
choose a replacement for its assignments.

## Define and place windows

Create Frames, Glazings and Psi-Install Types in the Library. In the Window Type Builder,
set the size and layout, assign the products and check the calculated performance. To model a
different installation, duplicate the Window Type and change its perimeter assignments.
Perimeter edges use the assigned Psi-Install Type or the Model default. The initial default
psi-value is 0.04 W/mK.

Choose **Place** from the Builder, Type browser or Schedule. Pick an anchor and click the host
Face. For controlled placement, type in the measurements box while the tool is active. A length alone,
such as `900mm` or `3' 6"`, sets the sill. A length and the word edge, such as `300mm edge` or `12" edge`,
insets the anchor from the nearest edge of the Face. The earlier `sill=900mm` and `offset=300mm` still work
where SketchUp passes the letters on. SketchUp 2027 does not.
Alternatively, draw and select rectangles and use **Convert to Window Type**. Review the proposed
Types and placements before applying.

The Schedule lists each Unit by Type and identifies its host Face, Zone, Level, Sill and Offset. Edit
a placed Window's sill or offset in display units to move it on its host Face while keeping its
identity. Use the Schedule to find unhosted Units and resolve differences from the Type. **Opaque elements** is the
area of the doors, sleeves and panels on the host Face, and **Net opaque host area** is what is left of the Face after
them and the windows. The Geometry view and Assembly usage report gross area. Export puts each element that exports as a
window on its gross parent Face as an Aperture, and each opaque one as an opaque door.

### Doors and through-wall equipment

A door, a louver for a packaged unit or an opaque panel is an element of a Window Type. Each element's card opens with
**Export as**:

| Export as | Use it for | U-value |
| --- | --- | --- |
| Window | Glazing, or a door entered as a frame and a panel with a g-value of 0 | Frame and glazing |
| Opaque door | A door modeled as an opaque assembly. It exports marked as an exterior door | From frame and panel, or rated |
| Through-wall equipment | A louver or sleeve through an opaque wall | Rated, starting at R-2 (2.839 W/m²K) |
| Opaque panel | Any other opaque infill | From frame and panel, or rated |

1. Make a Window Type, set its size, and choose **Export as** for each element. One Type can mix them, so a door with a
   sidelight is one Type.
2. For a door or a panel, choose the **U-value**. **Rated** is one number for the whole element with air films, such as
   the value on a door's datasheet, above 0 and up to 5.5 W/m²K. **From frame and panel** works it out from the products
   and the size, and needs a panel with a g-value of 0. A door with a small lite takes its rated value.
3. Choose **Edit Window Type installs** and give each side its Psi-Install Type, as for a window. Phius asks for a
   louver's installation in section and in plan: top and bottom are the section, left and right the plan.
4. **Place** it. A door's bottom edge can sit on the bottom edge of its Wall. For many equal sleeves, place one and copy
   it with SketchUp's Move tool. A change to the Type reaches every copy.

Changing **Export as** keeps the products, the operation and the rated values, so changing back loses nothing. Beside the
name of the Type, U<sub>w</sub> covers the elements that export as windows and U<sub>opaque</sub> the others.

An opaque element comes out of its Wall's area. Its installation losses export as thermal bridges of its Zone, in the
group Ambient, and the export report lists them under **Opaque elements**. The Thermal Bridges tab does not.

The Export tab stops the export for a rated element with no value. It stops it for a U-value from frame and panel when
the glazing has a g-value above 0 or the result is more than 5.5 W/m²K. A rated element keeps its products but does not
use them, so they never stop it. The tab warns, without stopping the export, when through-wall equipment is better than
R-2, the most Phius allows (2024 Certification Guidebook, 1.4.4.6).

## Assign thermal bridges

Create a Thermal Bridge Type with a psi-value and a group: Ambient, Perimeter or Basement floor.
Select edges inside a Zone and assign the type from the Thermal Bridges tab or the context menu.
Use **Assign by clicking Edges** to work directly in the viewport.

The Schedule groups connected edges of one type and quantity within a Zone into runs. It lists
length, psi-value, quantity and heat loss, with totals by type and group. Matching coincident
edges within one Building-Segment count once. If their type, quantity or Building-Segment differs,
review the warning and clear any duplicate assignment. Resolve missing types and psi-values
reported by preflight.

## Set the foundation

A foundation interface tells METr how a Building Segment meets the ground, so it can reduce the heat loss through
Faces classified as Ground. Open **Settings** on a Segment's heading row in the Zones tab and find **Foundation**.

1. With no interface, the section says how much Ground floor the Segment has. Choose **Add foundation interface**.
   The first one starts as a Heated basement when a Wall in the Segment is Ground, otherwise as a Slab on grade.
2. Choose the **Type**: Heated basement (a conditioned or walk-out basement, or a slab below grade), Slab on grade
   (no basement or crawlspace) or Suspended floor (a floor over an unconditioned crawlspace). Phius does not allow
   an unheated basement, so it is not offered.
3. Leave a value blank to follow the Model. The field shows the number PH-Composer works out, and each export works
   it out again from the geometry. Type a number to enter your own; clear the field to go back to the Model. The
   line under the values says which Ground floors and Zones the numbers come from.
4. A heated basement's floor area and perimeter are measured inside its walls, moved in by each wall's Assembly
   thickness, which the line under the values gives. If you drew the Model to the inside of the walls, type the
   two numbers.
5. A field that reads **Enter** has no number from the Model, and the line under the values says why. Type a
   number, or that interface is left out of the export. The crawlspace values of a Suspended floor are never read
   from the Model; a blank crawlspace floor U-value exports as an uninsulated floor and blank vent openings as 0.
6. Changing the Type keeps the floor area, floor U-value and exposed perimeter and clears the rest. A Segment takes
   up to three interfaces. Two cover different floors only when one is a Heated basement: it takes the floors in
   Zones with a Ground Wall, and the other takes the rest. Otherwise enter the numbers yourself.
7. **Save** writes the whole dialog as one Undo step.

The Export tab warns when a Segment has Ground Faces and no foundation interface, when an interface has a value
missing, and when a Segment has an interface and no Ground Face. **Locate** on the warning opens that Segment's
settings. None of the warnings blocks the export.

## Author Spaces and iCFA

1. Draw floor surfaces on loose Faces. Keep the floor inset from the envelope or slightly below
   the Zone floor so drawing it leaves the envelope Faces intact.
2. Select those Faces and choose **Create Space**. Review the proposed Zone and floor surfaces.
   Faces connected by an edge go into the same Volume.
3. Use **Zones > Spaces** to review each Space, its Volumes and their Floor Segments. Set height
   on a Volume. Use **Height from solid** when you want to derive height from the volume of a
   separate closed solid and the net floor area.
4. Set weighting factors in the table or use **Mark floor** from the Weighting factor column menu.
   The tool stops when you leave the Spaces view or the Zones tab.
   To edit a protected floor surface, use **Edit Floor Surface** and leave the Volume when finished.
5. Leave the airflows empty to use each Zone's Program ventilation: its cells read **By Program**.
   Typing any rate on a Space switches that Zone to detailed airflows: every Space in it then exports
   its own Supply, Extract and Transfer, and a blank counts as 0. **From Program** on the Zone row
   clears them all. Transfer reaches PHPP only; WUFI-Passive and METr receive supply and extract.
   A Zone with no Spaces shows an amber No Spaces row and exports with no iCFA, net volume or
   ventilation. The Export tab warns about a Space drawn outside its Zone by more than a wall's
   thickness: that of the thickest Wall Assembly in the Zone, or 0.5 m (20 in) where none is assigned.

A Space outside the building's Group has no row in the table and is not exported. **Zones > Spaces** names it
under the table: **Locate** finds it in the Model, and **Move into the building** moves it in where it stands,
in one Undo step. The Export tab names it too, and can move it as part of an export with no blocking finding.

Use the table to review iCFA, net volume and airflows. Locate an item from its row. **Move to Zone**
changes a Space's Zone assignment and keeps its position. **Remove** returns its Floor Segments
to plain geometry. **Delete** erases those Faces.

## Assign Programs, Dwellings and Equipment Sets

1. Use **Zones > Programs** to see each Zone's Program, Dwelling, bedrooms, occupants and Equipment Set,
   with its floor area, iCFA and the peak people, lighting and ventilation the export writes. Each
   Building Segment's heading row sums them. A column header's tooltip names the area a value is
   worked out on. **Gross floor area** is the area of the Zone's Floor Faces. A Program's people
   and ventilation per floor area multiply it, and so does the export, whose report lists it for each
   Zone. **Gross volume** is the volume the Zone's Faces enclose. A Program's air changes multiply it,
   on screen and in the export, as honeybee defines them. It is larger than the Spaces' net volume, on
   which Phius states its 0.3 air changes recommendation (2024 Certification Guidebook, I-2.3), so
   compare the airflow with that recommendation, not the rate. The volume needs the
   Faces to close as one solid, with no gap and no step under 1 cm (about 3/8 in) and no second solid in the Zone. Otherwise
   it is unknown and the export checks warn. It does not matter which way a Face is drawn. The export
   report also names a Zone whose volume in the exported file differs from the one shown here. A Program's lighting per area multiplies the Zone's iCFA, as Phius counts it (2024 Certification Guidebook, 1.4.4.9) and METr works it; an EnergyPlus run of the HBJSON multiplies the gross floor area instead. The Spaces' own floor area is under **Zones > Spaces**. A Zone of several storeys counts only
   its Floor Faces, so the export checks warn when its Spaces have more floor: make each storey a Zone,
   or enter the Spaces' airflows.
2. A residential Building Segment starts as a single dwelling. Its Zones are one house with the
   residential default Program, and their cells are locked. Enter the house's bedrooms, and its
   occupants and Equipment Set if they differ from the defaults, on the Segment's heading row. The
   bedrooms read as an amber **?** until entered. Click a locked cell or the **Single dwelling** tag to
   see why, and **Open settings** to switch Single dwelling off in the Segment's settings.
3. With Single dwelling off, choose each Zone's Program. A Zone with none uses its Segment's
   default Program, else the Model's, shown in italics. Programs from an added library file are
   listed after this file's own; choosing one copies it with its Schedules and assigns it in one
   step.
4. Click a Zone's Dwelling, or **None**, to choose its Dwelling: an existing one, a new one, or none.
   The same bubble edits the Dwelling's units, and shows its Zones, bedrooms, occupants and iCFA.
   Enter bedrooms and occupants on each Zone of a Dwelling; the Dwelling totals them. Left empty,
   occupants follow the Phius rule, bedrooms + 1 per unit.
5. Choose an Equipment Set for a Dwelling on any of its Zones, or for a Zone in no Dwelling. A Zone in
   a non-residential Building Segment shows a dash: PHX reads its Program's equipment watts there, and works out
   the Segment's 24-hour occupant quantity from its Zones' occupancy Programs while keeping each Zone's design
   occupancy for heat gains. If a Dwelling remains on a non-residential Segment with non-zero occupants, that
   explicit count takes precedence; set its Zones' Dwellings to **None** (or clear their counts) to use the
   Program-derived quantity.
6. To assign several Zones at once, check them and choose a Building Segment, Program, Dwelling (one
   shared, one each, none, or an existing one) or Equipment Set in the selection bar. Each choice is
   one Undo step for every checked Zone. Zones of a single dwelling cannot be checked.

A value PH-Composer cannot work out yet reads as an amber **?**; its tooltip names what is
missing. A Zone's alert flag names its findings, such as a Program with equipment watts in a
residential Building Segment. Areas and ventilation follow the unit system (ft² and cfm in IP);
lighting stays in W. Escape closes an open bubble, then clears the checked Zones.

## Multifamily lighting and plug loads

Phius asks a building with more than one dwelling unit for its lighting and plug loads as annual numbers, worked out
under its multifamily rules (2024 Certification Guidebook, 1.4.2.6, 1.4.4.8 and N-7). PH-Composer works them out for
each residential Building Segment from its Dwellings, the common areas in its other Zones and a few settings, and
exports them as user-defined loads in place of the single-family lighting and plug load devices. You still submit
the Phius Multifamily Lighting & Misc Load Calculator; PH-Composer gives you its values to type in.

**In the Segment's settings.** Open **Settings** on a Segment's heading row in the Zones tab and find **Lighting and
plug loads**.

1. **Method** starts on Automatic: Multifamily when the Segment's Dwellings hold more than one unit, otherwise
   single-family, which exports the Phius single-family devices of each Zone's Equipment Set as before. The line
   under it says which applies and why. A duplex or a row of townhouses drawn as one Segment per house needs
   Multifamily chosen on each, because each Segment alone holds one unit. A non-residential Segment shows only
   "For residential Building Segments."
2. **High-efficacy fixtures**, in percent. Leave **Interior** blank to follow each Dwelling's Program; the field
   shows the one percent the workbook takes. **Exterior** starts at 100%.
3. **Garage lighting** is Not included unless you choose By dwelling unit, with its own percent. Phius does not
   require it.
4. **Elevators**: choose Yes to add their energy. Leave **Stories served** blank for the Segment's number of floors
   and **Energy** blank for the ENERGY STAR value for all its elevators together. Where ENERGY STAR gives none (7
   stories or more with 20 units or fewer, 21 or more with 50 or fewer), the Energy field reads **Enter**: type it.
   An elevator two Segments share goes on one of them, with its energy typed.
5. **Areas with no Space**: **Add area** for an elevator cab, outdoor stairs, an outdoor walkway or open parking,
   with its name and area. A cab counts as interior lighting, the rest as exterior lighting.
6. **Other loads**: **Add load** for a pool pump, a spa or anything else with a known number of kWh a year. Uncheck
   **In conditioned space** for one outside the envelope, and say where the number comes from.
7. **Results** lists the five loads in kWh a year: Interior lighting, Exterior lighting, Garage lighting, Plug loads
   and Plug loads outside. A blank result follows the calculation, which the field shows, and the line under it
   gives its parts, such as "Dwellings 18,400, common areas 9300, elevator cabs 1100." A field that reads
   **Enter** cannot be worked out yet, and the line says why. Type a number to replace a result, then say where the
   numbers come from in **Source of typed results**.
8. The results are for the saved settings. After a change the section says "Save to update the results."; **Save**,
   then open the settings again to see them. **Save** writes the whole dialog as one Undo step.
9. **Copy for the workbook** copies the values to type into the Phius workbook, in its tabs and order, in ft², with
   the five results to compare and the differences to expect. Enter the workbook version you submit under
   **Workbook submitted**.

**In the Zones tab.** **Zones > Common areas** lists the Spaces of each Zone in no Dwelling in a Segment on the
Multifamily method.

1. Choose each Space's **Common area**: Central restroom, Common laundry, Common mail, Common office, Elevator,
   Equipment room, Indoor corridor, Multi-purpose, Workout room or Other. A Space with none is amber: it exports no
   lighting or plug loads. The Guidebook lists no interior stair: use Indoor corridor, or Other with your design's
   numbers.
2. Choose **Occupancy sensor** Yes where sensors are documented, for 10% less lighting power.
3. **Hours a day**, **Days a year**, **Lighting power** and **Plug loads** follow N-7 and 365 days when blank, shown
   in grey. Type a number to use your own. Other follows nothing, so type its hours and lighting power.
4. **Lighting** and **Plug loads** in kWh a year are what each Space works out to. Each Zone row and each Segment
   heading sums them.
5. To set several Spaces at once, check them and choose a **Common area** or **Occupancy sensor** in the selection
   bar. Each choice is one Undo step for every checked Space; a type also takes the sensor choice the bar shows.
6. A Zone whose Spaces do not count says why: In a Dwelling, Single-family or Not residential. A Space there that
   still has a type is listed in amber, because the export warns about it; set its Common area to None, or take
   the Zone out of its Dwelling.

The Export tab warns about a common Space with no type, a load that cannot be worked out, a typed Space in a
Dwelling, typed results with no source, an Equipment Set with its own lighting or plug load device that may count
twice, and several one-unit Segments on Automatic. None of the warnings blocks the export.

## Edit Programs, Schedules and Equipment Sets

1. Use the **Programs** tab. Its subtabs, **Programs**, **Schedules** and **Equipment Sets**, each show
   one record at a time with a sidebar of the records in this file. The model's default Program and
   Equipment Set are listed under **Default**, the rest under **In this file**; Schedules are grouped by
   type. Choose a record in the sidebar to open it.
2. **+ New** in the sidebar makes a record under a free name and opens its title for renaming. Rename a
   record with the pencil beside its title (Enter applies, Escape cancels), copy it with
   **Duplicate**, and delete it from the **...** menu. Deleting a record that Zones, Building Segments,
   Dwellings or Programs use asks which record takes its place; everything that used it moves to that
   record in the same Undo step. PH-Composer's own residential default Program and default Equipment
   Set carry **Reset to PH-Composer default** in the same menu.
3. A Program shows its users and its people, lighting and equipment at the top, then one card per load:
   Occupancy, Lighting, Ventilation, Electric equipment, Setpoint and Infiltration, then Gas equipment
   and Hot water, which only EnergyPlus reads. A closed card shows its values and Schedule on one line,
   with an amber alert when a value the export needs is missing. Open a card to edit its values on the
   left and choose its Schedules on the right; each change is one Undo step. **+ New Schedule** makes a
   Schedule of the slot's type and names it there.
4. Occupancy, Lighting and Hot water may follow a rule worked out per Dwelling at export (the Phius
   occupancy and lighting rules and the Building America hot water rule). **Use a fixed value** switches
   the load to a value of its own, and **Use the ... rule** switches it back; the lighting rule's
   high-efficacy fraction stays editable.
5. To add a Program from a library file, choose the file in the Programs sidebar's source list and click
   a row. Adding it copies it with its Schedules; a row already in this file shows a check.
6. A Schedule shows its PH form by type: the operating hours and the level while operating and
   otherwise for a fractional or activity Schedule, one value for a temperature Schedule, and for a
   ventilation Schedule its four periods (high, standard, basic and minimum), each hours per day and a
   fraction of the design flow. Each change is one Undo step. A ventilation Schedule's hours must total
   24: while they do not, the total turns amber and nothing is saved; Escape restores the periods. Below
   the form, the 24-hour strip, the days of the week it applies on, its full-load hours and the loads
   that use it. The hourly editor is planned.
7. An Equipment Set lists its devices with their quantity, energy demand (or the Phius rule a rule
   device follows), whether each is in conditioned space and its reference quantity. **Add device**
   opens a form laid out for the device's type, with only the fields that apply, such as a gas
   dryer's gas fields. Click a row, or its pencil, to edit it; the type is fixed once added. Delete
   asks first and names the Dwellings that use the Set. Each change is one Undo step.

Values follow the unit system: people and watts per ft², cfm per person and per ft², and °F in IP.
Hot water flow stays in L/h per m².

## Add Ventilators and choose the Zones they serve

1. Use the **Mechanical** tab. Its subtabs are the systems a model carries, **Ventilation**, **Heat Pumps**,
   **Hot Water**, **Pumps**, **Fans**, **Electric Heating** and **Photovoltaics**, and the pills beneath them pick one table of that system. The
   tab remembers the subtab and table you last used on this computer.
2. **+ New Ventilator** asks for a Tag; every other value starts at its default (0.55 Wh/m³, frost
   protection on below -5 °C, in conditioned space). Edit any value in its cell: Enter or leaving the cell
   applies it as one Undo step. Recovery efficiencies are fractions from 0 to 1. Electric efficiency
   reads in Wh/m³, or W/cfm in IP. Whether the unit has a summer bypass is set through **Summer heat recovery**
   in the Building Segment's settings: keep it at Always where no unit has a bypass.
3. Click a row's **Serves** cell to choose its Zones. Zones are listed under their Building Segments, and a
   Segment's checkbox takes all of its Zones. A Zone another Ventilator serves says so; assigning it asks
   first and then **Replace and assign** moves it. Zones you uncheck are cleared. Each Zone has one
   Ventilator.
4. **Supply** and **Extract** add up the Zones the Ventilator serves: each Zone's Space rates, or, for a Zone
   on its Program's ventilation, that flow as both. They turn amber when they differ by more than a tenth.
   A dash means the value is not known yet; its tooltip says why.
5. The subsoil heat exchanger and the preheated intake temperature sit behind the chevron at the start of
   each row, blank until you enter them. The chevron is filled while either is set.
6. **Columns** hides Manufacturer, Model and Notes. The palette in the **Serves** header colours each Zone
   in the model by its Ventilator; a Zone with none stays uncoloured. **Duplicate** copies a Ventilator,
   and **Delete** asks which Ventilator takes its place on its Zones and Ducting groups, or clears them; it
   names the Ducting groups that clearing leaves with no Ventilator. A Ducting group whose stored data cannot
   be read but still names the Ventilator is listed on its own, and Delete stays unavailable until that group
   is repaired.

## Add heat pumps

1. Use **Mechanical > Heat Pumps**. Its pills are **Equipment · Outdoor**, **Equipment · Indoor**,
   **Units · Outdoor**, **Units · Indoor** and **Blended result**. Equipment is the heat pump models;
   Units are the ones installed.
2. **Equipment · Outdoor** holds each outdoor model with the Phius Heat Pump Performance Estimator's
   inputs: its heating capacity at 17 °F and 47 °F and its heating rating, as COPs at 17 °F and 47 °F,
   an HSPF or an HSPF2; and, for a model that cools, its cooling capacity at 95 °F and its rating, as
   EER and SEER, EER2 and SEER2, or IEER. Capacities read in kW, or kBtu/h in IP. **Paired indoor**
   names the indoor model its ratings were measured with. A model still missing a value the blend needs
   says so.
3. **Equipment · Indoor** holds each indoor model by its Tag, Manufacturer, Model and Notes.
4. **Units · Outdoor** installs an outdoor model, with its quantity. **Units · Indoor** installs an indoor
   model on an outdoor unit. Click an indoor unit's **Serves** cell to choose its Zones, as for a
   Ventilator. A Zone may have several indoor units.
5. **Blended result** shows, for each Building Segment an indoor unit serves, the one air-source heat
   pump the export writes, worked out by the Phius estimator's method from the outdoor models serving
   that Segment and laid out in the estimator's sections. It needs the model's climate: the twelve
   monthly mean temperatures and both design temperatures. Without them, or while no outdoor model
   serving the Segment has the values the blend needs, there is no blend and the export writes no heat
   pump for that Segment. **Copy for the estimator** copies its rows. Under each Segment's name, a line
   gives its space heating split: the heat pump covers what the Segment's electric heaters leave, or the
   **Heating coverage** entered under **Heat pump** in the Segment's settings. The next line says whether
   the heat pump dehumidifies.
6. The Export pane notes an indoor unit serving no Zone, an outdoor unit with no indoor unit serving
   one, an outdoor unit whose Zones sit in two Building Segments, and a Segment whose cooling passes
   200 kW (682 kBtu/h), which is still exported as one heat pump. It also warns when a Segment's heating
   does not add up to 100%, or its electric heaters leave its heat pump nothing. None of these stops the export. An exported Zone
   naming an indoor unit that is no longer in the model does, and so does a served indoor unit whose
   outdoor unit, or that unit's outdoor model, is gone.
7. **Dehumidification**, under **Heat pump** in the Building Segment's settings, is the moisture the heat
   pump removes while it cools. It is on by default with a COP of 1.2, the value Phius gives for air-source
   heat pumps, mini-splits and VRF (2024 Certification Guidebook, 1.4.2.5 and 1.4.4.13). Enter a
   **Dehumidification COP** of up to 20 to replace it, or turn it off where the heat pump is not meant to
   dehumidify. A heat pump with no cooling ratings exports none. Versions before this setting exported it
   as off, so the METr results of a model whose heat pumps cool can change when it is exported again. METr and
   WUFI-Passive take one dehumidification COP for each Building Segment: PH-Composer has no separate
   dehumidifier, so check that entry in METr if the building has one. The export report lists each Segment's
   dehumidification and says when the COP is the Phius default.
8. Deleting a model or unit that another record or a Zone names asks which takes its place.

## Add hot water systems, heaters and tanks

1. Use **Mechanical > Hot Water**. Its pills are **Systems**, **Heaters**, **Tanks**, **Pipe Types** and
   **Piping** (see [hot water piping](#draw-hot-water-piping)). A Hot Water System
   is what serves Zones; each Heater and Tank names the System it belongs to.
2. **+ New Hot Water System** asks for a Tag. Enter its **Tap points**, or leave them blank for the piping
   to count them. Click its **Serves** cell to choose its Zones, as for a Ventilator; each Zone has one
   System. The palette in the **Serves** header colours each Zone by its System.
   Before laying out the trunk, use **Fixture route allowances** to enter one preliminary length per line.
   Keep each fixture route's full length, including any portion it shares with another route. The export
   report gives the count and total for the System. Model the connected routes in **Piping** when the layout
   is known. HBJSON uses the authored pipes for distribution and the allowances stay available for reference.
3. **Recirc.** temperature and hours, at the right of the table, are read only. They come from the
   recirculation pipes, and read 60 °C and 24 h, muted, until one is drawn. A **Calculation method** is stored
   with the System and exported with it. When two Systems of one Building Segment store different methods,
   the info mark beside each says so: WUFI-Passive then gets Piping per floor and METr Piping per unit.
   **Fixtures** are Standard flow (1.0), Low flow (0.95) or User defined, which asks for a **Fixture
   effectiveness** above 0 and up to 1. Phius takes Low flow where the fixtures are low flow as EPA WaterSense
   defines them, shown on a fixture schedule. They are exported when the Calculation method is Piping per unit or
   Piping per floor, and the info mark says when a choice is not exported. Until you choose, the cell reads
   Low flow (default). The export report lists each Building Segment's fixtures and says when they are the default.
4. When two Systems serve one Building Segment, a note under the table says that WUFI-Passive and METr add
   their tanks and heaters together.
5. **+ New Hot Water Heater** and **+ New Hot Water Tank** ask for a Tag and the System. In New Heater,
   choose **Heat pump · annual** to save the Heater before you know its COP. Fill in its
   **Performance ratio** once selected. Export requires the ratio when the System serves a Zone
   included in the export. Choose another System in a row's **System** cell.
6. A Heater's **Type** decides which efficiency values it takes: a performance ratio for an annual heat
   pump, two COPs at two rating temperatures for a monthly one, an energy factor for one inside the
   envelope. An electric heater exports as electric resistance at 100% unless you choose its **Rating** and
   enter its **EF or UEF**: EF, UEF of a heater with a tank, or UEF of a tankless one. It then exports as Phius
   asks, as a user-defined heater with a performance ratio and its Building Segment's electricity factors. For a
   tank, PH-Composer works out the EF from the UEF first; point at the cell to see both numbers, which the
   export report lists too. The rating counts the tank's losses, so do not add a Tank for it. A rated Heater
   cannot serve Building Segments with different electricity factors, and the export stops until each has its own
   Hot Water System or the same factors. The others read as a dash and cannot be typed or pasted
   into. Changing the Type opens a form for the new Type's values and names the values that go.
   **Coverage** is the share of the System's hot water the Heater makes, in percent.
7. A Tank's **Role** (Storage, Buffer or Solar) and Tag decide its **Export slot**: storage Tanks fill
   Tank 1 and Tank 2 in Tag order, a buffer Tank the buffer slot, a solar Tank the solar slot. A Tank with
   no slot left is amber and the export leaves it out. **Capacity** reads in litres, or US gallons in IP.
8. Deleting a System asks which System takes its place on its Zones, Heaters and Tanks. You can clear its
   Zones instead only when no Heater or Tank names it.

## Add pumps

1. Use **Mechanical > Pumps**. Its pill is **Pumps**.
2. **+ New Pump** asks for a Tag. A new pump is one hot water circulation pump in conditioned space, at
   0 W for 8.76 kh a year (the whole year). Choose its **Type** (heating circulation, hot water
   circulation, hot water storage load or other) and enter its **Power** in W and its **Operation** in
   kilohours a year.
3. Its internal heat gains sit behind the row's arrow: the **Utilization factor**, the share of its energy
   that becomes a gain inside the envelope (1 by default), and the **Usage profile**, the season the gain
   lands in. The profile follows the Type (winter for a heating circulation pump, none for a hot water
   pump, whose losses the hot water distribution counts, and all year for other) until you choose one;
   **From type** returns to it. The arrow is filled while the factor is not 1 or a profile is chosen.
4. Click a row's **Serves** cell to choose its Zones, as for a Ventilator. A Zone may have several pumps,
   so assigning one never replaces another.
5. Deleting a pump that serves Zones asks which pump takes its place on them, or clears it from them.

## Add fans

1. Use **Mechanical > Fans**. Its pill is **Fans**.
2. **+ New Fan** asks for a Tag. A new fan is one user-defined exhaust moving 0 m³/h for 0 minutes a year,
   with no Power. Choose its **Type** (kitchen hood, dryer or user-defined) and enter its **Flow** and its
   **Runtime** in minutes a year, both for one fan. WUFI-Passive and METr receive a user-defined fan's Flow
   times its Quantity, and a kitchen hood's or dryer's Flow for one fan.
3. Enter its **Power** in W to model its electricity; leave Power blank when you do not. A fan with Power
   exports a second object beside its exhaust: a supportive device drawing that power, so one row gives two
   honeybee-ph objects. The supportive device takes the fan's Quantity, so a row of three hoods draws three times
   its Power.
4. Its electric values sit behind the row's arrow: **In conditioned space** (Yes by default) and the
   **Operation** in kilohours a year its supportive device runs. Leave Operation blank to follow the
   runtime: its empty field shows the value the runtime gives (minutes a year over 60,000). Both export
   only with Power. The arrow is filled while the fan is outside conditioned space or names an Operation.
5. Click a row's **Serves** cell to choose its Zones, as for a Ventilator. A Zone may have several fans,
   so assigning one never replaces another.
6. Deleting a fan that serves Zones asks which fan takes its place on them, or clears it from them.

## Add electric heaters

1. Use **Mechanical > Electric Heating**. Its pill is **Heaters**.
2. **+ New Electric Heater** asks for a Tag. **Coverage** is the share of the heating load the heater
   covers, in percent, and starts at 100%. In a Building Segment that also has heat pumps, lower it to the
   part the heater covers: the heat pump takes what the Segment's heaters leave. METr calculates only when
   each Segment adds up to 100%, and the Export tab warns when one does not.
3. Click a row's **Serves** cell to choose its Zones, as for a Ventilator. A Zone may have several
   heaters, so assigning one never replaces another; unchecking a Zone takes only this heater off it.
4. Deleting a heater that serves Zones asks which heater takes its place on them, or clears it from them.

## Add photovoltaics

1. Use **Mechanical > Photovoltaics**. Its pill is **Arrays**.
2. **+ New Array** asks for a Tag. A new array goes to the Model's default Building Segment, or to none while
   the Model has no Zone yet. Its other values start blank.
3. Choose its **Building Segment**, the Segment that gets its production, in the row. An array belongs to one
   Segment: choosing another moves it, and **None** takes it out. When one array serves two Segments, enter
   two arrays and divide the production between them.
4. Enter its **Capacity** in kW and its **Annual production** in kWh a year (the yearly total from PVWatts,
   before any factor; keep the PVWatts report, as Phius asks for it).
5. Choose its **Location**, **On-site** or **Off-site**, and its **Utilization**. An on-site array either
   uses **Enter a factor**, with its **Utilization factor** in percent, or the **PV utilization calculator**,
   which works the factor out in METr. Phius asks for the calculator for CORE residential, and for an entered
   factor for CORE non-residential (75%, or the factor Phius gave you) and ZERO (100% on site). An off-site
   array is **Owned by the project**, **Community**, a **Virtual power purchase agreement** or **Renewable
   energy certificates**, and METr credits it by its kind; Phius CORE takes on-site renewables only.
   **Credited** shows the production times an entered factor, and is blank where METr works it out. A typed
   factor that is not used is muted and kept, so switching back restores it.
6. A value the export needs is amber until you enter it: an array with no production above 0, no factor
   where it is entered, no kind where it is off site, or in no Building Segment with an exported Zone, is left
   out of the export. A blank capacity is noted, and the array still exports. A location or utilization that
   is not what the Building Segment's certification program asks for is amber with what to choose, and the
   array still exports.
7. Duplicating an array puts the copy in the same Segment. Deleting one takes it out of its Segment in the
   same Undo step.

## Draw hot water piping

Hot water piping is traced as lines over the model, each line given a Pipe Type and a role, and exported
into the Hot Water System it belongs to. Scripts and assistants reach the same steps through the
[agent guide](AGENT_GUIDE.md#hot-water-piping).

1. Use **Mechanical > Hot Water > Pipe Types**. A **Pipe Type** is one pipe specification kept in the
   model: a **Material** (Copper M, L or K, CPVC CTS SDR, CPVC Sch 40, PEX, PE or PEX CTS SDR), a
   **Diameter** from the eight nominal sizes METr takes, 3/8 in to 2 in, and its **Insulation**: thickness,
   **Conductivity**, a **Reflective** facing and the **Quality** of its installation. **+ New Pipe Type**
   asks for a Tag; the new type is a 1/2 in Copper L pipe with 12.7 mm of reflective insulation at
   0.04 W/(m K). Edit each value in its cell. **Used length** is the drawn length of the pipes using the
   type. A type with insulation and no conductivity cannot export once a pipe uses it; a bare pipe needs
   none. Deleting a type in use asks for another to take its place, or clears it from those pipes. Each new
   type takes a colour no other Pipe Type uses; its **Colour** cell changes it, and once changed,
   **Reset to default** in the same picker returns it to the colour it took.
2. Draw the pipes with SketchUp's own Line tool, snapping to the model, as loose lines outside every Zone.
   A tree (a trunk, its branches and their twigs) belongs in one group; a riser can be drawn once and given
   a multiplier. Select the lines, then use the **Piping** pill. **Make Piping group** asks for the Hot
   Water System the pipes serve and wraps the selected lines in a new Piping group where they are drawn, as
   one Undo step, named Piping group 1, 2 and so on. When SketchUp has filled a closed loop of the lines with
   a Face, Make removes that Face in the same step and says so. It waits until the selection is loose lines
   alone, and its alert mark says what to select instead; a Face that also uses a line you did not select
   stops it, so erase that Face, keep its lines and make the group again. To draw more pipes later, double-click the group to open it and draw inside it.
3. Select lines in the open group, then choose a Pipe Type and a role in the bar above the groups:
   **Trunk**, **Branch**, **Twig** or **Recirculation**. A trunk also takes a **Multiplier** (how many
   identical risers it stands for) and **Demand recirculation**; a twig takes an optional **Tap** name (such as
   `Kitchen sink`, left blank by default); a recirculation pipe takes its **Water
   temperature** and **Hours a day**. **Assign** writes them to the selected lines as one Undo step, and
   **Clear** removes them. **Assign by clicking** does the same as you click or drag across lines in
   SketchUp, one Undo step a gesture, until you click it again or press Escape there.
4. The **Piping groups** table lists each group with its Hot Water System, chosen in place, and its pipe
   count. A group linked to no System, or one a Zone holds, says so.
5. The **Schedule** shows one row per run: the connected lines of one role and Pipe Type. A run takes its
   Piping group's name, its role and a number, such as **Unit A Trunk 1**, and HBJSON and METr exports carry
   that name. Draw each dwelling's pipes in a group of their own and rename the group in SketchUp after the
   unit type, so a reviewer can tell whose trunk it is; a group you do not rename gives names such as
   **Piping group 1 Trunk 1**. Numbers start again in each group; groups with the
   same name share one count, and a run in a group with no name reads **Trunk 1**. Each branch sits
   under the trunk it touches and each twig under its branch. To name a twig after the tap it serves, click the
   edit button in its **Run** cell (or set **Tap** in the bar above): a named twig reads **Unit A Kitchen sink T**,
   and a branch serving only that one twig inherits **Unit A Kitchen sink**; clearing the tap name returns both
   to their default numbers. A row's alert mark lists what keeps it from
   the export, such as a branch that reaches no trunk, each with a **Locate**. Click a row to select its
   lines in SketchUp. **Totals** sum the drawn length by role and by Hot Water System, with each System's
   recirculation temperature and hours. The schedule reads the model when the pill opens and on
   **Refresh**; after you draw or assign it says **Changed since read**.
6. The palette in the schedule's **Role** header colours the pipes in the viewport by role, and the one in
   the Pipe Types **Tag** header by Pipe Type. The legend sums each colour's length.

## Draw ERV ducting

ERV ducting is the two cold runs between each ventilator and the outside, Outdoor air and Exhaust air,
traced as lines over the model and exported into the ventilator's system. Only those two runs are drawn,
never the room-side supply and extract ducts. Scripts and assistants reach the same steps through the
[agent guide](AGENT_GUIDE.md#erv-ducting).

1. Use **Mechanical > Ventilation > Duct Types**. A **Duct Type** is one duct specification kept in the
   model: its **Shape**, Round or Rectangular, with a **Diameter** for a round duct or a **Width** and
   **Height** for a rectangular one (the other shape's sizes read as a dash), and its **Insulation**:
   thickness, **Conductivity** and a **Reflective** facing. **+ New Duct Type** asks for a Tag; the new
   type is a 160 mm round duct with 25.4 mm of reflective insulation at 0.04 W/(m K). Edit each value in
   its cell. Changing the **Shape** asks for the new shape's sizes before anything changes. **Used length**
   is the length of the ducts using the type, each line counted as many times as its quantity. A type
   with insulation and no conductivity cannot export once a duct uses it; a bare duct needs none.
   Deleting a type in use asks for another to take its place, or clears it from those ducts. Each new type
   takes a colour no other Duct Type uses; its **Colour** cell changes it, and once changed, **Reset to
   default** in the same picker returns it to the colour it took.
2. Draw the ducts with SketchUp's own Line tool, snapping to the model, as loose lines outside every Zone.
   One group per ventilator holds both of its runs. Select the lines, then use the **Ducting** pill. **Make
   Ducting group** asks for the Ventilator the ducts belong to and wraps the selected lines in a new Ducting
   group where they are drawn, as one Undo step, named Ducting group 1, 2 and so on. When SketchUp has filled
   a closed loop of the lines with a Face, Make removes that Face in the same step and says so. It waits
   until the selection is loose lines alone, and its alert mark says what to select instead; a Face that
   also uses a line you did not select stops it, so erase that Face, keep its lines and make the group
   again. To draw more ducts later, double-click the group to open it and
   draw inside it. For identical units, copy the group, or give its lines a quantity.
3. Select lines in the open group, then choose a Duct Type, **Outdoor air** or **Exhaust air**, and a
   **Quantity** (how many identical ducts each line stands for, 1 unless you change it) in the bar above
   the groups. **Assign** writes them to the selected lines as one Undo step, and **Clear** removes them.
4. The **Ducting groups** table lists each group with its Ventilator, chosen in place, and its duct count.
   A group linked to no Ventilator, or one a Zone holds, says so.
5. The **Schedule** shows one row per run, grouped by Ventilator: the lines of one group, direction, Duct
   Type and quantity, whether they touch or not, with the drawn length and the quantity apart. A row's
   alert mark lists what keeps it from the export, such as a duct with no type, each with a **Locate**.
   Click a row to select its lines in SketchUp. **Totals** sum the length by direction and by Ventilator,
   each line times its quantity, and note a Ventilator that serves a Zone and has no run of a direction.
   The schedule reads the model when the pill opens and on **Refresh**; after you draw or assign it says
   **Changed since read**.
6. The **Ventilators** table gains two columns, **Outdoor air duct** and **Exhaust air duct**, each
   Ventilator's length of that run with the quantity applied, or a dash with none drawn.
7. The palette in the schedule's **Direction** header colours the ducts in the viewport by direction, and
   the one in the Duct Types **Tag** header by Duct Type. The legend sums each colour's length, each line
   times its quantity, so it reads what the totals read.

## Reuse library definitions

Use **Libraries** to add a file, a folder of files or a connection supplied by a hosted provider.
Copy the definition into your model and edit the local record. PH-Composer keeps its source
attribution. The model continues to use the local copy when the source changes or is offline.
The [library file format](LIBRARY_FILE_FORMAT.md) covers the supported wire kinds and limits.

To bring in a whole library, or to bring a model up to date with one, choose **Import from library** at the top
of the **Library** tab.

1. Pick the library, or choose **Add a file**. PH-Composer reads the library and compares it with your model.
   For a later version of the same library, choose **Use a newer file**.
2. Review the records. Assemblies are listed with their Materials, and Window Types with their Frames, Glazings
   and Psi-Install Types. Each record says how it compares with yours, such as **New**, **Changed in library**
   or **Edited here**, and where yours is used. Click a name to see what differs here, in the library and after
   the import.
3. Choose what to do with each record: **Add** or **Skip** a new one, **Keep mine** or **Use library's** for one
   you already have. PH-Composer suggests an answer where only one side changed. Where both changed, or another
   record has the same name, you choose. Clear the tick beside a group to leave all of it as it is.
4. Choose **Import**. Every chosen record is written in one Undo step. If one cannot be written, nothing is, and
   the reason shows on its row.

**Use library's** keeps the record's assignments, so Faces and Windows that use it follow the new values. An
import never deletes a record. One that is no longer in the library is listed so that you can decide.

For a project kept in PH-Navigator, see [Import a PH-Navigator project](PH_NAVIGATOR_IMPORT.md).

## Mixed-use buildings

A mixed-use building combines separate residential and non-residential parts in one SketchUp Model. Model each part in
its own **Building Segment** (Phius Certification Guidebook 2024, sections 0.5.3.2, 1.3.4.1 and 1.4.4.1). PH-Composer
exports each Building Segment that contains Zones and is included in certification as its own case in METr and its own
Variant in WUFI-Passive.

**Building Versions** are design alternatives of a building; exporting from the panel exports the active Building
Version only. Do not put different parts of one building in separate Building Versions; put them in separate Building
Segments within the same Model.

1. **Zones and shared boundaries.** Assign every Zone of each part to its Building Segment. Run **Solve adjacencies for
   checked Zones** in the panel (or **Solve adjacencies for selected Zones** in the SketchUp menu) across touching
   Zones so the boundary between two Building Segments becomes paired Surface Faces. Assign an Interior Assembly on one
   side of each pair.
2. **Phius certification settings.** Open each Building Segment's settings. On a non-residential Segment, **Single
   dwelling** becomes inactive once **Building category** is **Non-residential**. To switch **Single dwelling** off
   without creating a Dwelling, uncheck it while the category is still **Residential**, change **Building category** to
   **Non-residential** in the same dialog, and save once. If you already saved it off while the category was
   **Residential**, PH-Composer created a Dwelling named after the Segment; set its Zones' Dwellings to **Not a
   dwelling**. Choose the **Certification program** (**Phius 2024 CORE** or **Phius 2024
   ZERO** for Phius 2024; WUFI-Passive has neither and receives the Phius 2021 program of the same level), **Building
   use**, **Number of floors** (every full-height floor in that Segment), **Factors by fuel** if they differ from the
   program's published US values, and **Performance limits** (the four space conditioning limits are per floor area,
   and **Source energy** is per person for a residential Segment and per floor area for a non-residential one, written
   to the Export report only). Leave **Included in Passive House certification** checked for every Segment inside
   certification scope. When both touching Segments are checked, both Variants export the shared Faces as **Zone 1**
   (code 1), leaving their area out of gross envelope area and airtightness. When one Segment is unchecked, its
   heading row shows a **Not certified** tag, it gets no Variant, and the other's Variant exports the shared Faces as
   **Space with the same inner conditions** (code -3), keeping their area in gross envelope area and airtightness.
3. **Occupancy, Programs and loads.** On a residential Building Segment, use Dwellings for each unit and its bedrooms
   and occupants; above one unit, PH-Composer switches the Segment to the Phius multifamily lighting and plug-load
   method by default (an explicit method choice overrides it). On a non-residential Building Segment, choose **Not a
   dwelling** for its Zones and assign a non-residential Program to each Zone. PHX derives the Variant's 24-hour
   average occupant count from each Room's Program people density, floor area and occupancy schedule (rounded half up)
   while Spaces keep their design occupancy for people heat gains. In METr, non-residential lighting density applies to
   each Space's iCFA, and Program electric equipment exports as process loads.
4. **Airtightness, foundation and mechanical systems.** Enter each Building Segment's own blower-door result (`n50` or
   `q50`) and wind exposure. Add **Foundation** interfaces only on Building Segments that have Ground Faces; upper
   Segments receive none. Assign separate Ventilators, heat pumps, Hot Water Systems and photovoltaic arrays to each
   Building Segment. A rated electric water heater cannot serve Building Segments with different electricity factors
   (export blocks), and an outdoor heat pump unit whose indoor units serve two Building Segments raises a warning.
5. **Inter-Segment shading and Export report.** When a Model has two or more Building Segments, PH-Composer exports
   each Segment's exterior Outdoors Faces (excluding AirBoundary Faces) as a `<Segment> Shading` component on every
   other certified Segment, with no duplicate shading geometry added to the Model. Check the Export report before submission: its
   **Building Segments** section lists each Segment's certification scope and a **Shared faces between Building
   Segments** table (face pair count, shared area, exported outer exposure and envelope area status), and its
   **Shading** section lists the **Shading between Building Segments** table.

## Export HBJSON

Run preflight in the **Export** tab. Resolve the blocking findings and run Solve if the
adjacencies need updating. Review warnings about omitted or uncertain geometry. A finding's
**Locate** frames its geometry or opens the tab and record it names; a Program finding opens
**Zones > Programs** at its Zones. A Zone in no Building Segment is left out of the export with its
Faces, Spaces, Edges and windows, and the report names it. A Surface Face paired with a Face of a
left-out Zone blocks the export. When you move a Zone out of every Segment, PH-Composer offers to
make such Faces an Attached zone boundary, in one Undo step. Click **Export HBJSON…**, choose a
destination and write the HBJSON and its companion report. Use the findings in the Export tab to diagnose a stopped run. Save changes to the SKP through SketchUp.

**Export METr…**, beside it, also converts that HBJSON to a METr file, `name.metr.json`, written beside the
HBJSON and its report with the same name.

**Export WUFI-Passive…** converts the HBJSON to a WUFI-Passive file, `name.wufi.xml`, in the same way. Use it for
projects already in certification with WUFI-Passive.

What must be finished first is listed under **Before exporting METr or WUFI-Passive**: a Zone with no Spaces (its
**Locate** frames the Zone's Faces), a Space with no floor area, a Site with no complete climate, and a Model with no
Building Segment included in certification. While any remains, both buttons are unavailable and the mark beside each
says why; Export HBJSON is not affected. Warnings about what the files receive are under **Worth checking for METr
and WUFI-Passive**. **Worth checking for METr** lists certified Building Segments that have exported Zones and use
climate data for their limits. You can export the file, but METr's **Check data** will stop until you supply the
missing station inputs.
WUFI-Passive has no Phius 2024 program, so its file says Phius 2021 CORE or ZERO instead, and
WUFI-Passive checks source energy against the 2021 target. A warning under **Worth checking for WUFI-Passive** names
each Building Segment this affects.

If a conversion fails, the HBJSON and report are still written and any earlier METr or WUFI-Passive file is kept. The
Export tab names the step that failed; **Copy details** copies it with the full detail from the report, for a support
request.

The HBJSON carries each served Zone's equipment on its Room: its Ventilator, Hot Water System with its
tanks, heaters and piping, the blended heat pump of its Building Segment, and its electric heaters,
pumps and fans. An item serving several Zones is written on each Room under one identifier, so it
stays one item. Ducting is written into its Ventilator's system. Each Building Segment carries its
mechanical settings. The Export pane lists the equipment findings before you export, and a finding
that blocks names the record to fix.

The report records exported quantities and findings. Share linked datasheets and photos
separately when the recipient needs them.

The HBJSON carries the site and the climate on every Building-Segment. The site location is
written once it is set. The climate is written once it is complete and the site is set, with its
source: an unedited Phius station, or a climate you edited or typed. The second cooling case
repeats the station's one. The report's Climate section lists the site, the dataset and station,
the Phius limit check, any edited values with the file's values, the peak loads, the wind speed
and the design temperatures, which stay in the Model. It names no folder on your computer. A
climate left out is named there with the reason, and the export still runs.
