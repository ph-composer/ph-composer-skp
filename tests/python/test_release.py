"""Check the release script's refusals and notes against a synthetic loader and archive."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "release.py"
COMMIT = "0123456789abcdef0123456789abcdef01234567"


def release(tmp_path: Path, *args: str) -> subprocess.CompletedProcess[str]:
    loader = tmp_path / "ph_composer.rb"
    loader.write_text('module PhComposer\n  VERSION = "0.2.0a1" unless const_defined?(:VERSION)\nend\n')
    return release_with_loader(tmp_path, *args)


def release_with_loader(tmp_path: Path, *args: str) -> subprocess.CompletedProcess[str]:
    command = [sys.executable, "-I", str(SCRIPT), "--loader", str(tmp_path / "ph_composer.rb"), *args]
    return subprocess.run(command, capture_output=True, text=True, check=False)


def archive(tmp_path: Path, commit: str | None) -> Path:
    path = tmp_path / "ph_composer.rbz"
    with zipfile.ZipFile(path, "w") as bundle:
        bundle.writestr("ph_composer/build.json", json.dumps({"build": "abc123def456", "commit": commit}))
    return path


def test_a_tag_that_is_not_v_plus_the_loader_version_is_refused(tmp_path: Path) -> None:
    assert release(tmp_path, "check-tag", "v0.2.0a1").returncode == 0
    for tag in ("v0.2.0a2", "0.2.0a1", "v0.2.0"):
        refused = release(tmp_path, "check-tag", tag)
        assert refused.returncode == 1, tag
        assert "does not match VERSION '0.2.0a1'" in refused.stderr
    (tmp_path / "ph_composer.rb").write_text('VERSION = "0.2.0a1\u0662"\n')
    assert "does not follow the release scheme" in release_with_loader(tmp_path, "check-tag", "v0.2.0a1").stderr


def test_notes_are_refused_for_a_dirty_or_other_commit_build(tmp_path: Path) -> None:
    for recorded in (COMMIT[:12] + "-dirty", "fedcba987654", None):
        built = archive(tmp_path, recorded)
        refused = release(tmp_path, "notes", "v0.2.0a1", "--commit", COMMIT, "--archive", str(built), "--out", "x")
        assert refused.returncode == 1, recorded
        assert "build.json records commit" in refused.stderr


def test_notes_fill_the_template_with_the_build_identity_and_digest(tmp_path: Path) -> None:
    built = archive(tmp_path, COMMIT[:12])
    out = tmp_path / "notes.md"

    result = release(tmp_path, "notes", "v0.2.0a1", "--commit", COMMIT, "--archive", str(built), "--out", str(out))

    assert result.returncode == 0, result.stderr
    notes = out.read_text(encoding="utf-8")
    assert [line for line in notes.splitlines() if line.startswith("## ")] == [
        "## Install", "## Upgrade", "## Tested on",
        "## Model compatibility", "## Design and certification use", "## Build",
    ]  # fmt: skip
    assert "Version: `0.2.0a1`" in notes and "Build: `abc123def456`" in notes and f"Commit: `{COMMIT}`" in notes
    assert "shasum -a 256 ph_composer.rbz" in notes
    assert "Approve Unidentified Extensions" in notes
    assert "Back up your `.skp`" in notes
    assert hashlib.sha256(built.read_bytes()).hexdigest() in notes
    assert "$" not in notes
