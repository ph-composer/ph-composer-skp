# PH-Composer repository guidance

PH-Composer authors Phius passive building models in SketchUp. The SKP owns the building data.
Library imports create editable local records. Users choose and configure their own providers.
HBJSON is the canonical export.

## Find the owning document

| Work | Read |
| --- | --- |
| User workflow and planned product scope | [Documentation](docs/.index.md) |
| Ruby, JavaScript and Python implementation | [Engineering context](context/.index.md) and [coding standards](context/CODING_STANDARDS.md) |
| Registration, operations, revisions, records and references | [Core contracts](context/CONTRACTS.md) |
| New features, providers, exporters and UI contributions | [Contributor architecture](context/EXTENSIBILITY.md) |
| SketchUp transactions, observers and compatibility | [Technical architecture](context/TECH_STACK.md) and [measured host behavior](context/SKETCHUP_HOST_BEHAVIOR.md) |
| Local agent access and user grants | [Agent interface](context/AGENT_INTERFACE.md) and [client setup](docs/AGENT_ACCESS.md) |
| Build, test and release | [Development guide](docs/DEVELOPMENT.md) |
| Security reports and implementation | [Security policy](docs/SECURITY.md), [listener rules](context/AGENT_INTERFACE.md#security-posture) and [panel rules](context/TECH_STACK.md#panel) |
| Site, climate and station files | [Station reader](context/CONTRACTS.md#the-phius-station-reader), [this computer's settings file](context/CONTRACTS.md#this-computers-settings-file) and [climate operations](docs/AGENT_GUIDE.md#climate) |
| Programs, Dwellings, Equipment Sets and Building Segment settings | [Programs records](context/CONTRACTS.md#programs-schedules-and-equipment-sets), [occupancy](context/CONTRACTS.md#occupancy), [Program export](context/CONTRACTS.md#program-export), [Building Segments at export](context/CONTRACTS.md#building-segments-at-export), [Segment settings sections](context/EXTENSIBILITY.md#building-segment-settings), [Programs operations](docs/AGENT_GUIDE.md#programs-schedules-and-equipment-sets) and [the user guide](docs/PRODUCT.md#assign-programs-dwellings-and-equipment-sets) |
| Shading surfaces | [Shading mark](context/CONTRACTS.md#the-shading-mark), [reading shading from another feature](context/CONTRACTS.md#reading-shading-from-another-feature), [shading operations](docs/AGENT_GUIDE.md#shading) and [the user guide](docs/SHADING.md) |
| CAD underlays | [Drawing and grid contracts](context/CONTRACTS.md#underlays), [measured import behavior](context/SKETCHUP_HOST_BEHAVIOR.md#cad-import), [placement and checks](docs/PRODUCT.md#bring-in-cad-drawings), [operations](docs/AGENT_GUIDE.md#cad-underlays) and [synthetic host fixture](tools/hostkit/underlay_fixture.rb) |
| HBJSON and METr export, exporters and exporter-scoped findings | [Exporter seam](context/TECH_STACK.md#the-exporter-seam), [exporter names](context/CONTRACTS.md#exporter-names), [the Export tab](docs/PRODUCT.md) and [agent export](docs/AGENT_GUIDE.md) |
| Panel look, tokens, kit-part guidelines and brand assets | [PH-Composer Design System](https://github.com/ph-composer/ph-composer-design-system) (start at its `AGENTS.md`), then the [UI polish skill](.agents/skills/ph-composer-ui-polish/SKILL.md) |
| Host and preview tools | [Host kit](tools/hostkit/.index.md), [UI preview](tools/ui-preview/.index.md), [UI feature map](tools/ui-preview/feature_map.json) and [outline map data](tools/map_data/README.md) |
| Active work and acceptance | [Planning status](planning/STATUS.md), then the owning packet and [native case ledger](planning/native-acceptance/README.md) |

Shipping code lives in `src/ph_composer/`. Development tools live in `tools/`. Use
`PhComposer` in Ruby and `ph_composer` for machine identifiers. Use [project terms](context/UBIQUITOUS_LANGUAGE.md)
in code, schemas and UI text.

Path classifiers (see [coding standards](context/CODING_STANDARDS.md#pure-vs-host-path-classifiers)):
- Ruby features: `reads.rb`, `eligibility.rb`, `codes.rb`, `thermal.rb`, `schema.rb`, `*_pure.rb`, `pure/` (plus all non-host files in `DEFAULT_PURE_FEATURES`) are pure (no `Sketchup`/`UI`/`Geom`); host adapters live in `host/*.rb`, `*_host.rb`, `*_tool.rb`, `*_menu.rb`, or `menu.rb`.
- Panel JS: `*.pure.js` forbids browser/DOM/timer/`sketchup` globals and UI dependencies; new/migrated UI modules use `*.view.js`, `*.section.js`, `*.dialog.js`, `*.host.js`.
- Python: keeps existing `*_sections.py` / `contract/*_records.py` conventions (no dot-classifiers).

## Apply the repository contracts

- Put model state and domain calculations in Ruby. JavaScript formats results and routes UI
  actions. Python translation produces HBJSON. Downstream exporters consume HBJSON.
- Build features through the same contribution contracts as third-party extensions. Register
  each contribution explicitly at the composition root or through its documented registration entry point.
- Preserve native transactions and Undo/Redo, observer ordering, active edit paths and
  per-Model state. Cite the [measured host behavior](context/SKETCHUP_HOST_BEHAVIOR.md) for host assumptions.
- Keep a pending gesture tied to the Model revision and tool run that started it. Test a replacement run and a concurrent edit.
- Target Ruby 3.2 and Chromium 137, the SketchUp 2026 compatibility floor. Use the owning
  acceptance record for tested hosts and the [security policy](docs/SECURITY.md) for supported builds.
- Keep public fixtures synthetic. Put client files, licensed PHI and Phius material, real
  METr exports and personal setup notes under gitignored `_private/`. Maintain a
  `MANIFEST.md` for private test corpora. Tests that use them skip explicitly when absent.

## Architecture and code review

Load the [architecture review skill](.agents/skills/ph-composer-architecture-review/SKILL.md)
before substantive code changes or contribution design. For Ruby work, give the same reviewer
the [Ruby quality criteria](.agents/skills/ph-composer-ruby-quality/SKILL.md). For HtmlDialog work,
load the [UI polish skill](.agents/skills/ph-composer-ui-polish/SKILL.md) and its reference first,
and read the [design system](https://github.com/ph-composer/ph-composer-design-system) for tokens and kit-part guidelines.
Review documentation against its owning sources and check its cross-references. Automated PR reviews and
local `/code-review` runs follow [REVIEW.md](REVIEW.md) for severity calibration, Nit caps, exclusions,
and human-merge paths.

## Verification

Run focused tests during implementation and `make ci` on the final code diff. Refresh the
runtime manifest after changing shipped panel or Python files. Review any golden change against
the intended contract. Commit with DCO sign-off and hooks enabled. See
[Git hooks](docs/DEVELOPMENT.md#git-hooks) and the [DCO](docs/DCO.md).
Before an automated merge, run the [read-only PR check](docs/DEVELOPMENT.md#before-an-automated-merge)
from the trusted base checkout. Stop on failure and match the reviewed commit at merge.

Run required real-host checks with the specified build, fixture and process state. Follow the
[native acceptance skill](.agents/skills/ph-composer-native-acceptance/SKILL.md). Use
`host_bridge.py wait-for` for deferred work and `host_bridge.py diagnostics` for recent events.
After a fault case, verify that `fault restore` returns `restored: true`, then confirm a fresh
normal run. Browser checks use `tools/ui-preview/support/browser_evidence.cjs` and declare
intentional errors with `expect`. PRs that change panel UI or UX (`src/ph_composer/html/`) must
capture a screenshot of the affected tab, component, menu, or dialog from `tools/ui-preview/` (or
the native host), inspect it directly, and embed it in the PR body or a comment before merge to
validate the rendered change (synthetic fixtures only; never commit ad-hoc PR screenshots to `main`).

## Record decisions and status

Keep user guides in `docs/`, engineering contracts in `context/` and decisions, plans and
acceptance evidence in `planning/`. Treat every tracked file as public. Follow the
[planning conventions](planning/.instructions.md) and the [stage brief](.agents/stage-brief.md)
when running a PR stage. Feature interviews establish scope. Implementation requires separate
authorization. Record implementation, merge, host acceptance and release as separate facts.
Check the [project status](planning/STATUS.md) and the applicable acceptance gates before making
public distribution, platform support or certification claims.
