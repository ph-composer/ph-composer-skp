# Release and versioning: behavior contract

DATE: 2026-12-07
STATUS: In progress (bound to RV-D01 to RV-D08; packet authorized 2026-12-07; RV-01 to RV-03 complete 2026-12-07; RV-04 implemented on branch 2026-12-07, host case RV03 owed; RV-05 after the conference)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

## Goal

Every public build of PH-Composer is produced the same way, carries a version that says what it
is, can be downloaded from one address that never changes, and tells its user honestly what was
tested and what may break. One person can release, and a release takes one request.

## What was found on 2026-12-07

| Finding | Evidence |
| --- | --- |
| One release exists, `v0.1.0`, built and uploaded by hand on 2026-12-05 and flagged pre-release. Two downloads. | `gh release view v0.1.0`; [project status](../../../STATUS.md#releases) |
| There is no release workflow. `ci.yml` tests pull requests and pushes to `main`. | `.github/workflows/` |
| The version is hand-copied: the loader (`src/ph_composer.rb`), `docs/HELP.md`, the status release table, and five places in the site's `src/pages/index.astro`. | grep on both repositories |
| `GET /repos/ph-composer/ph-composer-skp/releases/latest` returns 404. GitHub's "latest release" skips a release flagged pre-release, so no permanent download link works today. | `gh api`, 2026-12-07 |
| The build is deterministic and CI can produce it: fixed zip timestamps, sorted entries, the pinned runtime tracked in git, and `ph_composer/build.json` recording a digest of the shipped files and the source commit. | `tools/rbz/build.py`, `src/ph_composer/core/build_identity.rb` |
| The extension's dialogs reach no network, and the panel's content policy forbids it. Ruby opens loopback sockets only (the agent listener and the runtime's asset server) and hands links to the browser; a library provider a user configures may connect to its own service. PH-Composer itself sends nothing to an address of ours today. | [Panel rules](../../../../context/TECH_STACK.md#panel); grep of `src/ph_composer` for socket and HTTP use |
| On an unsupported host nothing warns at load. `SupportReport` computes "SketchUp 2023 or later on macOS" and Help & Diagnostics shows the verdict. Only SketchUp 2026 on macOS is tested. | `src/ph_composer/shell/support_report.rb` |
| Before the tag rule of `RV-D06`, any account with write access could push a `v*` tag. Three accounts have access: one admin, one write, one read. | `gh api .../collaborators`, 2026-12-07 |
| Write access also lets an account create, edit and delete releases, and the repository's immutable-releases setting is off, so a published release's asset can be replaced. | GitHub's [managing releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository); `gh api .../immutable-releases`, 2026-12-07 |
| A record stored at another schema version than the installed kind is reported as a validation problem and is not rewritten. | `src/ph_composer/core/records/record_kind.rb` |
| `0.2.0a1` sorts above `0.1.0` and below `0.2.0`, and `a2` below `a10`, under `Gem::Version` on Ruby 2.7.2 and 3.2.2. It passes the diagnostics version pattern. | run on 2026-12-07; `Diagnostics::VERSION_TEXT` |

### SketchUp's Extension Manager

| Question | Answer | Confidence |
| --- | --- | --- |
| Does it install our `.rbz`? | Yes: Extension Manager > Install Extension. SketchUp shows a trusted-source warning for an extension from outside its own store. | Documented by SketchUp, and used for `v0.1.0` |
| Does it offer updates for an `.rbz` installed from a file? | No. Extension Manager's Manage tab shows PH-Composer's Update button disabled. The Ruby API describes an extension's `id` and `version_id` as Extension Warehouse identifiers. | Measured on 26.1.188, 2026-12-07 ([evidence](evidence/rv-05-install-over.md)) |
| Does installing over an older build remove files the new build no longer ships? | No: it extracts the archive over the folder, and a left `.rb` loaded on the next start. Uninstall removes the whole folder. The Ruby API has no `SketchupExtension#uninstall`. | Measured on 26.1.188, 2026-12-07 ([evidence](evidence/rv-05-install-over.md)) |
| Does an unsigned extension load? | Under the "Unrestricted" loading policy, yes. Under "Identified Extensions Only" it does not load. An older copy of SketchUp's help names "Unrestricted" as the default; the current page does not state a default. | Partly documented |
| Can an `.rbz` be signed without publishing it? | SketchUp documents an Extension Signing Portal separate from publication. It is a manual upload under a developer account. | Documented; not tried |

Sources: SketchUp Help, [Managing extensions](https://help.sketchup.com/en/extension-warehouse/managing-extensions),
[Extensions loading policy](https://help.sketchup.com/en/extensions-loading-policy) and
[Extension encryption and signing](https://help.sketchup.com/en/extension-warehouse/extension-encryption-and-signing);
the Ruby API's [SketchupExtension](https://ruby.sketchup.com/SketchupExtension.html); GitHub's
[latest release](https://docs.github.com/rest/releases/releases#get-the-latest-release) endpoint.

The upgrade risk follows from the third row. `extension.rb` required every `.rb` file under the
foundation directories, so a file a later build deleted or renamed still loaded from an older
install left in place. Since `RV-05` a package loads only the Ruby files its `build.json` lists
and Help & Diagnostics names the others.

## Contract

### 1. Version scheme

- A version is `MAJOR.MINOR.PATCH` with an optional pre-release suffix: `aN` for alpha, `bN` for
  beta, `rcN` for a release candidate. `N` starts at 1 and has no leading zero.
- The project is in alpha. The next public build is `0.2.0a1`, because `0.1.0` is already
  published. Each public build after it raises `N`: `0.2.0a2`, `0.2.0a3`. The base `0.2.0` names
  the release the series leads to and does not move during the series.
- A published version is never rebuilt or reused. A fix ships under the next number.
- The git tag is `v` followed by the version, exactly: `v0.2.0a1`.

### 2. Where the version lives

- `PhComposer::VERSION` in `src/ph_composer.rb` is the only place the version is written.
- Everything else reads it or links to a release: Extension Manager, Help & Diagnostics, support
  reports, the agent interface, diagnostics records and the feedback payload already read the
  constant.
- `docs/HELP.md`, `README.md` and the site carry no version. They point at the permanent link
  (section 4) and at Help & Diagnostics for the installed version.
- `planning/STATUS.md` keeps its release table. It is a record of past releases, one row each.
- A build made from a commit that is not a release tag keeps reporting the last version with its
  own build digest and commit. Only the release workflow produces a published build.

### 3. Who can release

- A release starts with a `v*` tag. A GitHub ruleset allows only repository admins and
  organization owners to create, move or delete a `v*` tag (`RV-D06`). That limits who can
  start the release workflow.
- It does not limit who can publish. An account with write access can still publish or delete
  a draft, create a release by hand on a tag of another name, which GitHub could then treat as
  "latest", and replace the asset of a published release. Whether to close those is `RV-Q3`.
- The workflow's token writes releases for that workflow only. It needs no stored secret.

### 4. What a release is

- A GitHub release named `PH-Composer <version>` on tag `v<version>`, with one asset named
  `ph_composer.rbz`. The fixed asset name is what makes the permanent link work.
- Alpha releases are not flagged pre-release on GitHub (`RV-D02`), so the newest one is GitHub's
  "latest". The permanent download link is
  `https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz`, and
  `https://github.com/ph-composer/ph-composer-skp/releases/latest` is its notes.
- The notes come from a template tracked in the repository, followed by GitHub's generated list
  of pull requests merged since the previous tag. The template's sections, in order:
  1. **Install**: Extension Manager > Install Extension, then restart SketchUp.
  2. **Upgrade**: uninstall the old build in Extension Manager, restart SketchUp, then install.
  3. **Tested on**: "Tested only on macOS with SketchUp 2026." with the exact SketchUp build, and
     a sentence that Windows and other SketchUp versions are not yet verified.
  4. **Model compatibility**: either "Opens models from `<version>` and later." or what breaks
     and what to re-enter.
  5. **Build**: the version, the `build.json` digest, the source commit and the SHA-256 of the
     asset.

### 5. The release procedure

The runbook in [the development guide](../../../../docs/DEVELOPMENT.md) is the working copy of
this procedure once `RV-01` lands.

1. **Bump pull request.** It changes `VERSION` and nothing else that states a version. It merges
   when the CI gate is green.
2. **Tag.** `v<version>` on that merge commit, pushed by an admin.
3. **Release workflow**, triggered by the tag. It stops unless the tag equals `v` + `VERSION` and
   the tagged commit is on `main`. It runs `make ci`, `make rbz` and `make rbz-check`, computes
   the SHA-256, and creates a **draft** release with the asset and the notes.
4. **Host check** on the asset the workflow built, not a local build. With the development
   bridge uninstalled: download the draft's asset, confirm its `build.json` digest and commit
   match the workflow's output, install it in SketchUp, confirm Help & Diagnostics shows the
   version and digest, open the panel and run one HBJSON export. The package digest is compared
   rather than the archive's SHA-256, because the digest covers file contents and does not
   depend on the machine's zip output.
5. **Publish.** The draft is published, not flagged pre-release, and marked "latest"
   explicitly (`gh release edit --draft=false --latest`), because the version is not in the form
   GitHub orders by itself. The permanent link is fetched and its digest checked. A row is added to the status release table with the host check.

When a step fails:

| Failure | What happens |
| --- | --- |
| The workflow fails | Nothing is published. The tag is deleted by an admin, the cause is fixed on `main`, and the same version is tagged again. A version that was never published may be retagged. |
| The host check fails | The draft and the tag are deleted. The fix merges, and the same version is tagged again. |
| A defect is found after publishing | The release stays. The fix ships as the next version. |
| The workflow is unavailable | The release is cut by hand with the same `make` targets and `gh release create`, and the status row says so. |

### 6. Install and upgrade, as the user meets them

- **Install**: download from the permanent link, then Extension Manager > Install Extension, then
  restart SketchUp.
- **Upgrade**: uninstall the old build first, restart, then install. `RV-05` measured that
  installing over an older build leaves its files, so this wording stands. The guarded loader
  keeps such files from loading and Help & Diagnostics lists them, with the same three steps.
- Help, the release notes and the site say the same thing in the same words.

### 7. The alpha policy, as the user reads it

- **Platform**: "Tested only on macOS with SketchUp 2026." Help, the README, the release notes
  and the site use this sentence. The loader's description changes from "Development build." to
  name the alpha.
- **Model compatibility**: an alpha may not open models made in an earlier alpha. Each release's
  notes say which earlier builds' models it opens. Migrations begin with the first beta.

### 8. Update notice

- Help & Diagnostics gets a **Check for updates** button. Nothing is requested until the user
  clicks it.
- A click sends one request from Ruby, never from the panel, so the panel's no-network policy
  holds. The request carries no identifier, no Model data and no installed version.
- The answer is one of: "You have the newest build, `<version>`.", "`<newer>` is available. You
  have `<version>`." with the download link and the release notes link, or "Could not check.
  Open the releases page." with that link.
- It reads `https://ph-composer.com/latest.json` (`RV-Q1`), which the site writes from GitHub's latest
  release. The answer needs `schema` 1 and a `version` in the section 1 scheme; anything else, any
  status but 200, or no answer within 15 seconds reads as "Could not check". Every link is a constant of
  the extension, never taken from the response.
- There is no automatic or scheduled check.

## Acceptance outline

Offline: a test that `VERSION` matches the scheme; workflow logic that refuses a mismatched tag;
`make ci` on every stage. Host: the release procedure's step 4 on each release, plus the cases
below when their stages land.

| Case | Stage | Verifies |
| --- | --- | --- |
| `RV01` | `RV-02` | The CI-built asset installs bridge-free, reports its version and digest, opens the panel and exports HBJSON |
| `RV02` | `RV-02` | The permanent link serves the published asset, matched by digest |
| `RV03` | `RV-04` | Check for updates reports newest, newer-available and could-not-check, and sends nothing before the click |
| `RV04` | `RV-05` | Installing a build over one that shipped an extra `.rb` file: what Extension Manager leaves, and that the guarded loader ignores it and reports it |
