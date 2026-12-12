# Bring Rhino Zone shells into SketchUp

Use this handoff when you already have closed thermal Zone shells in Rhino.
It creates editable SketchUp Groups while retaining one Face per source Brep
face. From there, use PH-Composer's regular Make Zone and classification workflow.

## Prepare the Rhino model

In Rhino 8, set the model's length units and select one closed Brep per Zone.
Each face must be planar with one straight-edged outer loop. Use matching
subdivisions on both sides of shared contacts. Keep the intended grade split
as an edge in the Brep. Name the Breps to carry their names into SketchUp.

Rhino's direct SKP export can combine coplanar regions or write a mesh. In the
split-shell test, both settings produced loose geometry and changed the face
count. The handoff below reads the original Brep trims and writes their
vertices in metres. [Rhino SKP export options](https://docs.mcneel.com/rhino/8mac/help/en-us/fileio/sketchup_skp_import_export.htm)

## Export and load the shells

1. Open [rhino_zone_handoff.py](../tools/examples/authoring/rhino_zone_handoff.py)
   in the Rhino 8 ScriptEditor. Run it with the Python 3 engine and save to a
   new JSON file. The script reads the selected Breps and checks the geometry
   before writing the file.
2. Open a scratch model in SketchUp 2026 or newer. Stay at the Model root.
   In the Ruby Console, load [rhino_zone_handoff.rb](../tools/examples/authoring/rhino_zone_handoff.rb)
   and pass it the JSON file. Replace the two paths with your absolute paths.

   ```ruby
   load "/path/to/ph-composer-skp/tools/examples/authoring/rhino_zone_handoff.rb"
   groups = PhComposerRhinoZoneHandoff.import(Sketchup.active_model, "/path/to/zones.json")
   groups.map { |group| [group.name, group.manifold?, group.entities.grep(Sketchup::Face).size] }
   ```

3. Check that each Group is solid and its Face count matches the Rhino Brep.
   Select each Group and use **PH-Composer > Make Zone**. Classify the envelope,
   including the Ground and Outdoors Faces at grade. Select both Zones when
   running **Solve**, then check that both halves of each split contact show a
   current Surface pair. Save the SKP with the resulting Groups.
   [Make Zones and classify the envelope](PRODUCT.md#make-zones-and-classify-the-envelope)

## Trace a Face back to Rhino

Each Group holds the original Rhino object GUID. Each Face holds that GUID plus
the Brep face index from the exported snapshot. Both are stored under
`ph_composer.rhino_handoff`, key `source_id`. Keep the JSON with the source
revision so a face index can be traced after later Rhino topology edits.

```ruby
dict = "ph_composer.rhino_handoff"
group = groups.first
group.get_attribute(dict, "source_id")
group.entities.grep(Sketchup::Face).map { |face| face.get_attribute(dict, "source_id") }
```

This geometry handoff covers polygonal closed shells. Prepare curved edges,
curved faces, and face holes in Rhino before transfer. Use the regular
PH-Composer workflows to assign Assemblies, Windows and other model inputs.
