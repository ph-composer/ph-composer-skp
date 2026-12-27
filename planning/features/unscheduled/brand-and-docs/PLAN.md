# Brand and public documentation: plan

DATE: 2026-11-28
STATUS: In progress (Track 1 authorized; Track 2 scoped; Track 3 deferred).
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613) for Tracks 1 and 2, closed; [#1014](https://github.com/ph-composer/ph-composer-skp/issues/1014) for Track 3

The brand and operational decisions are settled in [DECISIONS.md](DECISIONS.md) (`BR-D1` to
`BR-D19`). This plan breaks delivery into three independent tracks so the SketchUp app re-skin
(Track 1) and the standalone landing page + custom domain (Track 2) can execute cleanly while rich
documentation, API reference generation and tutorials (Track 3) wait for their own dedicated
planning pass.

Each stage requires Ed's authorization before implementation begins.

## Track overview and dependencies

```
Track 1 (App re-skin)
  BR-01 Asset kit (ph-composer/brand) ──┬── BR-02 SketchUp toolbar, icons & marks
                                        ├── BR-03 Panel re-skin & component tokens ── BR-04 Design System sync
                                        │
Track 2 (Landing site)                  └── BR-05 Landing site (ph-composer.github.io)
                                                └── BR-06 Custom domain purchase & DNS cutover
                                                        └── BR-07 Links from PH-Tools

Track 3 (Docs & tutorials — deferred)
  BR-08 Dedicated planning pass (docs.<domain>, docs engine, API autodoc, Diátaxis content, video)
```

- `BR-01` comes first and is small.
- After `BR-01`, `BR-02`, `BR-03` and `BR-05` can run in any order or in parallel (`BR-02` and
  `BR-03` are in `ph-composer-skp`; `BR-05` is in `ph-composer/ph-composer.github.io`).
- Phase 7 (Mechanical) is complete and archived (`archive/phase-07-mechanical/`), so panel
  stylesheets are clear for `BR-03`.

---

## Track 1: Brand assets and app re-skin

Everything needed to turn the 2026-11-25 brand boards into permanent assets in `ph-composer/brand`
and apply them inside PH-Composer for SketchUp and its Design System.

### BR-01. Asset kit (`ph-composer/brand`)

Create the suite-level brand repository (`BR-D16`), turn the mark generator into the source of
record, and export the files every downstream stage uses.

**Scope**
- Create `ph-composer/brand` under the `ph-composer` GitHub organization (mirroring
  `bldgtyp/bt-branding`).
- Move [mockups/generator/lift_mark.py](mockups/generator/lift_mark.py) into `ph-composer/brand`
  and add a CLI product-colour argument (`BR-D14`: suite = `#b8d430`, SketchUp = `#f2691e`; future
  products deferred until they exist).
- Export clean SVG for every variant (`lift`, `lift-plain`, `lift-sketchup`, `lift-sketchup-plain`,
  `crane`) and PNG at `16`, `24`, `32`, `64`, `128`, `256` and `512` px.
- Use the windowless `plain` variant (`BR-D2`) for `16` and `24` px and inspect them pixel by
  pixel at 1x/2x rather than blindly scaling the detailed mark.
- Export SketchUp-ready toolbar vector icons (SVG for Windows, PDF for macOS) alongside the PNGs.
- Export a web favicon set (`favicon.ico`, `favicon.svg`, `apple-touch-icon.png`) and a 1200x630
  social-preview card (crane illustration + Figtree wordmark on `#f6f3ec` tinted ground per
  `BR-D15`).
- Set horizontal and stacked wordmark lockups in Figtree weight 700 (suite + SketchUp product).
- Publish shared web CSS brand tokens (`BR-D4`, `BR-D5`, `BR-D7`) if useful for `ph-composer.github.io`
  and future `docs.<domain>`.
- Write `BRAND_USAGE.md` covering clear space, minimum sizes, the `BR-D4`/`BR-D5` colour table,
  tinted-ground rule on pure white (`BR-D15`), web vs in-app type (`BR-D7`/`BR-D8`), and the
  name/mark trademark policy (`BR-D19`).

**Gates**: All resolved (`BR-D14`, `BR-D15`, `BR-D16`, `BR-D19`). Ready for authorization.

**Verification & done criteria**
- `lift_mark.py` passes `ruff check` and `ruff format --check` and regenerates every exported SVG
  deterministically.
- A static HTML proof sheet renders every mark, size, lockup and favicon on both `#ffffff` and
  `#f6f3ec` grounds, inspected by Ed at actual pixel size.

---

### BR-02. SketchUp toolbar, extension icons and in-app marks

Today the extension has no toolbar; commands live only in the Extensions menu and context menu
(`src/ph_composer/shell/commands.rb`). This stage puts the brand wherever SketchUp displays an
icon or extension mark, using the repository's contribution architecture.

**Scope**
- Vendor only the shipped SketchUp icon/mark files from `ph-composer/brand` (`BR-D16`) into
  `ph-composer-skp`.
- **Reusable shell toolbar contribution point**: Extend `PhComposer::Registry` and
  `PhComposer::Commands` so features and the shell declare toolbar buttons the same way they
  declare `menu_item` contributions (explicit registration, no feature-specific hardcoding in
  `commands.rb`). This also satisfies the shell prerequisite for
  [zones-entry-points](../zones-entry-points/README.md) item `E1` (`Make Zone`), without bundling
  `E1` into this stage.
- **Open Panel toolbar button**: Register the `PH-Composer` toolbar with one `Open PH-Composer`
  button wired to `Commands.open_panel`, using the SketchUp product `lift-sketchup-plain` icon.
  Confirm SketchUp's vector icon format contract (PDF on macOS, SVG on Windows — matching
  `src/ph_composer/features/zones/faces/cursors/`) against the SketchUp Ruby API docs and record
  the verified behavior in `context/SKETCHUP_HOST_BEHAVIOR.md`.
