/* The foundation interface feature's place in the panel: its findings on the Export tab send the user to the Zones
   tab, where a Building Segment's settings open from its heading row. The interfaces are stored with those settings
   (features/foundation_interface/install.rb). */
PhComposerUI.define("features/foundation_interface/section", ["panel"], function (panel) {
  "use strict";
  var FEATURE = "ph_composer.foundation_interface";
  panel.workedOn(FEATURE, "overview");
  return { FEATURE: FEATURE };
});
