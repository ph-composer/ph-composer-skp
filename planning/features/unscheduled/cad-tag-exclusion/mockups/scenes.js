"use strict";
/* exported SCENES */
/* `make ui-gallery MOCKUP=<dir>/mockup.html` shoots each PNG beside the page and rewrites README.md's scene table. */
// The strip wraps to about 170 px at 420 wide and 200 px at 360, so the narrow captures are that much taller than
// the panel sizes they stand for (420x732 and 360x520). The dialog covers the window, so it is shot at the real sizes.
var NARROW = "420x902", SMALL = "360x720";
var SCENES = [
  { group: "1. Nothing chosen", try: "Choose tags, tick 00_CAD, then Exclude 1 folder. Undo from the strip",
    shots: [{ png: "none", journey: 1 }, { png: "none-narrow", journey: 1, size: NARROW },
      { png: "tree", journey: 1, do: "pick" }, { png: "tree-folder", journey: 1, do: "pick,folder" },
      { png: "tree-tag", journey: 1, do: "pick,plans" },
      { png: "tree-narrow", journey: 1, do: "pick,folder", size: "420x732" },
      { png: "tree-small", journey: 1, do: "pick,folder", size: "360x520" }] },
  { group: "2. Folder chosen", try: "In the strip, rename the folder, add a tag to it, delete it, then Undo each",
    shots: [{ png: "folder", journey: 2 }, { png: "folder-later", journey: 2, do: "later" },
      { png: "folder-info", journey: 2, hover: ".ct-info" }, { png: "folder-clear", journey: 2, do: "pick,none" },
      { png: "folder-narrow", journey: 2, size: NARROW }] },
  { group: "3. Deleted in SketchUp", try: "Remove OLD_CAD",
    shots: [{ png: "deleted", journey: 3 }, { png: "deleted-narrow", journey: 3, size: NARROW }] },
  { group: "4. Zone on an excluded tag", try: "Locate each line, then open Export",
    shots: [{ png: "kept", journey: 4 }, { png: "kept-narrow", journey: 4, size: NARROW },
      { png: "kept-export", journey: 4, do: "export" }, { png: "kept-export-narrow", journey: 4, do: "export", size: NARROW }] },
  { group: "5. No Model open", try: "Nothing to click: the panel's page of today",
    shots: [{ png: "no-model", journey: 5 }, { png: "no-model-narrow", journey: 5, size: NARROW }] },
  { group: "6. Export suggestion", try: "Exclude 2 tags, then Undo. Then Don't suggest again",
    shots: [{ png: "suggest", journey: 6 }, { png: "suggest-narrow", journey: 6, size: NARROW },
      { png: "suggest-small", journey: 6, size: SMALL }, { png: "suggest-choose", journey: 6, do: "choose" },
      { png: "suggest-accepted", journey: 6, do: "accept" },
      { png: "suggest-accepted-setup", journey: 6, do: "accept,setup" },
      { png: "suggest-dismissed", journey: 6, do: "dismiss" },
      { png: "suggest-dismissed-narrow", journey: 6, do: "dismiss", size: NARROW }] }
];
