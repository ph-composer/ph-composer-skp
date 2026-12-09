# Remove pre-alpha Zone schema 1 and section v1 compatibility

DATE: 2026-12-09
STATUS: In progress
AUTHOR: Ed May, BLDGTYP
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

Follow-up implementation to the compatibility audit in #690.

No public build (`v0.1.0`, `v0.2.0a1`–`v0.2.0a4`) writes Zone schema 1 or legacy Zone export rows.
Under the alpha compatibility policy (2026-12-07), this packet removes pre-alpha Zone schema 1 and
section v1 compatibility paths across tests, fixtures, Ruby/JS, and Python so every exported Zone
carries a managed `building_segment_id` and `building_segment_export_identifier`.

## Read order

1. [PLAN.md](PLAN.md): scope (removed vs. explicitly kept), stage map (`Z1-01` through `Z1-04`), and verification criteria.
2. [STATUS.md](STATUS.md): packet ledger, stage states, and observed gate/test evidence.
3. Stage briefs under `phases/`:
   - [Z1-01: Migrate test fixtures and helpers](phases/z1-01-migrate-test-fixtures.md)
   - [Z1-02: Remove Ruby and JS v1 compatibility](phases/z1-02-remove-ruby-js-v1-compat.md)
   - [Z1-03: Remove Python v1 compatibility](phases/z1-03-remove-python-v1-compat.md)
   - [Z1-04: Closeout and archive](phases/z1-04-closeout-archive.md)
