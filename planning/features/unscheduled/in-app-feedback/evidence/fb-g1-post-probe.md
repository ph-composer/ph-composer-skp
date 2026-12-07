# FB-G1: `Sketchup::Http::Request` POST probe

DATE: 2026-12-07
STATUS: Measured. With the GET probe of the release packet, gate `FB-G1` is answered for macOS

SketchUp 2026 (26.1.188) on macOS, Ruby 3.2.2, through the development bridge, PH-Composer
`0.2.0a1` (build `cfbaf049c43d`) installed. The GET half, TLS verification and the missing timeout
were measured earlier ([RV-04 probe](../../../archive/release-and-versioning/evidence/rv-04-http-probe.md)).
The relay of `FB-D01` does not exist yet, so the POSTs went to a loopback capture server that logs
each request's headers, length and SHA-256, plus one HTTPS POST to `https://ph-composer.com/`
(GitHub Pages, which refuses POST). Scripts and raw output are in gitignored `_private/host/fb-g1-post/`.

Each request set `headers = {"Content-Type" => "application/json", "X-PH-Composer-Probe" => "fb-g1"}`
and a JSON `body`; all four started in one eval while a 0.1 s timer ticked.

| Request | Callback after | `status_code` | `Request#status` | Server saw |
| --- | --- | --- | --- | --- |
| 54-byte UTF-8 JSON (`é`, `—`, `✓`) to loopback, answered 202 | 6 ms | 202, the server's JSON body | 1 `STATUS_SUCCESS` | Length 54, SHA-256 equal to Ruby's |
| 200,028-byte JSON to loopback, answered 202 | 8 ms | 202 | 1 | Length 200,028, SHA-256 equal |
| 54-byte JSON to loopback, answered 422 with a JSON body | 8 ms | 422, the body readable | 4 `STATUS_FAILED` | Length 54, SHA-256 equal |
| HTTPS POST to `https://ph-composer.com/fb-g1-probe` | 202 ms | 405, the body readable | 4 | (GitHub Pages) |

- `start` returned after 1 ms; every block ran on the main thread; the timer kept ticking.
- The body arrives byte-exact, UTF-8 included, at 200 KB.
- Both custom headers arrived. SketchUp added `Origin` (set to the target's own origin, here
  `http://127.0.0.1:47814`), `User-Agent` naming `SketchUp Pro/26.1 (Mac)`, `Accept-Language`,
  `Accept-Encoding` and three `Sec-Fetch-*` headers.
- A 2xx other than 200 reads `STATUS_SUCCESS`; a 4xx reads `STATUS_FAILED` with its body, so an
  error message from the relay is readable.

For the feedback design: the transport can be `Sketchup::Http::Request` POST, as `FB-D01` planned.
The relay must accept an `Origin` equal to its own origin (or ignore `Origin`), must not rely on a
custom `User-Agent`, and the caller owns the timeout, as for GET. Not measured: Windows, redirects
on POST, a real Cloudflare Worker (`FB-G2`).
