# Shading surfaces

Neighbouring buildings, trees, fins and overhangs shade the building. Tag their Faces, Groups or
components as shading and PH-Composer treats every Face inside them as a shading surface. Shading
is opaque: there is nothing else to set.

## Tag and clear

Select the Faces, Groups or components, then right-click and choose **PH-Composer > Set as
Shading**. **Clear Shading** removes the tag the same way.

- Each choice is one Undo step.
- Edges and other entities in the selection are ignored, and the message says how many.
- A mixed selection tags what it can and names what it left out and why, in the PH-Composer
  notice and the status bar. Nothing is written only when nothing in the selection can be tagged.
- Tagging a Group or component makes every Face inside it a shading surface, at any depth. Tag
  the container, not each Face.
- Clear removes the tag from the selected entity only. A Face that is shading because its Group is
  tagged stays shading, and the message names the Group to clear instead.
- The right-click menu offers Set as Shading only when something selected can take the tag, and
  Clear Shading only when something selected carries one.

## What can be tagged

| Selection | Result |
| --- | --- |
| A loose Face, at the Model root or inside a plain Group or a component placed once | Tagged |
| A plain Group or component, at the root, nested, or inside a Zone | Tagged, with every Face inside it |
| A Group or component inside a Zone that holds classified Faces | Left out. Clear those Faces' classification first |
| An unclassified Face inside a Zone, such as an overhang | Tagged. It leaves the Zone's envelope and is no longer an unclassified Face |
| A classified Face inside a Zone | Left out. Clear its classification first |
| A Face inside a component placed more than once, or inside a copied Group not yet made unique | Left out. Tag the component or Group instead, or make it unique first |
| A Zone, or a Group that holds one | Left out |
| A Space, a Volume, a Floor Segment, anything inside one, or a Group that holds one | Left out |
| A Window Unit, its pane Faces, or any Face inside a cutting component | Left out |
| Anything inside a locked Group or component | Left out |

## Names

PH-Composer groups shading surfaces into shading components by name. The name comes from the
nearest enclosing Group or component that has one. Inside a Zone with no named Group in between,
the name is the Zone's name followed by " Shading". With no named container, the name is
"Shading". Two Groups with the same name make one component, so rename a Group to split it out.

## See what is tagged

Choose **Colour by > Shading** from Extensions > PH-Composer. Every shading surface takes its
component's colour, including Faces inside tagged Groups and each placement of a tagged component.
Everything else keeps its SketchUp colour. The legend in the upper left lists each component with
its Face count and area in the Model's display units. A Face hidden by a tag stops drawing but
still counts in the legend. A component placed with a scale that flattens it shows in amber with no
area.

## Export

Every export writes each shading surface as a honeybee Shade on the Model, outside every Room: one
Shade per Face and per placement, so a component of two Faces placed three times gives six Shades,
each with its shading component's name. Converted to WUFI-Passive XML and METr JSON, each tagged
shading name becomes one shading component in every Building Segment's file. Shading is opaque: no transmittance,
reflectance or schedule is stored or written. A Face with a hole is written with its hole.

Shading does not stop an export for its own reasons. A Face with no area is left out, and the
Export tab and the report name it with its path. Two things still stop it, as they do for any
object: a tag whose `extension_data` breaks the metadata rules, and a Face placed with a scale that
flattens it. A tagged Group above a Zone does not reach the Zone's Faces, and a Face classified
after its Group was tagged stays part of the envelope; the Export tab names both cases. The
report's Shading section lists each shading component with its Face count and area.

When a Model has two or more Building Segments, each Segment's exported WUFI-Passive and METr case
also receives the other Segments' exterior (Outdoors, non-AirBoundary) Faces as one opaque shading
component per other Segment, named `<Other Segment> Shading`. These generated components stay
separate from tagged shading components even if both share the same name. Shared Surface Faces, Ground Faces,
Adiabatic Faces, Attached zone Faces, AirBoundary Faces, and each Segment's own Faces are left out.
Exterior Faces use their unpunched geometry (preserving true geometric holes, without punching window
openings), and a Segment with no exterior Faces adds no shading component. The canonical HBJSON holds
no duplicate shading surfaces for Building Segments, and single-Segment Models do not change. The
report's Shading section adds a **Shading between Building Segments** table listing which Segments
shade each exported Segment.

## Scripts and agents

Set as Shading and Clear Shading call the same actions a script or a connected agent uses:
`ph_composer.shading.selection` reads the selection, and `ph_composer.shading.assign` and
`ph_composer.shading.clear` write. See the [API reference](API_REFERENCE.md).
