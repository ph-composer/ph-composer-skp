"""Run what a change needs before its commit: the tests, browser checks and manifests of the files it touches.

`make verify` compares the working tree with where the branch left `origin/main`, runs the plan below and stops at
the first failure. `make verify VERIFY_ARGS=--plan` prints the plan. It writes the manifests a shipped asset needs,
and `make fixtures-check` rewrites a stale golden or generated document before it fails: read that diff and stage it.
It is not the gate: `make ci` runs on the final diff.

What it cannot do it says at the end: which changed files no changed test covers, and which screenshots to open.
"""

from __future__ import annotations

import json
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

HTML = "src/ph_composer/html/"
PYTHON = "src/ph_composer/python/"
FEATURE_MAP = Path("tools/ui-preview/feature_map.json")
# Checks for the parts every screen shares, for a panel module no tab or dialog lists as its own.
SHARED_UI_CHECKS = ("tools/ui-preview/preview_checks.cjs", "tools/ui-preview/groundwork_checks.cjs")

# An operation's shape moves the API version; an agent tool's schema should, and no check compares it.
PUBLIC_INTERFACE = ("src/ph_composer/shell/api.rb", "src/ph_composer/agent_access/tools.rb")
INTERFACE_DOCUMENT = "context/AGENT_INTERFACE.md"
# The tests of development tools whose names do not say so. Any other tool's is tests/python/test_<name>.py.
TOOL_TESTS = {
    "tools/api_reference/api_reference.rb": "tests/ruby/api_reference_test.rb",
    "tools/api_reference/check_shapes.rb": "tests/ruby/api_shapes_test.rb",
    "tools/githooks/staged_checks.py": "tests/python/test_githooks.py",
    "tools/help/help_page.py": "tests/python/test_help_build.py",
    "tools/js_test_guard.js": "tests/js/dom_stub_test.js",
    "tools/js_test_stdout.js": "tests/js/js_test_stdout_test.js",
    "tools/lint_architecture.rb": "tests/ruby/architecture_lint_test.rb",
    "tools/lint_css.js": "tests/js/lint_css_test.js",
    "tools/lint_sketchup_versions.rb": "tests/ruby/sketchup_version_lint_test.rb",
    "tools/panel_changes.cjs": "tests/js/feature_map_test.js",
    "tools/panel_manifest.js": "tests/js/load_order_test.js",
    "tools/panel_rules.cjs": "tests/js/feature_map_test.js",
    "tools/preview_rule.cjs": "tests/js/feature_map_test.js",
    "tools/rbz/build.py": "tests/python/test_rbz_build.py",
    "tools/runtime/vendor.py": "tests/python/test_runtime_vendor.py",
}


@dataclass
class Plan:
    commands: list[list[str]] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)


def git(*args: str) -> list[str]:
    return [name for name in subprocess.check_output(["git", *args]).decode().split("\0") if name]


def changed_files(base: str) -> dict[str, str]:
    """Every path that differs from `base`, committed or not, with its Git status letter."""
    fields = git("diff", "--no-renames", "--name-status", "-z", base, "--")
    changed = dict(zip(fields[1::2], fields[::2], strict=True))
    changed.update(dict.fromkeys(git("ls-files", "--others", "--exclude-standard", "-z"), "A"))
    return changed


def ui_checks(module: str, feature_map: dict) -> set[str]:
    """The browser checks that own a panel module: its subtab's or dialog's, or else its tab's."""
    found: set[str] = set()
    for surface in [*feature_map["tabs"], *feature_map["dialogs"]]:
        if module not in surface["js_modules"] and not any(
            module in subtab["js_modules"] for subtab in surface.get("subtabs", [])
        ):
            continue
        owners = [subtab for subtab in surface.get("subtabs", []) if module in subtab["js_modules"]] or [surface]
        found.update(check for owner in owners for check in owner["ui_checks"])
    return found


