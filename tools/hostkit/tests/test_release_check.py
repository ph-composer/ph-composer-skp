"""The release check's own decisions, without SketchUp: what it compares, and that nothing unread can pass."""

from __future__ import annotations

import contextlib
import io
import json
import re
import unittest
from collections.abc import Callable, Generator
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any
from unittest.mock import patch
from zipfile import ZipFile

import host_bridge as bridge
import release_check as release

BUILD = {"build": "0123456789ab", "commit": "fedcba987654"}
Export = dict[str, Any]


def exported() -> dict[str, Export]:
    return {
        release.HBJSON: {"type": "Model", "rooms": [{"id": f"zon_{n}", "area": 36.0} for n in range(3)]},
        release.METR: {"projD": {"date": [2026, 12, 30, 0, 45, 0], "bN": ""}, "lVariant": [{"n": "A"}, {"n": "B"}]},
        release.REPORT: {"run": "any"},
    }


class ReleaseCheckTest(unittest.TestCase):
    """A SketchUp of each version that answers as the real ones do. Tests change one answer or one exported value."""

    def setUp(self) -> None:
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        # conftest.py does this under pytest only, and the packages below must never reach a real SketchUp.
        support = patch.object(bridge, "SUPPORT", self.root / "support")
        support.start()
        self.addCleanup(support.stop)
        self.rbz = self.root / "ph_composer.rbz"
        with ZipFile(self.rbz, "w") as archive:
            archive.writestr("ph_composer.rb", "loader")
            archive.writestr("ph_composer/build.json", json.dumps(BUILD | {"schema": 1}))
        for version in (release.OLDER, release.NEWER):
            with ZipFile(self.rbz) as archive:
                archive.extractall(bridge.state_path(version).parent / "Plugins")
        self.identity = {
            version: {"sketchup": f"{version[2:]}.0.1", "build": dict(BUILD)} for version in (release.OLDER, "2027")
        }
        self.outcome = {"status": "completed", "code": "export.complete", "message": "Created."}
        self.stage = "finished"
        self.edit: Callable[[int, dict[str, Export]], None] = lambda _number, _files: None
        self.exports = 0

    def evaluate(self, version: str, code: str, timeout: float = 0.0) -> Any:
        if code.endswith(".identity"):
            return self.identity[version]
        if started := re.search(r"start_metr_export!\('(.+)'\)", code):
            self.exports += 1
            files = exported()
            files[release.METR]["projD"]["date"][4] += self.exports  # each export is made a minute later
            self.edit(self.exports, files)
            for name, document in files.items():
                (Path(started[1]).parent / name).write_text(
                    document if isinstance(document, str) else json.dumps(document)
                )
            return {"task_id": f"export_{self.exports}"}
        if "export_status" in code:
            return {"value": {"stage": self.stage, "outcome": self.outcome}}
        return None

    @contextlib.contextmanager
    def hosts(self) -> Generator[None]:
        def launch(_version: str, model: Path, _template: Path, _timeout: float) -> None:
            model.write_bytes(b"model")

        with (
            patch.object(bridge, "launch", side_effect=launch),
            patch.object(bridge, "evaluate", side_effect=self.evaluate),
            patch.object(bridge, "save"),
            patch.object(bridge, "swap"),
            patch.object(release.time, "sleep"),
        ):
            yield

    def run_check(self) -> tuple[int, str]:
        work, said = self.root / f"work-{self.exports}", io.StringIO()
        work.mkdir()
        with (
            self.hosts(),
            patch.object(release.tempfile, "mkdtemp", return_value=str(work)),
            patch.object(release.sys, "argv", ["release_check.py", "--rbz", str(self.rbz)]),
            contextlib.redirect_stdout(said),
            contextlib.redirect_stderr(said),
        ):
            code = release.main()
        return code, said.getvalue()

    def assert_fails(self, reason: str) -> None:
        code, said = self.run_check()
        self.assertEqual(code, 1, said)
        self.assertRegex(said, f"FAIL  .*{reason}")
        self.assertNotIn("PASS", said)

    def test_the_same_data_exported_at_different_minutes_passes(self) -> None:
        code, said = self.run_check()
        self.assertEqual((code, self.exports), (0, 3), said)
        self.assertRegex(said, r"PASS  build 0123456789ab, SketchUp 26\.0\.1 and 27\.0\.1, \d+ s")

    def test_one_changed_value_fails_and_is_named(self) -> None:
        def area(files: dict[str, Export]) -> None:
            files[release.HBJSON]["rooms"][1]["area"] = 36.000001

        def whole(files: dict[str, Export]) -> None:
            files[release.HBJSON]["rooms"][1]["area"] = 36

        def missing(files: dict[str, Export]) -> None:
            del files[release.METR]["lVariant"][0]["n"]

        def order(files: dict[str, Export]) -> None:
            files[release.METR]["projD"] = dict(reversed(files[release.METR]["projD"].items()))
            files[release.METR] = dict(reversed(files[release.METR].items()))

        for change, file, reason in (
            (area, release.HBJSON, "rooms[1].area: 36.0 and 36.000001\n"),
            (whole, release.HBJSON, "rooms[1].area: 36.0 and 36\n"),
            (missing, release.METR, "lVariant[0].n: only in the first\n"),
            (order, release.METR, "the same values in another order\n"),
        ):
            for changed, pair in ((2, "SketchUp 26.0.1 and 27.0.1"), (3, "saved by 26.0.1, opened by 27.0.1")):
                with self.subTest(reason=reason, export=changed), TemporaryDirectory() as folder:
                    self.root, self.exports = Path(folder), 0
                    self.edit = lambda number, files, at=changed, change=change: change(files) if number == at else None
                    self.assert_fails(re.escape(f"{pair}: {file} differs\n  {reason}"))

    def test_an_export_that_is_missing_or_cannot_be_read_fails(self) -> None:
        def unread(name: str, text: str) -> Callable[[int, dict[str, Any]], None]:
            return lambda _number, files: files.__setitem__(name, text)

        def without_date(_number: int, files: dict[str, Export]) -> None:
            del files[release.METR]["projD"]["date"]

        def emptied(_number: int, files: dict[str, Export]) -> None:
            files[release.HBJSON]["rooms"] = []

        for edit, reason in (
            (lambda _number, files: files.pop(release.HBJSON), "did not write release-check.hbjson"),
            (lambda _number, files: files.pop(release.METR), "did not write release-check.metr.json"),
            (unread(release.REPORT, ""), "did not write release-check-export-report.html"),
            (unread(release.HBJSON, "{"), "could not be read"),
            (unread(release.HBJSON, '{"rooms": [NaN]}'), "NaN is not a JSON number"),
            (unread(release.HBJSON, '{"rooms": [], "rooms": []}'), "a key appears twice"),
            (without_date, "no export date at projD.date"),
            (emptied, "does not hold the 3 entries of 'rooms'"),
        ):
            with self.subTest(reason), TemporaryDirectory() as folder:
                self.root, self.edit, self.exports = Path(folder), edit, 0
                self.assert_fails(reason)

    def test_an_export_sketchup_did_not_complete_fails(self) -> None:
        self.outcome = {"status": "completed", "code": "export.partial", "message": "The METr file was not written."}
        self.assert_fails("The METr file was not written")

    def test_an_export_that_never_finishes_fails(self) -> None:
        self.stage = "translating"
        with patch.object(release, "EXPORT_DEADLINE_S", 0.05):
            self.assert_fails("SketchUp 2026 did not finish the export")

    def test_exports_made_in_two_years_ask_for_another_run(self) -> None:
        def next_year(number: int, files: dict[str, Export]) -> None:
            files[release.METR]["projD"]["date"][0] += number // 2

        self.edit = next_year
        self.assert_fails(".*made in two different years, so run the check again")

    def test_another_build_or_version_fails_before_anything_is_exported(self) -> None:
        self.identity["2027"]["build"] = BUILD | {"build": "ffffffffffff"}
        self.assert_fails("SketchUp 27.0.1 runs build .*ffffffffffff")
        self.identity["2026"] = {"sketchup": "27.0.1", "build": BUILD}
        self.exports = 9  # a new work folder
        self.assert_fails("SketchUp 2026 was asked for and '27.0.1' answered")
        plugins = bridge.state_path("2026").parent / "Plugins"
        (plugins / "ph_composer.rb").write_text("changed")
        self.exports = 10
        self.assert_fails("SketchUp 2026 does not have the build .* installed: 1 files differ, ph_composer.rb first")
        self.assertEqual(self.exports, 10)

    def test_an_error_from_the_host_fails(self) -> None:
        with patch.object(self, "evaluate", side_effect=bridge.BridgeError("Blocking preflight findings")):
            self.assert_fails("Blocking preflight findings")


if __name__ == "__main__":
    unittest.main()
