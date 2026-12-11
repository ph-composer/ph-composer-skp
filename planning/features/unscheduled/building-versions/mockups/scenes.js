"use strict";
/* exported SCENES */
var SCENES = [
  { group: "1. First Zone", try: "Make Zone, then open the version name",
    shots: [{ png: "first-empty", journey: 1 }, { png: "first-zone", journey: 1, do: "first" }] },
  { group: "2. Switch", try: "Open the version name and pick another",
    shots: [{ png: "active", journey: 2 }, { png: "switcher", journey: 2, do: "menu" },
      { png: "existing-locked", journey: 2, do: "existing" }, { png: "duplicate", journey: 2, do: "dup" },
      { png: "export", journey: 2, do: "export" }, { png: "switcher-narrow", journey: 2, do: "menu", size: "420x732" }] },
  { group: "3. At the root", try: "Make Zone, then Open v1-big-glazing",
    shots: [{ png: "root", journey: 3 }, { png: "root-zone", journey: 3, do: "zone" }, { png: "root-narrow", journey: 3, size: "420x732" }] },
  { group: "4. Shared type", try: "Make a copy for this version",
    shots: [{ png: "shared", journey: 4 }, { png: "shared-copied", journey: 4, do: "copy" }] },
  { group: "5. Equipment", try: "Open the version name and pick Existing",
    shots: [{ png: "equipment", journey: 5 }, { png: "equipment-existing", journey: 5, do: "existing" }] },
  { group: "6. Manage", try: "Lock, mark as existing, reorder, delete",
    shots: [{ png: "manage", journey: 6 }, { png: "delete", journey: 6, do: "del" }] },
  { group: "7. Exploded", try: "Undo Explode",
    shots: [{ png: "exploded", journey: 7 }, { png: "exploded-undone", journey: 7, do: "undo" }] },
  { group: "8. Segment settings", try: "Open House's settings, then pick Existing and open them again",
    shots: [{ png: "segment", journey: 8, do: "seg" }, { png: "segment-existing", journey: 8, do: "existing,seg" },
      { png: "segment-narrow", journey: 8, do: "seg", size: "420x732" }] }
];
