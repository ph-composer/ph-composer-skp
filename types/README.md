# JavaScript type declarations (`types/`)

TypeScript ambient declaration files (`.d.ts`) used by dev-only `tsc --noEmit`
(`make typecheck-js`, configured in [`tsconfig.json`](../tsconfig.json)) to type-check opted-in
(`// @ts-check`) HtmlDialog panel JavaScript files. Nothing in `types/` ships in
`dist/ph_composer.rbz`.

## Contents

| File | Maintained by | Purpose |
| --- | --- | --- |
| [`panel-contracts.d.ts`](panel-contracts.d.ts) | Hand-maintained | Types for the Ruby-to-JS panel bridge payloads; cross-checked against Ruby by [`tests/ruby/panel_messages_test.rb`](../tests/ruby/panel_messages_test.rb) |
| [`panel-modules.d.ts`](panel-modules.d.ts) | Auto-generated | Generated from `PhComposerUI.define` declarations by [`tools/panel_manifest.js`](../tools/panel_manifest.js) and verified by [`tests/js/load_order_test.js`](../tests/js/load_order_test.js). Do not edit by hand. |

## Commands

```sh
make panel-manifest        # regenerate panel script lists and types/panel-modules.d.ts
make panel-manifest-check  # verify script lists, module boundaries, and panel-modules.d.ts
make typecheck-js          # run tsc --noEmit over types/ and opted-in panel JS files
```

See [coding standards](../context/CODING_STANDARDS.md) for the panel JavaScript conventions.