- **Extension packaging icon**: Add the extension icon asset for the `.rbz` release listing and
  Extension Warehouse metadata.
- **In-app marks**: Place the plain mark in the panel's no-model / empty states
  (`src/ph_composer/html/shell.css`, `panel.js`) and on the Support dialog
  (`src/ph_composer/html/support/`), matching the 2026-11-25 boards.

**Needs first**: `BR-01`.

**Verification & done criteria**
- Architecture review (`ph-composer-architecture-review` + `ph-composer-ruby-quality`) on the
  toolbar contribution contract; UI polish review (`ph-composer-ui-polish`) on the empty states
  and Support dialog.
- Runtime manifest refreshed; `make ci` passes.
- Native SketchUp host check on macOS verifying toolbar appearance, toggle persistence, button
  click opening/focusing the panel, empty-state mark, and Support dialog mark — recorded in
  `planning/native-acceptance/`.

---

### BR-03. Panel re-skin and component token update

Apply `BR-D9` and `BR-D17` (`X-InAppColour.dc.html` and `Y-HeaderBar.dc.html` treatment 2) across
the panel's shared tokens and components while preserving SketchUp-native neutrality.

**Scope**
- **Token migration in `src/ph_composer/html/base.css`**:
  - Retire all teal literals (`#075360`, `#064550`, `#e3eff1`) and rename or remap the legacy
    `--green` / `--green-dark` tokens so primary buttons and highlights do not carry misleading
    colour names.
  - Move neutral surfaces, lines and secondary ink to SketchUp's greys:
    - `--surface-alt`: `#f3f3f7` (table headers, group rows, checked/selected rows)
    - `--line`: `#e0e1e9` (table rules, section dividers, tab underline)
    - `--line-strong`: `#c9cdd2` (control borders)
    - `--muted-strong`: `#4a4d57` (table header ink)
    - `--muted`: `#6a6e79` (secondary/metadata text)
  - Move structural interaction tokens to espresso (`#33261d` with hover/tint/outline steps):
    active tab indicator and label, primary button fill (`#33261d` with white text), links, and
    focus outlines.
  - Checked/selected table rows take `#f3f3f7` grey fill; checkboxes and chosen-state indicators
    take a contrast-safe green (`#7d9415` or verified equivalent from `Y-HeaderBar` treatment 2).
  - Keep red (`#a43a2d`, surface `#fff0ed`) for errors and amber (`#a45d05`, surface `#fff0c2`)
    for warnings (`BR-D17`); reserve brand orange for non-error highlights.
