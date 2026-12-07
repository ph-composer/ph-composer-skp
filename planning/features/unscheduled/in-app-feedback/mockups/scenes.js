"use strict";
/* exported SCENES */

const SCENES = [
  { group: "Header", try: "Open the speech bubble between display units and Setup.", shots: [
    { png: "header-wide" },
    { png: "header-minimum", journey: 3, size: "360x520", note: "No Model open" }
  ] },
  { group: "Draft and diagnostics", try: "Type a message, then expand Preview and Details.", shots: [
    { png: "empty-wide", do: "open" },
    { png: "filled-narrow", size: "420x732", do: "open,filled" },
    { png: "diagnostics-narrow", size: "420x732", journey: 4, do: "open,filled,diagnostics",
      note: "Opted-in log, build context, and incident handoff" }
  ] },
  { group: "Send and recover", try: "Submit in the Send and Offline journeys.", shots: [
    { png: "sending-minimum", size: "360x520", do: "open,filled,sending" },
    { png: "offline-minimum", size: "360x520", journey: 2, do: "open,filled,offline" },
    { png: "success-wide", do: "open,filled,success" }
  ] }
];
