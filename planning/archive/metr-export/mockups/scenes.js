"use strict";
/* exported SCENES */
/* METr export mockup scenes. `make ui-gallery MOCKUP=<dir>/mockup.html` shoots each PNG beside the page and
   rewrites README.md's scene table. */
var SCENES = [
  { group: "1. Ready", try: "Click Export METr…, Save, Replace",
    shots: [
      { png: "ready", journey: 1 },
      { png: "ready-warnings", journey: 1, do: "warnings", note: "METr warnings open" },
      { png: "save-dialog", journey: 1, do: "save" },
      { png: "replace-dialog", journey: 1, do: "replace" },
      { png: "converting", journey: 1, do: "converting" },
      { png: "done", journey: 1, do: "done,report", note: "Report open on its METr section" }
    ] },
  { group: "2. METr blocked", try: "Hover the amber mark beside Export METr",
    shots: [
      { png: "blocked", journey: 2 },
      { png: "blocked-reason", journey: 2, hover: ".phc-blocked-reason" },
      { png: "blocked-narrow", journey: 2, size: "420x732" }
    ] },
  { group: "3. METr fails", try: "Export METr…, then Copy details",
    shots: [
      { png: "failed", journey: 3, do: "failed" },
      { png: "failed-report", journey: 3, do: "failed,report" },
      { png: "failed-narrow", journey: 3, do: "failed", size: "420x732" }
    ] }
];
