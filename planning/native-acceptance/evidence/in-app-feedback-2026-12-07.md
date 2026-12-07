# In-app feedback native acceptance, 2026-12-07

Reviewed code `811d6a66bbab902279a8b076161b59fba71ae741` from [PR #703](https://github.com/ph-composer/ph-composer-skp/pull/703).
SketchUp 26.1.188 on macOS 26.7.1, Ruby 3.2.2, extension 0.2.0a1 build
`619d06dfd586`. The clean installed package matched the candidate RBZ, SHA-256
`3263eef8d3fd4c8ab18e80f6765050f598da10b49ce09644a43796317025a4b2`.
The blank synthetic fixture was unmodified on entry, with SHA-256
`2ae1418dddca85afb7c271896a005d14d814df562a231633631ea3ec57121063`.

Codex computer use drove the SketchUp menu, panel actions, and keyboard input. The development bridge
read the loaded build, Model state, DOM, and relay response. The log fixture included synthetic Model
name, path, and token values so that their omission could be checked. The bridge did not submit the
form. Raw observations and the test package stay in the private host-run folder.

| Case | Result | Observation |
| --- | --- | --- |
| FB01 | Pass | Native header clicks opened Feedback from Climate, Zones, Programs, Assemblies, Window Types, Thermal Bridges, Mechanical, Library, and Export. Panel viewport and document widths agreed at 1006 × 979 and 360 × 520. The 360 × 520 form opened from the header while `Sketchup.active_model` was nil. |
| FB02 | Pass | A Bug report from Export reached `phtools@bldgtyp.com` in the Rackspace inbox with the submitted Reply-To, expected subject, and build, host, and tab details. The panel displayed its sent notice after the relay returned HTTP 202. SketchUp's main thread ran 30 UI timer callbacks during the 629 ms native request. |
| FB03 | Pass | Preview opened with diagnostics unchecked. After opt-in, the visible preview, Ruby capture, outbound payload, and delivered 606-byte text attachment matched exactly. The report contained the synthetic event and omitted the fixture name, synthetic path, and token values. |
| FB04 | Pass | With the endpoint pointed at an unused loopback port, the failure kept the draft and showed Copy feedback, Open email app, Cancel, and Try again at 360 × 520. Native paste returned the copied body and context. Open email app opened a Mail draft addressed to the support inbox with the original message. The draft was used only to verify the handoff. |
| FB05 | Pass | In a fresh host with the panel closed, Extensions > PH-Composer > Send Feedback… opened the window and its feedback form after the page finished starting. |
| FB06 | Pass | Get help selected `PHC-26E32F` in Help & Diagnostics. After the test restored the secondary window at the same selected incident, the focused Send feedback… button received a trusted native Return and the form contained the same ID. A separate uninterrupted run in a fresh process on the same RBZ confirmed both native gestures and the matching reference `PHC-37BA99`. The probe placed keyboard focus on the button and recorded the trusted activation. |

The live test's relay receipt was `fb_d4a0252abdb845e6bf95208f`. The preview and received attachment
had SHA-256 `905948703f7143785085eda4741799ae44c964d1ff6e108fbf60b9781195cbac`.
The only production send during this sitting was the synthetic FB02/FB03 report.

The loopback override reported `restored: true`. During teardown, opening the disposable SKP from a
development-bridge call after closing the last Model terminated SketchUp with an invalid-address
error in its native notification code. A normal fresh process opened the unmodified fixture from disk
with the same candidate package, the production HTTPS endpoint and no test probe. A blank request was
refused before any network action. The fresh session then replayed FB06 and closed cleanly.
