"use strict";
/* exported SCENES */
var SCENES = [
  { group: "1. Door: frame and panel", try: "Change Export as from Window to Opaque door. The U-value is worked out from the same rows",
    shots: [{ png: "door-window", journey: 1, size: "1280x1060" }, { png: "door-opaque", journey: 1, do: "opaque", size: "1280x1060" },
      { png: "door-opaque-narrow", journey: 1, do: "opaque", size: "420x1500" }] },
  { group: "2. Door: rated U-value", try: "Clear the value, then switch to From frame and panel",
    shots: [{ png: "rated", journey: 2, size: "1280x1060" }, { png: "rated-blank", journey: 2, do: "blank", size: "1280x1060" }, { png: "rated-parts", journey: 2, do: "parts", size: "1280x1060" }] },
  { group: "3. Door with a sidelight", try: "Set the sidelight to Opaque door: glass that lets sun in is refused",
    shots: [{ png: "sidelight", journey: 3, size: "1280x1060" }, { png: "sidelight-refused", journey: 3, do: "sidelight", hover: ".ow-flag", size: "1280x1060" }] },
  { group: "4. Sleeve: same element", try: "Enter 1.5: the R-2 check appears and does not block",
    shots: [{ png: "sleeve", journey: 4, size: "1280x1060" }, { png: "sleeve-better", journey: 4, do: "better", size: "1280x1060" }] },
  { group: "5. Sleeve: its own list", try: "Compare with journey 4",
    shots: [{ png: "sleeve-list", journey: 5 }] }
];
