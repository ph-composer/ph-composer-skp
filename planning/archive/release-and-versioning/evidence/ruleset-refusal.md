# Tag ruleset refusal without a bypass

DATE: 2026-12-07
STATUS: Pass

Ruleset `28937915`, "Tags: admins only" (target tag, include `~ALL`, rules creation, update and
deletion, enforcement active). No second account was available, so the test removed the ruleset's
two bypass entries (organization admins and the repository admin role) for about a minute, with
Ed's approval, and acted as the admin account, which then had no bypass.

| Attempt | Answer |
| --- | --- |
| `git push origin main:refs/tags/rv-ruleset-probe-new` | Rejected: "GH013: Repository rule violations found ... Cannot create ref due to creations being restricted." |
| `POST /repos/ph-composer/ph-composer-skp/releases` with a new `tag_name` and `target_commitish` `main` (the route the release form uses to create a tag) | HTTP 422: "pre_receive Repository rule violations found. Cannot create ref due to creations being restricted." and "Published releases must have a valid tag". No release was created |
| `git push origin :refs/tags/rv-ruleset-probe-del` (a tag pushed beforehand with the bypass) | Rejected: "GH013 ... Cannot delete this tag" |

The bypass entries were then restored from the saved ruleset; its name, enforcement, conditions,
rules and bypass entries read back identical to before. The probe tag was deleted with the bypass
("Bypassed rule violations"), no probe tag remains, and the release list was unchanged
(`0.2.0a1` latest, `0.1.0` pre-release).

An account with write access has no bypass, so it meets the same refusals.
