"use strict";
/* exported SCENES */
/* `make ui-gallery MOCKUP=<dir>/mockup.html` shoots each PNG beside the page and rewrites the README table. */
function shots(n, key) {
  return ["named", "long", "unsaved", "none"].map(function (s) {
    return Object.assign({ png: key + "-" + s, journey: n }, s === "named" ? {} : { do: s });
  }).concat([{ png: key + "-narrow", journey: n, do: "long", size: "420x732" }]);
}
var SCENES = [
  { group: "1. Line above the tabs", try: "Click the SketchUp tabs", shots: shots(1, "line") },
  { group: "2. In the tab row", try: "Click the SketchUp tabs", shots: shots(2, "row") },
  { group: "3. In the footer", try: "Click the SketchUp tabs", shots: shots(3, "foot") }
];
