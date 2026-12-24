/* The words for a row a library load left out or changed. A catalog note carries only codes and identities, never a
   provider's text (context/CONTRACTS.md, "Catalog notes"), so the panel says it here. SKIPPED rows were left out; a
   KEPT row lost an unknown field or lacks an optional one. */
PhComposerUI.define("library/notes.pure", [], function () {
  "use strict";
  var SKIPPED = {
    "library.row_required_invalid": "a required value, such as its name, is missing or not valid",
    "library.row_optional_invalid": "a value is outside what PH-Composer accepts",
    "library.unit_invalid": "a value has no unit PH-Composer reads",
    "library.row_semantic_invalid": "its values are not valid",
    "library.row_label_invalid": "its name is blank"
  };
  var KEPT = { "library.row_optional_absent": true, "library.row_fields_omitted": true };
  return { SKIPPED: SKIPPED, KEPT: KEPT };
});
