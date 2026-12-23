---
name: verify
description: Exercise a PH-Composer code change before committing it by running the part that changed and reading the result. Use before each commit that touches Ruby, panel, Python or tooling code. Not for docs-only commits, not the final gate (make ci) and not SketchUp host acceptance.
---

# Verify a change

The pre-commit hook and `make ci` check that the tree is sound. This step checks that the change does what
it was meant to do: run the part you changed, read the result, and see it fail once without the change.
Keep it to a few minutes. Do not run `make ci` here. Do not start, quit or drive SketchUp: host checks
belong to the [native acceptance skill](../ph-composer-native-acceptance/SKILL.md), and `launch` and `quit`
are guarded against closing non-fixture documents unless `--discard-open-documents` is passed.

| You changed | Run | Then confirm |
| --- | --- | --- |
| Ruby under `src/ph_composer/`, or a Ruby test | `make test-ruby T="tests/ruby/<name>_test.rb"`, naming each test file that covers the change | A new or changed test fails without the change. See that by running it before you write the code, or against `origin/main` in a separate worktree. Do not stash your work to check. |
| Panel JavaScript under `src/ph_composer/html/`, or a JavaScript test | `make test-js T="tests/js/<name>_test.js"` | The same. The target runs through the test guard, so do not run `node --test` bare. |
| What a tab, menu or dialog shows or does | `make ui-checks UI_CHECKS="<scripts>"`, with the scripts [`feature_map.json`](../../../tools/ui-preview/feature_map.json) lists for that surface | Look at the screenshot the check wrote. When it wrote none, capture the surface from the preview (`make ui-gallery`) or the native host and look at that. A check declares an intended browser error with `expect`, as the [preview guide](../../../tools/ui-preview/.index.md) describes. |
| Python translation under `src/ph_composer/python/` | `uv run pytest tests/python/<file>`, and `make phx-check` when the exported HBJSON changes | Read a changed golden against the contract it records. |
| A public operation, tool or schema | `make fixtures`, then read the diff of the generated reference and goldens | The API minor version and its documents moved together. |
| Any shipped file under `src/ph_composer/html/` or `src/ph_composer/python/` (an edit counts) | `make runtime-manifest`. Run `make panel-manifest` first when a panel file was added, removed or renamed, or its declarations changed | The regenerated manifests are staged with the change. |
| A development tool under `tools/` | Its test under `tests/python/` or beside the tool | Run the tool once on a real input. |

Say what you ran and what you saw in a line or two when you report the commit. If a step cannot run
(Playwright is not installed, a private corpus is absent), say so instead of counting it as passed.