- **Component & feature stylesheet audit**:
  - Audit all 20 CSS files under `src/ph_composer/html/` (including `shell.css`, `table.css`,
    `overlay.css`, `source_cards.css`, `library/library.css`, `support/support.css`,
    `agent_access/agent_access.css`, and every `features/*/*.css`) for stray hardcoded colours,
    teal washes, or broken hover/selected/disabled states.
  - Verify contrast (WCAG AA) for every text, badge, link, tab, button, and focus-ring pair.
  - Keep `--font-sans` on the system font stack (`BR-D8`).

**Gates**: All resolved (`BR-D9`, `BR-D17`, Phase 7 archived). Ready for authorization.

**Verification & done criteria**
- Prototype first in `tools/ui-preview/` and confirm visual parity with `Y-HeaderBar` treatment 2
  before touching shipped CSS.
- Browser evidence checks via `tools/ui-preview/support/browser_evidence.cjs` across narrow,
  medium and wide panel widths; recapture UI gallery screenshots.
- UI polish review (`ph-composer-ui-polish`); runtime manifest refreshed; `make ci` passes.
- Native SketchUp host check across Zones/Faces, Assemblies, Windows, Shading, Programs,
  Mechanical, Libraries, Export and Support dialog, recorded in `planning/native-acceptance/`.

---

### BR-04. Design System sync

