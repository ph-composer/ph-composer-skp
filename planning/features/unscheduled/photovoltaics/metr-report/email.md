**Subject:** METr v.1.98/2.75: PV credits missing or too high, with test files

Hello,

We found five problems with Photovoltaic / RES devices in METr v.1.98/2.75. Four of them change source energy, and METr shows no warning.

The two that matter most:

1. The same file gives two different answers. Source energy is 3147 kWh/person yr if you load and calculate. It is 1939 if you click the PV device before calculating, with nothing edited.
2. Off-site renewables on ZERO projects are credited at 100%. METr's own list holds the Phius factors, 0.75 and 0.20 for RECs, but the calculation does not use them.

The attached report has steps, expected and actual results, and screenshots for each one. The zip has 14 small test files so you can repeat them. The model is synthetic.

There are four questions near the end of the report. The most useful to us are the first two: whether files written by other software should include `idCPH`, and how METr means the User defined utilization factor to work.

Could you let us know which of these you can confirm, and which version a fix might be in? We are happy to run the same files again.

Thank you,
Ed May
BLDGTYP

**Attachments:** `METr-PV-report-2026-12-24.pdf`, `METr-PV-test-files.zip`
