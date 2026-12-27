# Brand and public documentation: decisions

DATE: 2026-11-28
STATUS: Scoped. BR-D1 to BR-D20 decided by Ed (2026-11-25, 2026-11-28, and 2026-12-07). All Track 1 and Track 2 gates are resolved; only Track 3 planning items remain open.
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613) for Tracks 1 and 2, closed; [#1014](https://github.com/ph-composer/ph-composer-skp/issues/1014) for Track 3

Decisions `BR-D1` to `BR-D12` were made by Ed on 2026-11-25 while reviewing boards on a private
Design canvas (files under [mockups/canvas/project/](mockups/canvas/project/)). Decisions `BR-D13`
to `BR-D19` were made by Ed on 2026-11-28 while restructuring the plan into three tracks and
closing the Track 1 and Track 2 gates.

## Decided

### BR-D1. The mark is "Lift"

A stack of blocks in isometric view: pale blocks with windows on a slab, and one coloured block
held just above its place. It says that a foundation exists and the next piece is being added.
At a glance the raised block over the stack also reads as a tree, which Ed liked. "Lift" is a
working name for the mark, not a public one. Board: `T-LiftBrand.dc.html`.

### BR-D2. Small sizes drop the windows

At 24 px and below the mark is drawn without windows. 24 px is the size users see most, in the
SketchUp toolbar. Board: `S-LiftNatural.dc.html`.

### BR-D3. A product is told apart by the colour of the lifted block

The suite mark carries a green block. A product keeps the whole mark and changes only that block's
colour, and its name under the wordmark takes the same colour. Product assignment is settled in
`BR-D14`.

### BR-D4. Palette

| Name | Hex | Use |
| --- | --- | --- |
| White | `#f6f3ec` | Blocks, page tint |
| Maple | `#d9a66b` | Blocks, panels |
| Deep maple | `#c68a4e` | The slab, rules |
| Green | `#b8d430` | The lifted block; bright brand accent |
| Orange | `#f2691e` | Second accent; the crane; SketchUp product block |
| Espresso | `#33261d` | Text, dark grounds, in-app structure |

Ed asked for natural tones built on white, maple and green, and kept orange and espresso from a
second variation. Boards: `S-LiftNatural.dc.html`, `T-LiftBrand.dc.html`.

### BR-D5. Text on orange is white, on a deeper orange

Ed found dark text on orange hard to read. A button or any other orange ground that carries text
uses `#c8500e` with white text; white on `#f2691e` is too faint at button size. Orange used as
text on white is `#b84a0c`. The mark keeps `#f2691e`.

### BR-D6. The splash illustration is the mark with a crane

An orange tower crane holds the green block over the stack. It is for the splash screen, the site
hero and docs covers. Orange was chosen over white, yellow and espresso because it reads on light
and dark grounds and adds no colour. The lifting straps meet the block partway in from its
corners. Board: `U-CraneSplash.dc.html`.

### BR-D7. Web, docs and tutorials use Figtree with DM Mono

Chosen over IBM Plex Sans, Space Grotesk with Inter, Zilla Slab with Source Sans 3, and Open Sans.
Both are free Google Fonts and can be self-hosted. Headlines and the wordmark are set at weight
700. Board: `W-TypeBrand.dc.html`.

### BR-D8. The SketchUp panel keeps the system font

The panel stays on the operating system's font so it reads as part of SketchUp. Read from the
stylesheets bundled in SketchUp 2026 for macOS: its own HTML panels declare Open Sans with a
system-font fallback. That SketchUp's native menus and trays use the system font is assumed from
how native macOS and Windows controls behave; it was not measured. Board: `V-TypeInApp.dc.html`.

### BR-D9. In the panel, large fills are SketchUp's greys and brand colour is a highlight

- Table headers, checked and selected rows, group rows and disabled controls use the greys
  SketchUp's own HTML panels use (`#f3f3f7` fills, `#e0e1e9` rules/borders, `#4a4d57` header ink,
  `#6a6e79` muted ink, `#c9cdd2` control borders).
- Espresso (`#33261d`) carries structure: the active tab, links and the primary button.
- Green appears on small chosen-state elements: contrast-safe green (`#7d9415` in the mockup) for
  checkboxes and chosen states.
- Errors stay red and warnings stay amber (refined by `BR-D17`); brand orange is reserved for
  non-error highlights.

The panel's present teal accent (`#075360`, `#064550`, `#e3eff1`) is retired by this rule. Boards:
`X-InAppColour.dc.html`, `Y-HeaderBar.dc.html` (treatment 2).

### BR-D10. No mascot and no pixel art

A beaver and three other illustrated characters were drawn and dropped: Ed judged a mascot wrong
for a technical product. A pixel-art version of the crane scene was also dropped because it does
not read at small sizes. It did lead to the block stack. Boards: `D-Beaver.dc.html` to
`K-BeaverSystem.dc.html`, `Q-PixelCrane.dc.html`.

