# RV03: Check for updates on the host

DATE: 2026-12-07
STATUS: Pass (native pointer click added 2026-12-07)

SketchUp 2026 (26.1.188) on macOS, development bridge, the build of
[#694](https://github.com/ph-composer/ph-composer-skp/pull/694) head `e239e9f2` installed with
`make install` (build `e7aec5477766`, version `0.2.0a1`). Scripts and raw reads are in gitignored
`_private/host/rv-04/rv03/`.

## How the button was pressed

The Help & Diagnostics window sat on another macOS Space, so background computer-use clicks were
refused and its captures came back blank. The page was read through the dialog's own callback (a
development eval that prepends a reader for one probe message) and the button was pressed with the
page's own `click()` from `execute_script`, a labelled development simulation of the click. Everything
after the click is the shipped path: the page's message to Ruby, `Sketchup::Http::Request`, the timer
and the answer rendered in the page. A native pointer click on the button is owed to the next host
sitting.

## Results

| Step | Address | Answer read from the page |
| --- | --- | --- |
| Dialog opened, before any click | | Button enabled, no answer shown; `UpdateCheck.running?` false |
| Newest | `https://ph-composer.com/latest.json` (live, `0.2.0a1`) | "You have the newest build, 0.2.0a1." |
| Newer available | loopback server returning `{"schema":1,"version":"9.0.0"}` | "9.0.0 is available. You have 0.2.0a1." with "Download" and "Release notes" |
| Could not check, 404 | `https://ph-composer.com/rv04-probe-not-found.json` | "Could not check. Open the releases page." with "Open releases page" |
| Could not check, no answer | loopback server that accepts and never answers | At 3 s "Checking for updates…", button disabled, `running?` true; at 18 s "Could not check. Open the releases page.", button enabled, `running?` false |

The address was changed for the second to fourth rows by redefining `UpdateCheck::URL` in a
development eval and restored to `https://ph-composer.com/latest.json` afterwards (read back).

## What the request carries

A loopback server logged one request: `GET /latest.json HTTP/1.1` with `Host`, `Connection`,
`Accept-Language: en-US,en;q=0.9`, `Accept-Encoding`, three `Sec-Fetch-*` headers and
`User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko)
Chrome/137.0.7151.121 SketchUp Pro/26.1 (Mac) Safari/537.36`. Every header is SketchUp's own; the
User-Agent names SketchUp and its version. No PH-Composer version, identifier or Model data.

## Native pointer click, 2026-12-07

On merged `main` `77aba568` (build `cfbaf049c43d`), Help & Diagnostics opened on the current Space
and rendered. A background computer-use click on "Check for updates" (no bridge involvement in the
click) changed the page to "You have the newest build, 0.2.0a1." against the live
`https://ph-composer.com/latest.json`. The capture is kept in `_private/host/rv-04/rv03/`.
