# FB-G2 live delivery

DATE: 2026-12-07
STATUS: Passed

Cloudflare Worker `ph-composer-feedback` at `feedback.bldgtyp.com`, running the reviewed
`c87e25c7` source with the enabled deployment version
`c8dccf15-5e5c-4271-8883-5c7e3f3bd1c0`. Resend reported all three sender DNS records and
`ph-composer.com` verified. The Worker uses a sending-only key scoped to that domain.

| Check | Observed result |
| --- | --- |
| Disabled deployment | HTTPS POST returned `503` and `unavailable` before enabling |
| Malformed JSON body | HTTPS POST of an empty JSON object returned `400` and `invalid_request` with curl |
| Valid submission | HTTPS POST with synthetic text, context, reply address, and diagnostics returned `202` and `fb_2516013e8c584035beafb4aa` |
| Rackspace | The matching message arrived in the `phtools@` Inbox at 12:51 p.m. Eastern. Its sender, subject, recipient, `Reply-To`, technical context, and diagnostics filename matched the submitted test. |
| Attachment | SHA-256 was `cf2edf358397af8d73da28223c4a609f5856bf0382aced9cd03c98ab2bbfc0f3` before submission and after extraction from Apple Mail's local Rackspace attachment store |
| Gmail forwarding | The same feedback ID appeared unread in the Workspace Inbox with the `phtools@` label and `ph-composer-diagnostics.txt` attached |
| Rate limiting and validation | The Worker has fourteen passing offline tests, including submission bounds, Reply-To validation, rate windows, disabled responses, and provider failures. Local workerd produced five acceptances and seven `429` responses for one IP. After six test sends, it produced fourteen acceptances and ten `429` responses across twenty-four further distinct IPs. |

The first smoke client used Python's default HTTP signature and Cloudflare refused it with
`403` and error `1010` before the request reached the Worker. Curl completed the live
validation and delivery checks. The independent SketchUp HTTP probe remains documented under
[FB-G1](fb-g1-post-probe.md). FB-04 still owns in-panel and native menu acceptance.