### BR-D11. Keep a visible distance from Phius and from PH-Tools

PH-Composer is not part of Phius and must not be mistaken for it. The palette has no teal and no
navy, which are the core of the Phius identity, and the type is not Greycliff. The green echoes
the hi-vis accents common on construction sites. The brand also avoids PH-Tools' teal and magenta
and its Outfit typeface, so the two read as separate projects.

### BR-D12. Voice

Plain, direct and inviting. The product is free and open source, it is a foundation, and other
people are asked to build on it. Draft lines, not final copy:

- "Model passive buildings in SketchUp."
- "The ground floor is in. Bring the next block: a feature, a library provider or an exporter."

Any claim on the site must match the repository. In particular, do not describe the whole suite
as free and open source while a sibling product is private or its licence is undecided.

### BR-D13. Separate app re-skin, landing page, and rich documentation into three tracks (2026-11-28)

Ed split the original flat `BR-01` to `BR-09` list into three tracks:
1. **Track 1**: Brand assets and the SketchUp app re-skin (`BR-01` to `BR-04`).
2. **Track 2**: Standalone public landing page, custom domain cutover, and outbound links from
   PH-Tools (`BR-05` to `BR-07`) — landing page only, no docs framework locked in yet.
3. **Track 3**: Detailed documentation, API auto-doc reference, tutorials and video (`BR-08`) —
   held for its own dedicated planning and content-architecture session.

### BR-D14. Product colours (closes `BR-O1`, `BR-O10`; 2026-11-28, updated 2026-11-30)

- Suite mark and default PH-Composer for SketchUp icon: green (`#b8d430`) — updated 2026-11-30
  by Ed so the flagship SketchUp extension carries the green lifted block, with the 64 px crane
  illustration (`crane.svg`) on blank/empty screens.
- Orange (`#f2691e`) remains the crane steel accent and is retained in `ph-composer/brand` as an
  alternate product colour.
- Defer assigning a second product's colour until that product exists. `lift_mark.py` still takes a
  product-colour argument so future products plug in cleanly.

### BR-D15. White blocks stay as-is; use a tinted ground on pure white (closes `BR-O4`; 2026-11-28)

Keep the mark's white block tones as drawn. Whenever the mark sits on a pure `#ffffff` web page,
place it on a warm tinted ground (`#f6f3ec`) or a subtle framed surface so the top faces remain
legible.

### BR-D16. Brand assets live in `ph-composer/brand` (closes `BR-O5`; 2026-11-28; superseded by `BR-D21`)

Create a dedicated suite-level repository `ph-composer/brand` (mirroring `bldgtyp/bt-branding`) to
hold `lift_mark.py`, master SVGs/PNGs, wordmark lockups, web favicons/social previews, CSS brand
tokens, and `BRAND_USAGE.md`. Each product repository (such as `ph-composer-skp`) vendors only the
compiled icon/image files it ships.

### BR-D17. Errors stay red and warnings stay amber in the panel (closes `BR-O3`; 2026-11-28)

Keep red (`#a43a2d`, surface `#fff0ed`) for errors and amber (`#a45d05`, surface `#fff0c2`) for
warnings in `src/ph_composer/html/base.css`. Reserve brand orange for non-error highlights so
errors and warnings never visually collide.

### BR-D18. Mirror PH-Tools web architecture on GitHub Pages with a dedicated custom-domain step (closes `BR-O6`; 2026-11-28)

Follow the exact operational pattern of `PH-Tools/PH-Tools.github.io` (`passivehousetools.com`)
and `PH-Tools/ph-docs` (`docs.passivehousetools.com`):
- **Landing page**: `ph-composer/ph-composer.github.io`, built with Astro 5 + `pnpm` and deployed
  to GitHub Pages via GitHub Actions (`actions/deploy-pages`).
- **Custom domain**: Purchase a dedicated domain (e.g. `ph-composer.com` / `www.ph-composer.com`
  or similar, depending on availability) and wire DNS (`@` A records, `www` CNAME, `public/CNAME`,
  HTTPS enforcement) as its own dedicated stage (`BR-06`).
- **Docs subdomain**: Reserve `docs.<domain>` for Track 3's separate docs hub repository on GitHub
  Pages (parallel to `PH-Tools/ph-docs`).

### BR-D19. Standard open-source trademark note (closes `BR-O9`; 2026-11-28)

Code is licensed `AGPL-3.0-or-later`. The "PH-Composer" name and official mark remain reserved for
official releases: forks must rename themselves, and third-party extensions/library providers may
use nominative phrasing ("for PH-Composer"). Record this in `ph-composer/brand` (`BRAND_USAGE.md`)
and state/link it in the landing page footer.

