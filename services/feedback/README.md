# PH-Composer feedback relay

The Worker accepts `POST https://feedback.bldgtyp.com/v1/submit` from SketchUp and sends
plain-text email through [Resend](https://resend.com/docs/api-reference/emails/send-email).
The Worker runs separately from the extension package and has no runtime package dependencies.

## Request and response

Send UTF-8 `application/json`, optionally with `charset=utf-8`, without compression. SketchUp
sets `Origin` to the target's own origin. Native callers can also omit it. The Worker allows no
cross-origin browser access. The client may send `X-PH-Composer-Version` for compatibility.
The validated context in the body supplies the version shown in the email.

```json
{
  "schema_version": 1,
  "category": "bug",
  "message": "The feedback button was hard to find.",
  "reply_to": "reader@example.com",
  "context": {
    "product": "PH-Composer",
    "version": "0.2.0a1",
    "build": "cfbaf049c43d",
    "commit": "abc1234",
    "sketchup": "26.1.188",
    "platform": "macOS",
    "ruby": "3.2.2",
    "supported_host": true,
    "active_tab": "assemblies",
    "incident": "PHC-3FA9C1"
  },
  "diagnostics": null
}
```

- Categories are `general`, `bug`, `idea` and `question`. A message must contain non-whitespace
  text and can have up to 10,000 Unicode code points. The request body limit is 320 KiB after JSON
  encoding, including escape sequences.
- Omit `reply_to`, `active_tab` or `incident`, or set them to `null`, when unavailable. `reply_to`
  takes a single bare ASCII email address. Use `null` for `commit` when it is unrecorded.
- Use `diagnostics: null` unless the user chooses to attach the previewed SupportReport. A
  diagnostic string must be nonempty and at most 256 KiB in UTF-8. It arrives as
  `ph-composer-diagnostics.txt` with the same UTF-8 bytes. Before starting a request, the client
  checks both the capture bytes, including the header, and the final encoded JSON. If the attachment
  or request exceeds its limit, the user can keep the draft and submit without diagnostics.

| HTTP status | Response | Meaning |
| --- | --- | --- |
| `202` | `{"ok":true,"id":"fb_…"}` | Resend accepted the email. The ID also appears in the email. |
| `400` | `{"ok":false,"code":"invalid_request"}` | The request failed validation, including either byte limit. |
| `429` | `{"ok":false,"code":"rate_limited"}` | Wait at least the number of seconds in `Retry-After`. |
| `503` | `{"ok":false,"code":"unavailable"}` | The relay is disabled, misconfigured, or delivery failed. |

Cloudflare's `CF-Connecting-IP` supplies the per-IP rate-limit key. Each IP can make five
validated attempts per rolling 15 minutes and twenty per rolling 24 hours. The relay also limits
delivery attempts across all addresses to twenty per rolling 24 hours to bound its use of the
shared Resend account. Requests reserve an IP slot first. If the shared budget refuses a request,
its IP slot still counts. A failed call to Resend consumes slots in both windows.

Connect clients directly to the custom domain and avoid placing another same-zone Worker in the
request path. Leave Cloudflare's Pseudo IPv4 header overwrite disabled. The relay returns `503`
when the connecting address is unavailable. [Cloudflare request headers](https://developers.cloudflare.com/fundamentals/reference/http-headers/#cf-connecting-ip)

Each rate-limit Durable Object holds at most twenty timestamps at a time under an opaque ID.
Alarms remove expired timestamps. Worker observability is disabled and the Worker writes no
request logs. Resend and the destination mailbox process the email and any attachment. Each
submission makes one Resend call with an eight-second timeout. A manual retry after an ambiguous
timeout can send a second email if Resend accepted the first call.

## Local checks

From the repository root, run `node --test services/feedback/feedback_test.mjs`. The tests use
synthetic feedback and a stub mail provider. They make no network calls.

## Deployment configuration

Run Wrangler from this directory. The tracked configuration disables submissions, workers.dev,
preview URLs, and observability. The custom hostname needs an active Cloudflare zone. The
approved sender domain also needs verification in Resend. [Cloudflare custom domain setup][custom-domain]

| Binding | Purpose |
| --- | --- |
| `FEEDBACK_ENABLED` | Set to the string `true` to accept submissions. The default `false` answers `503`. |
| `FEEDBACK_FROM` | One Resend-verified sender address. The default is `feedback@ph-composer.com`. |
| `FEEDBACK_TO` | The one destination mailbox. The default is `phtools@bldgtyp.com`. |
| `RESEND_API_KEY` | Worker secret. Use a Resend key scoped to sending from the configured domain. |
| `RATE_LIMITER` | SQLite-backed Durable Object namespace. Its `v1` migration creates the class. |

Set `RESEND_API_KEY` in the Worker's secret settings. For a deployment with different routing,
use a Wrangler configuration beside `feedback.mjs` with the supported hostname in `routes` and
the verified addresses in `vars`. Keep the rate-limit binding and its migration in that
configuration. If the hostname changes, the Ruby client must point to the new URL. Override the
sender or mailbox alone with Wrangler's `--var FEEDBACK_FROM:…` or `--var FEEDBACK_TO:…` when
deploying. Set `--var FEEDBACK_ENABLED:true` explicitly on each enabled deployment. To disable
submissions, deploy with `FEEDBACK_ENABLED:false` or change that variable in the Worker settings.

[custom-domain]: https://developers.cloudflare.com/workers/configuration/routing/custom-domains/
