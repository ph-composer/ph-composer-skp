# Privacy and data handling

## Website

GitHub Pages hosts `ph-composer.com`. The site serves its own fonts and uses neither analytics,
tracking scripts, nor cookies. GitHub logs visitors' IP addresses for security.
[GitHub Pages data collection](https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages#data-collection)

## SketchUp extension

PH-Composer stores the building model in your `.skp` file. The bundled Pyodide runtime translates
the model on your computer. PH-Composer has no background telemetry or automatic update checks.

When you [import a CAD underlay](PRODUCT.md#bring-in-cad-drawings), the `.skp` holds the drawing
geometry, file name, checksum and placement. PH-Composer gives SketchUp a temporary copy to keep
the source folder private. An agent with read access can read the drawing's edges and grid.
Underlays stay out of HBJSON. Removing an underlay can leave unused component definitions in the
`.skp`. Review the Model and use SketchUp's **Purge Unused** before sharing it if needed.

Names, addresses, phone numbers and emails you enter under **Project details** are saved in the `.skp`
file. They leave your computer only in a file you share: the `.skp`, the HBJSON, or a METr or
WUFI-Passive file made from it. The Export report beside the HBJSON lists which fields were written and
shows no value, but its file embeds a copy of the HBJSON for other tools, so it holds them too. The log,
support reports and feedback do not contain them. An agent you connect through Agent Access can read
them when it asks for them.

When you paste with Command-V in a PH-Composer window and SketchUp does not paste by itself, PH-Composer reads
the plain text on the clipboard and puts it in that field. It keeps no copy. See
[what PH-Composer reads from the clipboard](SECURITY.md#what-ph-composer-reads-from-the-clipboard).

When you choose **Check for updates**, SketchUp makes a GET request to
`https://ph-composer.com/latest.json`. GitHub receives normal connection information, including your
IP address and SketchUp's User-Agent. The request carries no PH-Composer identifier, installed
PH-Composer version, or model data. PH-Composer compares the versions on your computer.

## Feedback

When you choose **Send Feedback** and submit the form, PH-Composer sends an HTTPS POST to the
Cloudflare Worker at `https://feedback.bldgtyp.com/v1/submit`. It includes your category and message,
plus the following context.

- PH-Composer product name, version, build, and commit when known.
- SketchUp version, platform, Ruby version, and whether PH-Composer supports that host.
- Active PH-Composer tab and selected incident reference, when available.

You can include a reply email address. The extension keeps the draft in memory. It does not
save the address to disk. The sanitized diagnostic report is optional. Preview it before attaching
it. Its limit is 256 KiB.

The Worker has request logging disabled. For rate limiting it derives an opaque Cloudflare
Durable Object ID from the connecting IP address. The object stores timestamps, and alarms remove
them after the rolling 24-hour window. The relay sends your message and any attachment through
[Resend](https://resend.com/legal/privacy-policy) to `phtools@bldgtyp.com`. Resend and the project
mailbox process the email and any reply address or attachment.

GitHub issues are public. Use synthetic examples and keep client `.skp` files, project names,
tokens, and licensed data out of issues.

## Optional connections

- **Agent Access** listens on `127.0.0.1` when enabled and refuses requests with an `Origin` header.
  A token limits which models and actions a connected agent can access. See [Agent Access](AGENT_ACCESS.md).
- **Hosted libraries** contact the third-party provider you configure. The provider's privacy
  policy applies to those requests. If a provider uses an access token, PH-Composer stores it in
  the operating system's credential store. On macOS each SketchUp version keeps its own, so you connect
  once in each version you use. PH-Composer 0.2.0a6 and earlier kept one keychain item for all versions.
  Later builds do not read or delete it. When no SketchUp version on the computer runs an earlier build, you can
  delete it in Keychain Access. Its name begins with `ph-composer.` and does not contain `com.sketchup`.
