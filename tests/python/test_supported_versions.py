"""One list of supported SketchUp versions: every statement follows it, and nothing states one by hand."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest

import release
import supported_versions

ROOT = Path(__file__).resolve().parents[2]
LISTED = "src/ph_composer/supported_sketchup.json"


@pytest.fixture
def checkout(tmp_path: Path) -> Path:
    """A copy of every file that may state a version, in a repository of its own."""
    for name in [*supported_versions.statement_files(ROOT), LISTED]:
        (tmp_path / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / name, tmp_path / name)
    subprocess.run(["git", "init", "-q", str(tmp_path)], check=True)
    return tmp_path


def run(checkout: Path, *args: str) -> int:
    return supported_versions.main(["--root", str(checkout), *args])


def support(checkout: Path, *years: int) -> None:
    (checkout / LISTED).write_text(json.dumps({"sketchup": years}), encoding="utf-8")


def flat(path: Path) -> str:
    return " ".join(path.read_text(encoding="utf-8").split())


def test_a_release_that_adds_a_version_edits_the_list_and_runs_one_command(
    checkout: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    support(checkout, 2026)
    run(checkout, "--write")
    before = {name: flat(checkout / name) for name in supported_versions.statement_files(checkout)}
    support(checkout, 2026, 2027)

    assert run(checkout) == 1
    stale = capsys.readouterr().err
    assert "Run `make supported-versions`." in stale
    assert run(checkout, "--write") == 0
    assert run(checkout) == 0

    after = {name: flat(checkout / name) for name in before}
    changed = {name for name in before if before[name] != after[name]}
    assert changed == {
        "README.md", "context/TECH_STACK.md", "docs/HELP.md", "tools/ui-preview/gallery/gallery.cjs",
    }  # fmt: skip
    assert all(f"{name}:" in stale for name in changed)
    # Only the years moved, and the oldest version is still the one needed.
    for name in changed:
        assert after[name].replace("2026 and 2027", "2026") == before[name]
    assert "Tested on macOS with SketchUp 2026 and 2027 only." in after["README.md"]
    assert "| 2026 and 2027 | macOS. Windows is not tested |" in after["README.md"]
    assert "Tested only on macOS with SketchUp 2026 and 2027. Windows and other" in after["docs/HELP.md"]
    assert "PH-Composer needs SketchUp 2026 or newer." in after["docs/HELP.md"]


def test_dropping_a_version_moves_the_oldest_one_needed(checkout: Path) -> None:
    support(checkout, 2027, 2028)

    assert run(checkout, "--write") == 0

    assert "PH-Composer needs SketchUp 2027 or newer." in flat(checkout / "docs/HELP.md")
    assert "SketchUp 2027 or newer" in flat(checkout / "docs/RHINO_HANDOFF.md")
    assert "the SketchUp 2027 compatibility floor" in flat(checkout / "AGENTS.md")


@pytest.mark.parametrize(
    ("name", "text"),
    [
        ("docs/PRODUCT.md", "PH-Composer supports SketchUp 2025 too."),
        ("docs/SECURITY.md", "Fixes ship for the supported SketchUp 2026."),
        ("docs/USER_DATA.md", "This requires\nSketchUp 2027."),
        (".github/ISSUE_TEMPLATE/bug_report.yml", "# SketchUp 2026 is the only tested version"),
        ("src/ph_composer/shell/panel.rb", 'TEXT = "Works in SketchUp 2026 and later"'),
        ("docs/PRODUCT.md", "Tested only on macOS with SketchUp 2026 or newer."),
        ("docs/PRODUCT.md", "Tested only on macOS with SketchUp 2026, 2027."),
        ("docs/PRODUCT.md", "Tested only on macOS with SketchUp 2026 to 2028."),
        ("tools/release_notes.md", "Host check on macOS, verified with SketchUp 2026."),
    ],
)
def test_a_statement_typed_by_hand_fails_and_names_its_place(
    checkout: Path, capsys: pytest.CaptureFixture[str], name: str, text: str
) -> None:
    path = checkout / name
    lines = path.read_text(encoding="utf-8").count("\n")
    with path.open("a", encoding="utf-8") as file:
        file.write(f"\n{text}\n")

    assert run(checkout) == 1
    said = capsys.readouterr().err
    assert f"{name}:{lines + 2}:" in said
    assert "by hand" in said


def test_a_statement_that_says_another_version_or_goes_missing_fails(
    checkout: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    path = checkout / "docs/HELP.md"
    text = path.read_text(encoding="utf-8")
    path.write_text(
        text.replace("Tested only on macOS with SketchUp 20", "Tested only on macOS with SketchUp 2025 and 20", 1)
    )
    assert run(checkout) == 1
    assert "docs/HELP.md:" in capsys.readouterr().err

    path.write_text(text.replace("Tested only on macOS with", "Checked on macOS with"))
    assert run(checkout) == 1
    assert "docs/HELP.md: no statement this tool can keep current" in capsys.readouterr().err


@pytest.mark.parametrize(
    "listed", ["[]", "[27]", '["2026"]', "[2027, 2026]", "[2026, 2026]", "[2026.0]", "null", "[true]"]
)
def test_a_list_nothing_could_read_is_refused(tmp_path: Path, listed: str) -> None:
    path = tmp_path / "supported_sketchup.json"
    path.write_text(f'{{"sketchup": {listed}}}', encoding="utf-8")

    with pytest.raises(release.ReleaseError, match=r"supported_sketchup\.json must"):
        release.supported_years(path)


def test_years_read_as_the_extension_writes_them() -> None:
    assert [release.years_text(years) for years in ([2026], [2026, 2027], [2026, 2027, 2028])] == [
        "2026", "2026 and 2027", "2026, 2027 and 2028",
    ]  # fmt: skip


def test_the_site_finds_the_list_where_it_looks() -> None:
    # ph-composer.com reads this path and this key at the tag of the latest release.
    assert release.SUPPORTED == ROOT / LISTED
    assert list(json.loads((ROOT / LISTED).read_text(encoding="utf-8"))) == ["sketchup"]
