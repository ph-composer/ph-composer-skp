# RV-04: `Sketchup::Http::Request` GET probe

DATE: 2026-12-07
STATUS: Measured; the design of Check for updates rests on it

SketchUp 2026 (26.1.188) on macOS, Ruby 3.2.2, through the development bridge, PH-Composer `0.2.0a1`
installed. The probe scripts, the raw results and the loopback server that never answers are in
gitignored `_private/host/rv-04/`. This note replaces the feedback packet's gate `FB-G1` for the GET
half only; a POST was not run.

## Procedure

One bridge eval started six GET requests, each request object held in a global so none could be
collected while pending, and a 0.1 s repeating `UI.start_timer` counted ticks. A second eval read the
results.

## Results

| Target | Callback after | `status_code` | `Request#status` |
| --- | --- | --- | --- |
| `https://ph-composer.com/` | 0.239 s | 200, body 9292 bytes | 1 `STATUS_SUCCESS` |
| `https://ph-composer.com/rv04-probe-not-found.json` | 0.324 s | 404, body 3660 bytes | 4 `STATUS_FAILED` |
| `https://rv04-probe.invalid/latest.json` (no DNS) | 0.193 s | 0, empty body | 4 |
| `https://self-signed.badssl.com/` | 0.896 s | 0, empty body | 4 |
| `https://expired.badssl.com/` | 1.442 s | 0, empty body | 4 |
| `http://127.0.0.1:47811/hang` (accepts, never answers) | no callback in 104 s | none | 2 `STATUS_PENDING` |

- `start` returned after 0.001 s. Every callback ran on the main thread.
- The timer kept ticking throughout (76 ticks by 7.8 s, 1012 by 104 s): a request does not block
  the main thread.
- TLS is verified. A self-signed or expired certificate fails like an unreachable host, status 0.
- A 404 delivers its body; only `status_code` tells it from a success.
- `response.headers["Content-Type"]` read nil for every response.
- There is no timeout: the hanging request was still `STATUS_PENDING` after 104 s. `Request#cancel`
  set status 3 `STATUS_CANCELED` and ran no callback.
- Status constants: `STATUS_UNKNOWN` 0, `STATUS_SUCCESS` 1, `STATUS_PENDING` 2, `STATUS_CANCELED` 3,
  `STATUS_FAILED` 4.
- `Request` instance methods: `body`, `body=`, `cancel`, `headers`, `headers=`, `method`, `method=`,
  `set_download_progress_callback`, `set_upload_progress_callback`, `start`, `status`, `url`.

## Not measured

- Redirects: whether a 301 or 302 is followed. `https://ph-composer.com/latest.json` answered 200
  directly on 2026-12-07 (`curl -sSI`), so the check does not depend on it.
- Caching: the site serves `cache-control: max-age=600`; whether the host honours it was not
  measured. A check can read an answer up to ten minutes old.
- The headers the host adds to a request (user agent and others). PH-Composer sets none.
- A POST, and Windows.

## Consequences for the design

The caller owns the timeout: a UI timer cancels an unanswered request and answers "could not check"
itself, since a cancel runs no callback. The request is held until it answers or is cancelled.
Status 0 and every status other than 200 read as "could not check". The facts are recorded in
[measured host behavior](../../../../../context/SKETCHUP_HOST_BEHAVIOR.md#outbound-http).