### BR-D20. Adopt "Open Floorplan" mark (supersedes `BR-D1`, `BR-D2`, `BR-D15`; closes `BR-O2`; 2026-12-07)

Replaced the 8-cube isometric "Lift" mark with the **Open Floorplan** mark (`floorplan_mark.py` in
`ph-composer/brand`): two L-shaped architectural walls (Espresso `#33261d` and Maple `#d9a66b`) plus
a green corner module (`#b8d430`; alternate orange `#f2691e`) framing white/paper purely as
negative space. Solves 16 px – 24 px toolbar/favicon legibility without needing a separate
small-size windowless variant (`BR-D2`), eliminates white-on-white silhouette loss without a tinted
backing (`BR-D15`), and gives a true solid 1-color silhouette (`mark-mono.svg`, `mark-mono-dark.svg`;
closes `BR-O2`). The alpha crane illustration (`crane.svg` in the app empty state and
`crane-construction.webp` on the landing page) stays in place while PH-Composer is in alpha.

### BR-D21. The brand kit and the design system share one public repository (supersedes `BR-D16`; 2026-12-07)

The brand kit and the panel design system live together in
[`ph-composer/ph-composer-design-system`](https://github.com/ph-composer/ph-composer-design-system), so contributors and their agents find them in one
public place. `ph-composer/brand` was imported under `brand/` with its history; it stays as it was
and its README points to the new home. The design system moved there from the private claude.ai
Design System artifact, which remains an optional mirror for the owner. Product repositories still
vendor only the compiled files they ship. `BR-04` now syncs that repository.

Refined the same day ([ph-composer-design-system#1](https://github.com/ph-composer/ph-composer-design-system/pull/1)): the brand folds into the design
system itself. `design-system/tokens.json` is the one token source for the panel and the brand: the
`phc-*` palette sits beside the panel tokens, panel colours that are brand colours are aliases of it
(`interaction-highlight` is `phc-espresso`), and the mark generator reads its colours from it. The
usage guide is `design-system/brand.md`, the assets `design-system/assets/`, the generator
`tools/brand/`. The separate `tokens/brand.css` is retired; web pages vendor the generated
`design-system/tokens.css`, with the web fonts as `--font-web` and `--font-web-mono`.

## Tried and set aside

| Direction | Outcome |
| --- | --- |
| Strata (flat stacked bands), Score (blocks on a staff), Open Grid (tiles with one open) | Judged generic. Strata's foundation idea and Open Grid's colour-per-product idea carried into Lift. |
| Hi-vis palette (orange, lime, slate on charcoal) | Liked, then replaced by the natural palette; its orange and green stayed. |
| Brick wall, building elevation and flat crane marks | Set aside in favour of the isometric stack. |
| Single-colour marks (solid, tone, line) | Removed from the brand board as not working yet (`BR-O2`). |

## Resolved (historical open items)

| ID | Topic | Resolution |
| --- | --- | --- |
| `BR-O1`, `BR-O10` | Product colours & palette capacity | `BR-D14` (2026-11-28) |
| `BR-O3` | Orange vs red for panel errors | `BR-D17` (2026-11-28) |
| `BR-O4` | White blocks on pure white | `BR-D15` (2026-11-28) |
| `BR-O5` | Where brand assets live | `BR-D16` (2026-11-28) |
| `BR-O6` | Site repo, hosting & custom domain | `BR-D18` (2026-11-28) |
| `BR-O8` | Panel recolour vs Phase 7 CSS edits | Resolved 2026-11-28: Phase 7 is complete and archived (`archive/phase-07-mechanical/`). |
| `BR-O9` | Name and mark usage policy | `BR-D19` (2026-11-28) |
| `BR-O2` | One-colour mark | `BR-D20` (2026-12-07): Open Floorplan `mark-mono` / `mark-mono-dark` |

## Open (deferred to Track 3 planning pass)

No open questions gate Track 1 or Track 2. The remaining items wait for Track 3's dedicated
planning session (`BR-08`):

- **BR-O7. Where documentation is authored.** Keeping how-to and reference docs in each product's
  `docs/` (pulled at build time, like `PH-Tools/ph-docs` fetching from spoke repos) vs authoring
  in the docs repository.
- **BR-O11. Docs framework and API auto-doc pipeline.** Whether to use Astro/Starlight (Markdown/MDX
  only, paired with a generated-Markdown pipeline for Ruby operations/schemas, the agent HTTP API,
  and Python/HBJSON) or another docs engine with native API autodoc. Reference points Ed flagged on
  2026-11-28: the custom Python docs script in `PH-Tools.github.io` / `PH-Tools/ph-docs`
  (`docs.passivehousetools.com`) and Ladybug's `honeybee-core` auto-generated module docs
  (`ladybug.tools/honeybee-core/docs/modules.html`).