def plan(changed: dict[str, str], feature_map: dict) -> Plan:
    result = Plan()
    present = sorted(name for name, status in changed.items() if status != "D")

    def under(root: str, suffixes: tuple[str, ...] = ("",)) -> list[str]:
        return [name for name in changed if name.startswith(root) and name.endswith(suffixes)]

    if under(HTML) or under(PYTHON):
        result.commands.append(["make", "panel-manifest", "runtime-manifest"])
    tests = {
        "test-ruby": [name for name in present if name.startswith("tests/ruby/") and name.endswith("_test.rb")],
        "test-js": [name for name in present if name.startswith("tests/js/") and name.endswith("_test.js")],
        "pytest": [name for name in present if name.startswith("tests/python/test_") and name.endswith(".py")],
    }
    changed_tests = {target: list(names) for target, names in tests.items()}
    unowned = []
    for tool in under("tools/", (".py", ".rb", ".js", ".cjs")):
        if tool.startswith(("tools/hostkit/", "tools/ui-preview/", "tools/examples/", "tools/spikes/")):
            continue
        owner = TOOL_TESTS.get(tool, f"tests/python/test_{Path(tool).stem}.py")
        target = {".rb": "test-ruby", ".js": "test-js", ".py": "pytest"}[Path(owner).suffix]
        if not Path(owner).is_file():
            unowned.append(tool)
        elif owner not in tests[target]:
            tests[target].append(owner)
    for target in ("test-ruby", "test-js"):
        if tests[target]:
            result.commands.append(["make", target, "T=" + " ".join(tests[target])])
    # The PHX round trips skip without their dependency group, so they run in it.
    round_trips = [name for name in tests["pytest"] if name.endswith("_phx_round_trip.py")]
    ordinary = [name for name in tests["pytest"] if name not in round_trips]
    if ordinary:
        result.commands.append(["uv", "run", "--frozen", "pytest", "-q", *sorted(ordinary)])
    if round_trips and not under(PYTHON):
        result.commands.append(["uv", "run", "--frozen", "--group", "phx", "pytest", "-q", *sorted(round_trips)])
    if under("tools/hostkit/"):
        result.commands.append(["make", "hostkit-test"])
    if under(PYTHON):
        result.commands.append(["make", "phx-check"])
    if under("src/ph_composer/", (".rb",)) or under("docs/AGENT_GUIDE.md"):
        result.commands.append(["make", "fixtures-check"])

    checks: set[str] = set()
    for name in under(HTML):
        checks |= ui_checks(name[len(HTML) :], feature_map) or set(SHARED_UI_CHECKS)
    if checks:
        result.commands.append(["make", "ui-checks", "UI_CHECKS=" + " ".join(sorted(checks))])
        result.notes.append(
            "Open the screenshot of each surface you changed. When no check wrote one, `make ui-gallery` does."
        )
    sources = {
        "test-ruby": under("src/ph_composer/", (".rb",)),
        "test-js": under(HTML, (".js",)),
        "pytest": under(PYTHON, (".py",)),
    }
    result.notes.extend(
        f"No changed test covers {', '.join(sorted(files)[:4])}: name the one that does, with `make {target} T=...`"
        if target != "pytest"
        else f"No changed test covers {', '.join(sorted(files)[:4])}: name the one that does, with `uv run pytest`"
        for target, files in sources.items()
        if files and not changed_tests[target]
    )
    if any(name in changed for name in PUBLIC_INTERFACE) and INTERFACE_DOCUMENT not in changed:
        result.notes.append(
            f"The public interface changed and {INTERFACE_DOCUMENT} did not. Describe the change there, or say in the "
            "pull request why it needs no words. CI checks the version of an operation, not of a tool's schema."
        )
    if unowned:
        result.notes.append(f"No test is known for {', '.join(sorted(unowned))}: run the tool once on a real input.")
    if any(tests.values()):
        result.notes.append("See each new or changed test fail once without the change, if you have not yet.")
    return result


def main(args: list[str]) -> int:
    base = subprocess.check_output(["git", "merge-base", "HEAD", "origin/main"], text=True).strip()
    result = plan(changed_files(base), json.loads(FEATURE_MAP.read_text(encoding="utf-8")))
    if not result.commands:
        print("verify: nothing to run for this change")
    for command in result.commands:
        print("verify: " + " ".join(command), flush=True)
        if "--plan" not in args and (code := subprocess.run(command, check=False).returncode):
            print("verify: stopped at the failure above")
            return code
    for note in result.notes:
        print(f"verify: {note}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
