# Reuse a PH-Navigator project catalog

A saved PH-Navigator project can be used to build editable Assemblies and
Window Types in a new SketchUp model. The handoff reads the project file on
your computer and creates local PH-Composer records using the same product
adapters and authoring operations as the extension. The source project stays
in PH-Navigator.

## Review the transfer

1. In PH-Navigator, open the saved version and choose **Project JSON** from
   the project actions menu. Use the full project download so the handoff
   can resolve the definitions' product references. The handoff also accepts
   the complete `get_document` result for a saved version. The handoff
   accepts schema 11. For an older raw download, use `get_document` to
   read the saved version through PH-Navigator's schema upgrade path.
2. Open a scratch SKP with empty product, Assembly and Window Type catalogs and load
   [ph_navigator_catalog_handoff.rb](../tools/examples/authoring/ph_navigator_catalog_handoff.rb)
   in the Ruby Console. Replace the paths below with your absolute paths.

   ```ruby
   load "/path/to/ph-composer-skp/tools/examples/authoring/ph_navigator_catalog_handoff.rb"
   handoff = PhComposerPhNavigatorCatalogHandoff
   path = "/path/to/project.json"
   review = handoff.plan(path)
   review
   ```

3. Review the source identity, record counts, and omissions before importing. Keep the saved
   project JSON with the SKP as the source reference. Review it again if the file or its
   source version changes.

## Import and check the definitions

```ruby
result = handoff.import(path, expected_digest: review.fetch("digest"))
result
```

The result reports the local record IDs. Check the Assembly Builder for
layer order, segment widths, shared Material references, and the air barrier
when designated. In Window Types, check the row heights and column widths,
each element's span and operation, the glazing, and the four frame and
installation slots. PH-Navigator opening dimensions are in millimetres.
PH-Composer stores the Window Type bands in metres. A perimeter edge that
uses PH-Navigator's Default installation gets that saved product explicitly.
Shared glazing edges use the mull behavior, with installation Ψ equal to
zero. Set an explicit Ψ-install value on each referenced installation
product before transfer. The review identifies a product with an unset Ψ
by its source ID.

Each imported item is a local record and can be edited from its normal
Builder or inventory. The source identifiers travel with the records and
their parts. Read the retained metadata with
[the user data tools](USER_DATA.md). The full saved-version result carries
project and version identity. The raw project JSON carries the project's BT
number and, for a file with the original download name, the saved version ID.

The importer uses native Undo steps for the records it creates. If an
authoring operation is refused after earlier records have been created, use
the result to identify the records already written and start a fresh SKP for
a new attempt. Review the omission report for source fields the local
definitions cannot represent, such as project evidence assignments, moisture
properties, and the aperture's placement sill height. Aperture edges that
are partly shared need a separate installation mapping. The handoff
refuses them during review.
