# Stage Z1-02: Remove Ruby and JS Zone schema 1 compatibility

DATE: 2026-12-09
STATUS: Merged to main
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Objective

Remove Zone schema 1 storage, stamps, `legacy:` adoption, wholly-legacy Model mode, cross-feature
v1 guards, panel JS v1 branches, `zones.update` string-writer `adapt_values`, and the dead
`LegacyPublication` hook in `tools/hostkit/interaction_probe.rb`.

## Deliverables

1. Remove Zone schema 1 from `src/ph_composer/features/zones/` (`zone/schema.rb`, `options/adoption.rb`, `options/definitions.rb`, `options/operations.rb`, `zone/export.rb`, etc.) while keeping Zone schema 2 (`__test_project__/*.skp` upgrade-on-write example), cross-Model `copied:` adoption, and `zones.update_field` name resolution (`Options.existing_name`).
2. Remove `zones.update` `adapt_values` (`INPUT_VALUES` becomes `MEMBERSHIP_VALUES`) and bump `API::MINOR` in `src/ph_composer/shell/api.rb`.
3. Remove cross-feature schema-1 / wholly-legacy guards in `certification/`, `mechanical/`, `programs/`, and `spaces/`.
4. Remove panel JS v1 branches and fix `serves.js` copied-Segment grouping; refresh panel manifest and runtime manifest.
5. Remove the dead `LegacyPublication` hook in `tools/hostkit/interaction_probe.rb`.
6. Remove the legacy/v1-specific tests kept through `Z1-01`.
7. Update `context/CONTRACTS.md`, `context/AGENT_INTERFACE.md`, and regenerate `docs/API_REFERENCE.md` / `src/ph_composer/agent_access/guide.md` (`make fixtures`).

## Acceptance

- `make ci`, `make runtime-check`, and `make hostkit-test` pass.