Bring the PH-Composer Design System reading aid ([`ph-composer/ph-composer-design-system`](https://github.com/ph-composer/ph-composer-design-system),
`BR-D21`) into sync once `BR-01` and `BR-03` have merged to `main`.

**Scope**
- Replace the retired teal tokens with the shipped SketchUp-grey, espresso and green tokens from
  `BR-03`.
- Fold the brand kit into the design system: one `tokens.json` for the panel and the brand, `brand.md`, `assets/` (`BR-D21`).
- Add a Brand section to its README documenting the Lift mark, the product-colour rule
  (`BR-D3`/`BR-D14`), the tinted-ground rule (`BR-D15`), and the web vs in-app type split
  (`BR-D7`/`BR-D8`).
- Record a sync receipt naming the exact `main` commit hash, matching prior syncs.

**Needs first**: `BR-01` and `BR-03` merged to `main`.

**Done when**: Design System tokens, component renditions, brand assets and sync receipt match
`main`.

---

## Track 2: Public landing page, custom domain and PH-Tools links

A standalone web presence for PH-Composer mirroring the `PH-Tools/PH-Tools.github.io` operational
pattern (`BR-D18`) — landing page only, without locking in a docs framework or writing long-form
tutorials yet.

### BR-05. Landing site scaffold and GitHub Pages deploy (`ph-composer/ph-composer.github.io`)

Build and deploy the standalone landing page to `https://ph-composer.github.io` first, before
attaching the custom domain in `BR-06`.

**Scope**
- Create `ph-composer/ph-composer.github.io` under the `ph-composer` GitHub organization.
- Stack mirroring `PH-Tools/PH-Tools.github.io`: **Astro 5**, `pnpm`, `src/layouts/BaseLayout.astro`,
  `src/components/Header.astro` and `Footer.astro`, and `.github/workflows/deploy.yml` deploying
  via `actions/deploy-pages` to GitHub Pages.
- Do **not** install Starlight or another docs engine yet; leave `docs.<domain>` and the docs
  stack open for Track 3 (`BR-08`).
- Brand theme from `BR-D4`, `BR-D5`, `BR-D7` and `BR-D15`:
  - Self-hosted Figtree (headings/wordmark at 700, body 400/500) and DM Mono.
  - Warm tinted ground (`#f6f3ec`) behind the mark/hero (`BR-D15`), espresso text (`#33261d`),
    deeper orange (`#c8500e`) primary buttons with white text.
  - Crane splash illustration (`crane.svg`), favicons and social-preview card from `BR-01`
    (`ph-composer/brand`).
- Landing page sections (written in `BR-D12` voice, fact-checked against `ph-composer-skp`
  `README.md`, `planning/STATUS.md` and `docs/SECURITY.md`):
  1. **Hero**: Wordmark, one-line value prop, crane illustration, primary **Download / Install**
     CTA (pointing to GitHub Releases and `docs/HELP.md`) and secondary **Contribute on GitHub**
     CTA.
  2. **What it does**: Concise summary of PH-Composer for SketchUp (SKP owns the model, editable
     local libraries, HBJSON export, agent interface) — only claims backed by shipped code.
  3. **Project status & platform support**: Plain statement of current beta/release status and
     tested platforms (macOS vs Windows/SketchUp 2026 floor).
  4. **Build on it**: Short contributor invitation linking directly to repo `docs/DEVELOPMENT.md`,
     `docs/DCO.md`, `docs/SECURITY.md` and `docs/API_QUICKSTART.md`.
  5. **Footer**: Licence (`AGPL-3.0-or-later`), repository link, issue tracker link, and the
     standard name/mark trademark note (`BR-D19`).

**Needs first**: `BR-01` (assets).

**Verification & done criteria**
- `pnpm build` succeeds with zero broken links and self-hosted fonts (no third-party font
  requests).
- Copy passes a factual check against `ph-composer-skp` (`README.md`, `STATUS.md`, `LICENSING.md`)
  so no unshipped feature or undecided sibling licence is claimed.
- Deployed live via GitHub Actions to `https://ph-composer.github.io`; verified visually at
  desktop and phone widths (`375 px` and `1280 px`), including Open Graph / social preview tags.

---

### BR-06. Custom domain purchase, DNS and HTTPS cutover

Dedicated stage to purchase the PH-Composer domain and switch `ph-composer.github.io` onto it,
mirroring `passivehousetools.com` (`BR-D18`).

**Scope**
- Check availability and purchase the domain (target: `ph-composer.com` / `www.ph-composer.com` or
  best available equivalent; DNS-only plan, no hosting plan).
- Configure DNS records mirroring `PH-Tools.github.io`:
  - `@` apex A records (`185.199.108-111.153`) -> GitHub Pages
  - `www` CNAME -> `ph-composer.github.io`
  - Reserve `docs` CNAME -> `ph-composer.github.io` (activated when Track 3's docs repo deploys)
- Add `public/CNAME` and update `astro.config.ts` `site` URL and canonical/OG URLs in
  `ph-composer/ph-composer.github.io`.
- Enable custom domain and **Enforce HTTPS** in GitHub Pages settings.
- Document the registrar, DNS record table, and renewal note in the site repo's `README.md`
  (matching `PH-Tools.github.io/README.md`).

**Needs first**: `BR-05` deployed on `ph-composer.github.io`.

**Done when**: Apex and `www` resolve over HTTPS with a valid certificate, redirect cleanly to the
canonical host, and serve the live landing page.

---

### BR-07. Links from PH-Tools

Add PH-Composer to `passivehousetools.com` (`PH-Tools/PH-Tools.github.io`) and
`docs.passivehousetools.com` (`PH-Tools/ph-docs`) as an independent project with its own outbound
link.

**Scope**
- Add a clear card/link pointing to the live custom-domain PH-Composer URL from `BR-06`.
- No shared navigation bar and no PH-Tools branding on the PH-Composer site (`BR-D11`).

**Needs first**: `BR-06` live on the custom domain.

**Done when**: Both PH-Tools sites link to the live PH-Composer domain and the links are verified.

---

## Track 3: Documentation suite, API reference and tutorials (deferred)

### BR-08. Dedicated documentation planning pass

**State**: `Requested` — intentionally held until Tracks 1 and 2 are complete (or Ed schedules a
dedicated docs-planning session). Do not author tutorials, split `PRODUCT.md`, or commit to a docs
framework before that session.

#### Questions the Track 3 planning session must resolve

1. **Docs framework & API auto-doc pipeline (`BR-O11`)**:
   - Mirror `PH-Tools/ph-docs` (`docs.passivehousetools.com`) with a separate docs hub repository
     deployed to `docs.<domain>` on GitHub Pages.
   - Starlight (`@astrojs/starlight`) is Markdown/MDX-based and does **not** auto-generate API docs
     from code out of the box.
   - PH-Composer's public API spans multiple surfaces: Ruby operations & JSON schemas
     (`docs/API_REFERENCE.md`), the local agent HTTP/JSON interface (`docs/AGENT_GUIDE.md`), and
     the Python HBJSON translator.
   - Decide between: (a) Astro/Starlight fed by a custom doc-generation script (like
     `PH-Tools/ph-docs` for `docs.passivehousetools.com`), (b) Sphinx / MkDocs Material with
     autodoc plugins (like Ladybug's `honeybee-core` module docs), or (c) a hybrid where prose
     guides and generated API reference sit together on `docs.<domain>`.
2. **Source of truth (`BR-O7`)**:
   - Whether how-to and reference pages stay in each product's `docs/` and are fetched at build
     time (as `PH-Tools/ph-docs` does nightly from spoke repos), while tutorials and conceptual
     explanations live in the docs repo.
3. **Content roadmap & beta vs post-beta scope**:
   - Which tutorials, task how-to guides, reference pages and explanations to write first, and who
     maintains them as the UI evolves.
4. **Video tutorial timing**:
   - Recording a walkthrough (in the style of the honeybee-ph series) only after Track 1 (`BR-03`)
     and the beta UI have settled, scripted from the written first-model tutorial.

#### Starting inventory for Track 3 (draft input from 2026-11-25)

Preserved from the initial scoping session as input for the Track 3 interview — not an authorized
deliverable list:

| Diátaxis kind | Purpose | Exists in `docs/` today | Candidate pages to plan in Track 3 |
| --- | --- | --- | --- |
| Tutorials | Learning by doing | None | Your first model (empty SKP to HBJSON); multi-segment building; windows and shading; mechanical systems; recorded video walkthrough |
| How-to guides | Reaching a goal | `HELP.md`, `SHADING.md`, `AGENT_ACCESS.md`, `API_QUICKSTART.md`, `USER_DATA.md`, `LIBRARY_PROVIDER_EXAMPLE.md`, task sections of `PRODUCT.md` | Split `PRODUCT.md` into one page per task; report a problem; set up a library |
| Reference | Looking something up | `API_REFERENCE.md`, `AGENT_GUIDE.md`, `LIBRARY_FILE_FORMAT.md`, `LICENSING.md` | Auto-generated API/operation/schema reference; public glossary from `context/UBIQUITOUS_LANGUAGE.md`; export findings; panel reference |
| Explanation | Understanding why | None public | Why the SKP file owns the model; why library records are copied, not linked; what HBJSON is and what happens after export; how contributions plug in |

Contributor material (`DEVELOPMENT.md`, `DCO.md`, `SECURITY.md` and `context/`) stays in the
repository and is linked from the site, not copied.
