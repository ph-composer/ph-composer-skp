# Window comfort and condensation checks: decisions

DATE: 2026-12-16
STATUS: Taken for Ed under his go of 2026-12-16. Each row is open to his veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#796](https://github.com/ph-composer/ph-composer-skp/issues/796)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| WC-D1 | This sits beside the window performance overlays packet | Replacing it; building on it | That draft colours Windows by solar radiation from the climate and makes no certification claim. It has no code to use, and nothing here answers its questions |
| WC-D2 | Only what the Guidebook publishes is implemented. Nothing read from Phius's tool enters the repository, its method included | Porting the tool | The repository is public and the tool is Phius's |
| WC-D3 | The required fRsi is typed, once for the Model | Working it out from the station's monthly dew point | The Guidebook says to look it up in the tool (1.4.2.6). It also depends on indoor humidity, which N-2 gives no numbers for |
| WC-D4 | Comfort uses the 99% temperature typed under Climate, and reads Not checked without it | Using the station file's peak-load temperature | The file does not carry the 99% value, and a near value gives a wrong limit that looks right |
| WC-D5 | Between 10 and 16 ft, Pass under the limit for 16 ft, Fail over the limit at 10 ft, otherwise "Check in the Phius tool" | Continuing the published line; always using 6.0 °F | N-3 gives no rule there. 1.3.3.3 says a taller window needs a lower U-value, so the two published limits bound the answer |
| WC-D6 | The 6.0 °F limit follows the lite's head height, not the Space's height | Applying it to every window in a double-height Space | N-3 words the other cases by the window's height. A low window in a tall Space would otherwise get the limit of a 16 ft one |
| WC-D7 | One result per lite, never blended over a Window | One result per Window | It is how Phius applies the criterion (#796). The top lite of a stack has the strictest limit |
| WC-D8 | The floor is the finished floor at the lite's bottom, from the Spaces. A lite that crosses an upper floor is measured from the lower one | Measuring the part above each floor | It is the stricter reading. The mark "Crosses a floor" and the typed height cover the other case |
| WC-D9 | With no Space, the Zone's Floor Face is used; a Pass counts and a Fail asks for a check | Not checking; trusting both | The Floor Face is never above the finished floor, so it can only overstate the height |
| WC-D10 | An unknown frame fRsi is estimated from Uf and marked "est." | Reading Not checked until one is typed | A U-value is Phius's first method (1.4.2.6), and most makers publish no fRsi |
| WC-D11 | An estimate within 0.02 of the required value is not judged | Judging it; copying the tool's margin | The tool adds a margin the Guidebook does not publish. A pass here that fails there is the worst outcome |
| WC-D12 | The lite's U-value is the one at its real size, and a rated one can be typed | Only the calculated one | A small lite is mostly frame, and a maker's value at the standard size may be what Phius accepts. The user confirms that with Phius |
| WC-D13 | Exemptions and typed values sit on the placed Window, by lite | On the Window Type, the Zone or the Space | One Type can be in a lobby and a bedroom. A transom over an ADA door is not exempt. A Zone can hold both kinds of room |
| WC-D14 | Those values are marked as not for export | Marked as required | No file format carries them, and a required value with no exporter blocks every export |
| WC-D15 | The Frame gets its own optional fRsi | Typing it on each lite | It is a property of the product, as Uf is |
| WC-D16 | A new feature, `ph_composer.window_comfort`, on the Windows page | Adding it to Windows | It needs Spaces and Climate, which Windows does not require |
| WC-D17 | Results are worked out when the page or a mode is open | A section of every panel refresh | It reads every Window and floor. Panel refresh is already too slow on large Models (#750) |
| WC-D18 | CSV, and no change to the Export report or the Export tab | A report section; a warning per failure | The submitted document is Phius's. A failure here does not make the HBJSON wrong |
| WC-D19 | The U-value compared leaves out installation losses | The installed U-value, which WUFI-Passive works out as its mounted Uw (1.4.4.6) | N-3 asks for the whole-window U-value, which is how makers rate one. The installed value is higher and would fail more lites |
| WC-D20 | Perimeter heat counts only for a lite with its head over 6 ft | Any lite | N-3 gives that rule for windows and non-ADA doors over 6 ft high, and this is the literal reading |

## Not settled

- Phius's rule between 10 and 16 ft, and for sloped glass. One question to Phius settles each. Until then those lites say
  to use the tool.
- Whether Phius compares the installed U-value (WC-D19), and whether its 6 ft applies to windows or to doors only (WC-D20).
- Whether Phius accepts a rated value at the standard size on a given project. The help under the field says to confirm it.
