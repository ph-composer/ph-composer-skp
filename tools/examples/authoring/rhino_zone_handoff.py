"""Export selected Rhino 8 Brep shells for the PH-Composer SketchUp handoff."""

from __future__ import annotations

import json
from pathlib import Path
from typing import TypedDict

import Rhino

Point = tuple[float, float, float]


class Face(TypedDict):
    source_id: str
    vertices: list[Point]


class Zone(TypedDict):
    source_id: str
    name: str
    faces: list[Face]


def _face_outline(face: Rhino.Geometry.BrepFace, label: str, tolerance: float) -> list[Rhino.Geometry.Point3d]:
    if not face.IsPlanar(tolerance):
        raise ValueError(f"{label} must be planar.")
    if face.Loops.Count != 1:
        raise ValueError(f"{label} must have one outer loop without holes.")

    trims = list(face.OuterLoop.Trims)
    if len(trims) < 3:
        raise ValueError(f"{label} must have at least three edges.")
    points = []
    for index, trim in enumerate(trims):
        next_trim = trims[(index + 1) % len(trims)]
        edge = trim.Edge
        start = trim.StartVertex
        end = trim.EndVertex
        next_start = next_trim.StartVertex
        if start is None or end is None or next_start is None or end.VertexIndex != next_start.VertexIndex:
            raise ValueError(f"{label} needs a continuous polygon boundary.")
        if edge is None or not edge.IsLinear():
            raise ValueError(f"{label} has a curved edge.")
        points.append(start.Location)
    return points


def _zone(obj: Rhino.DocObjects.RhinoObject, scale: float, tolerance: float) -> Zone:
    source_id = str(obj.Id)
    name = (obj.Attributes.Name or "").strip() or f"Zone {source_id[:8]}"
    geometry = obj.Geometry
    if not isinstance(geometry, Rhino.Geometry.Brep) or not geometry.IsValid or not geometry.IsSolid:
        raise ValueError(f"{name} ({source_id}) must be a valid closed Brep.")

    orientation = geometry.SolidOrientation
    inward = Rhino.Geometry.BrepSolidOrientation.Inward
    if orientation not in (inward, Rhino.Geometry.BrepSolidOrientation.Outward):
        raise ValueError(f"{name} ({source_id}) needs a defined solid orientation.")

    faces: list[Face] = []
    for face in geometry.Faces:
        face_id = f"{source_id}:{face.FaceIndex}"
        outline = _face_outline(face, f"{name} face {face_id}", tolerance)
        # Outer trims follow the surface orientation. Apply the face and solid orientations.
        if face.OrientationIsReversed != (orientation == inward):
            outline.reverse()
        vertices = [(point.X * scale, point.Y * scale, point.Z * scale) for point in outline]
        faces.append({"source_id": face_id, "vertices": vertices})
    return {"source_id": source_id, "name": name, "faces": faces}


def export_selected(doc: Rhino.RhinoDoc, path: str | Path) -> int:
    """Write new JSON from whole selected objects and return the number of shells."""
    units = doc.ModelUnitSystem
    if str(units) in {"None", "Unset", "CustomUnits"}:
        raise ValueError("Set a standard Rhino model length unit before exporting.")
    scale = Rhino.RhinoMath.UnitScale(units, Rhino.UnitSystem.Meters)
    selected = sorted(doc.Objects.GetSelectedObjects(False, False), key=lambda obj: str(obj.Id))
    if not selected:
        raise ValueError("Select at least one closed Brep.")

    zones = [_zone(obj, scale, doc.ModelAbsoluteTolerance) for obj in selected]
    payload = json.dumps({"version": 1, "units": "m", "zones": zones}, indent=2, allow_nan=False)
    with Path(path).open("x", encoding="utf-8") as destination:
        destination.write(payload + "\n")
    return len(zones)


def main() -> None:
    """Run in Rhino's Python 3 ScriptEditor with the source Breps already selected."""
    doc = Rhino.RhinoDoc.ActiveDoc
    if doc is None:
        raise ValueError("Open the Rhino model containing the selected Breps.")

    dialog = Rhino.UI.SaveFileDialog()
    dialog.Title = "Export Zone shells"
    dialog.Filter = "JSON (*.json)|*.json"
    dialog.DefaultExt = "json"
    if dialog.ShowSaveDialog():
        count = export_selected(doc, dialog.FileName)
        print(f"Wrote {count} Zone shell(s) to {dialog.FileName}")


if __name__ == "__main__":
    main()
