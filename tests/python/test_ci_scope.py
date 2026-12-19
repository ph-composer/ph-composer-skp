"""Check the CI routes against real Git trees, including the docs checks."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[2] / "tools" / "ci_scope.py"


def git(repo: Path, *args: str) -> str:
    return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()


def write(repo: Path, name: str, text: str) -> None:
    path = repo / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def commit(repo: Path) -> None:
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", "Synthetic CI scope test")


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    git(tmp_path, "init", "-q")
    git(tmp_path, "config", "user.name", "CI scope test")
    git(tmp_path, "config", "user.email", "ci-scope@example.test")
    write(tmp_path, "docs/Guide with spaces.md", "# Guide\n")
    write(tmp_path, "docs/Notes.md", "[Older link](missing.md)\n")
    commit(tmp_path)
    return tmp_path


def scope(repo: Path, base: str = "HEAD^1") -> subprocess.CompletedProcess[str]:
    return subprocess.run([sys.executable, str(SCRIPT), base], cwd=repo, capture_output=True, text=True, check=False)


def test_prose_and_repo_skill_files_take_the_fast_path(repo: Path) -> None:
    write(
        repo,
        "docs/Notes.md",
        "[Older link](missing.md)\n[Guide](<Guide with spaces.md#guide>)\n"
        "[External](https://example.test)\n`[example](missing-inline.md)`\n"
        "```md\n[example](missing-code.md)\n```\n\n    [example](missing-indented.md)\n",
    )
    write(repo, ".agents/skills/example/SKILL.md", "# Example\n")
    write(repo, ".agents/skills/example/agents/openai.yaml", "interface: {}\n")
    mirror = repo / ".claude/skills/example"
    mirror.parent.mkdir(parents=True)
    mirror.symlink_to("../../.agents/skills/example")
    commit(repo)

    result = scope(repo)

    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "docs"


@pytest.mark.parametrize(
    "path",
    [
        "src/ph_composer.rb",
        ".github/workflows/ci.yml",
        ".agents/skills/example/scripts/helper.py",
        "docs/HELP.md",
        "docs/AGENT_GUIDE.md",
        "docs/API_REFERENCE.md",
        "context/CONTRACTS.md",
        Path("planning", "native-acceptance", "evidence", "example.md").as_posix(),
    ],
)
def test_any_substantive_path_runs_the_full_matrix(repo: Path, path: str) -> None:
    write(repo, "docs/Notes.md", "Updated notes.\n")
    write(repo, path, "changed\n")
    commit(repo)

    result = scope(repo)

    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "full"


def test_renames_and_unknown_comparisons_run_the_full_matrix(repo: Path) -> None:
    git(repo, "mv", "docs/Notes.md", "docs/Renamed.md")
    commit(repo)

    for base in ("HEAD^1", "HEAD", "0" * 40):
        result = scope(repo, base)
        assert result.returncode == 0, result.stderr
        assert result.stdout.strip() == "full"


def test_broken_new_references_fail_docs_checks(repo: Path) -> None:
    write(repo, "docs/Notes.md", "[Older link](missing.md)\n[New link](missing-new.md)\n")
    write(repo, ".agents/skills/missing-entry/agents/openai.yaml", "interface: {}\n")
    mirror = repo / ".claude/skills/example"
    mirror.parent.mkdir(parents=True)
    mirror.symlink_to("../../.agents/skills/missing-entry")
    commit(repo)

    result = scope(repo)

    assert result.returncode == 1
    assert "missing-new.md" in result.stderr
    assert "missing.md" not in result.stderr
    assert "missing skill entry point" in result.stderr
    assert "expected a link to the repository skill" in result.stderr


def test_review_md_takes_the_fast_path_and_checks_links(repo: Path) -> None:
    write(repo, "REVIEW.md", "# Review instructions\n\nSee [Notes](docs/Notes.md).\n")
    commit(repo)

    result = scope(repo)

    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "docs"

    write(repo, "REVIEW.md", "# Review instructions\n\nSee [Broken](docs/DoesNotExist.md).\n")
    commit(repo)

    bad = scope(repo)

    assert bad.returncode == 1
    assert "docs/DoesNotExist.md" in bad.stderr


def test_fragments_on_both_routes_and_deleted_targets(repo: Path) -> None:
    write(repo, "docs/A.md", "# First\n# First\n[Local](#first-1)\n")
    write(repo, "docs/B.md", "[Other](A.md#first-1)\n")
    commit(repo)
    assert scope(repo).stdout.strip() == "docs"
    write(repo, "docs/A.md", "# First\n# Second\n")
    write(repo, "src/change.rb", "# code\n")
    commit(repo)
    result = scope(repo)
    assert result.returncode == 1 and "docs/B.md:1" in result.stderr
    git(repo, "rm", "-q", "docs/A.md")
    commit(repo)
    assert "missing local link target docs/A.md" in scope(repo).stderr


def test_rename_preserves_history_but_a_removed_same_page_anchor_fails(repo: Path) -> None:
    text = "# Original\n[Check](#original)\n[Legacy](missing.md)\n" + "unchanged text\n" * 10
    write(repo, "docs/A.md", text)
    commit(repo)
    git(repo, "mv", "docs/A.md", "docs/B.md")
    write(repo, "docs/B.md", text.replace("# Original", "# New"))
    commit(repo)
    result = scope(repo)
    assert result.returncode == 1 and "docs/B.md#original" in result.stderr and "missing.md" not in result.stderr


def test_possible_workbooks_are_flagged_only_when_present(repo: Path) -> None:
    write(repo, "sample.xls", "synthetic")
    commit(repo)
    assert "Review source" in scope(repo).stderr
    git(repo, "rm", "sample.xls")
    commit(repo)
    assert "Review source" not in scope(repo).stderr


def test_fragment_only_edit_and_untracked_target(repo: Path) -> None:
    write(repo, "docs/Notes.md", "# Title\n[Valid](#title)")
    commit(repo)
    write(repo, "docs/Notes.md", "# Title\n[Miss](#oops) [Local](ignored.md)")
    commit(repo)
    write(repo, "docs/ignored.md", "# Hidden")
    result = scope(repo)
    assert result.returncode == 1 and "#oops" in result.stderr and "ignored.md" in result.stderr


def test_ledger_preserves_existing_rows(repo: Path) -> None:
    path = Path("planning", "native-acceptance", "results.jsonl").as_posix()
    write(
        repo,
        str(Path(path).with_name("cases.json")),
        '{"schema_version":1,"cases":[{"id":"fault","paths":["src/*"],"faults":["lost_reply"]}]}',
    )
    write(repo, path, "original\n")
    commit(repo)
    append = (
        '{"case_id":"fault","evidence":["f","n"],"recovery":{"faults":["lost_reply"],"restored":true,"normal_run":"n"}}'
    )
    write(repo, path, f"original\n{append}\n")
    commit(repo)
    assert scope(repo).returncode == 0
    write(repo, path, "original\n" + append + '\n{"case_id":"fault"}\n')
    commit(repo)
    assert "restored" in scope(repo).stderr
    write(repo, path, "new\n")
    commit(repo)
    assert "append-only" in scope(repo).stderr


def test_path_checks_scan_staged_tests_without_disclosing_matches(repo: Path) -> None:
    command = [sys.executable, str(SCRIPT.with_name("lint_paths.py")), "--cached", "--", "."]
    write(repo, "tests/example.txt", "/Users/example/a\n")
    commit(repo)
    assert subprocess.run(command, cwd=repo, check=False).returncode == 0
    write(repo, "tests/example.txt", "/Users/" + "not-a-fixture/secret.txt\n")
    git(repo, "add", "tests/example.txt")
    write(repo, "tests/example.txt", "safe\n")
    bad = subprocess.run(command, cwd=repo, capture_output=True, text=True, check=False)
    assert bad.returncode == 1 and "tests/example.txt:1" in bad.stdout and "secret" not in bad.stdout
    write(repo, "_private/example.txt", "hidden")
    git(repo, "add", "-f", "_private/example.txt")
    private = subprocess.run(command, cwd=repo, capture_output=True, text=True, check=False)
    assert private.returncode == 1 and "_private" in private.stdout


def test_golden_claims_distinguish_readers_and_competing_writers(tmp_path: Path) -> None:
    log = tmp_path / "owners"
    command = [sys.executable, str(SCRIPT.with_name("fixture_owners.py")), str(log)]
    log.write_text("golden\truby\n./golden\truby\n")
    assert subprocess.run(command, cwd=tmp_path, check=False).returncode == 0
    log.write_text(log.read_text() + "golden\tpython\n")
    bad = subprocess.run(command, cwd=tmp_path, capture_output=True, text=True, check=False)
    assert bad.returncode == 1 and "ruby and python" in bad.stderr


@pytest.mark.parametrize("path", ["src/ph_composer/shell/model_metadata.rb", "docs/Notes.md"])
def test_phx_includes_foundation_export_contributors(repo: Path, path: str) -> None:
    write(repo, path, "edit")
    commit(repo)
    cmd = ["make", "-s", "-f", str(SCRIPT.parents[1] / "Makefile"), "phx-diff", "BASE=HEAD^", "MAKE=echo"]
    output = subprocess.check_output(cmd, cwd=repo, text=True)
    assert ("phx-check" in output) == path.endswith(".rb")


def test_real_pr_commit_range_requires_dco(repo: Path) -> None:
    command = [sys.executable, str(SCRIPT.with_name("pr_guard.py")), "--dco-base", "HEAD^", "--head", "HEAD"]
    write(repo, "docs/change.md", "# Heading")
    commit(repo)
    assert subprocess.run(command, cwd=repo, check=False).returncode == 1
    git(repo, "commit", "--amend", "-s", "--no-edit")
    assert subprocess.run(command, cwd=repo, check=False).returncode == 0
