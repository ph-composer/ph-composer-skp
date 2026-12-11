"use strict";
/* exported SCENES */
var SCENES = [
  { group: "1. Start", try: "Use versions…, then Create version",
    shots: [{ png: "start", journey: 1 }, { png: "setup", journey: 1, do: "setup" }] },
  { group: "2. Switch", try: "Open the version name and pick another",
    shots: [{ png: "active", journey: 2 }, { png: "switcher", journey: 2, do: "menu" },
      { png: "existing-locked", journey: 2, do: "existing" }, { png: "duplicate", journey: 2, do: "dup" },
      { png: "export", journey: 2, do: "export" }, { png: "switcher-narrow", journey: 2, do: "menu", size: "420x732" }] },
  { group: "3. Outside", try: "Return to v1-big-glazing",
    shots: [{ png: "outside", journey: 3 }, { png: "outside-narrow", journey: 3, size: "420x732" }] },
  { group: "4. Shared edit", try: "Make a copy for this version",
    shots: [{ png: "shared", journey: 4 }, { png: "shared-copied", journey: 4, do: "copy" }] },
  { group: "5. Manage", try: "Lock, mark as existing, reorder, delete",
    shots: [{ png: "manage", journey: 5 }, { png: "delete", journey: 5, do: "del" }] }
];
