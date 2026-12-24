"""The verify plan: which checks a set of changed files asks for, and what it leaves to the person."""

from __future__ import annotations

from pathlib import Path

from verify import Plan, plan

FEATURE_MAP = {
    "tabs": [
        {
            "js_modules": ["features/zones/overview.js", "features/spaces/view.js"],
            "ui_checks": ["zones_checks.cjs", "spaces_checks.cjs"],
            "subtabs": [{"js_modules": ["features/spaces/view.js"], "ui_checks": ["spaces_checks.cjs"]}],
        }
    ],
    "dialogs": [{"js_modules": ["library/setup.js"], "ui_checks": ["library_checks.cjs"]}],
}


def planned(*names: str, status: str = "M") -> Plan:
    return plan(dict.fromkeys(names, status), FEATURE_MAP)


def test_a_changed_test_runs_on_the_target_that_guards_it() -> None:
    result = planned("tests/ruby/zones_test.rb", "tests/js/units_test.js", "tests/python/test_contract.py")
    assert result.commands == [
        ["make", "test-ruby", "T=tests/ruby/zones_test.rb"],
        ["make", "test-js", "T=tests/js/units_test.js"],
        ["uv", "run", "pytest", "-q", "tests/python/test_contract.py"],
    ]
    assert any("fail once without the change" in note for note in result.notes)


def test_a_panel_module_runs_its_own_surface_and_writes_the_manifests_first() -> None:
    result = planned("src/ph_composer/html/features/spaces/view.js")
    assert result.commands == [
        ["make", "panel-manifest", "runtime-manifest"],
        ["make", "ui-checks", "UI_CHECKS=spaces_checks.cjs"],
    ]
    assert "make test-js T=" in " ".join(result.notes) and "screenshot" in " ".join(result.notes)
    # A module no surface lists is shared, so the checks of the kit run.
    assert "groundwork_checks.cjs" in planned("src/ph_composer/html/table.js").commands[-1][-1]


def test_shipped_ruby_and_python_run_the_goldens_and_the_round_trips() -> None:
    assert ["make", "fixtures-check"] in planned("src/ph_composer/core/units.rb").commands
    assert ["make", "phx-check"] in planned("src/ph_composer/python/ph_composer_translation/entry.py").commands


def test_a_tool_runs_the_test_named_for_it() -> None:
    assert Path("tests/python/test_pr_guard.py").is_file()
    assert planned("tools/pr_guard.py").commands == [["uv", "run", "pytest", "-q", "tests/python/test_pr_guard.py"]]


def test_a_deleted_test_and_a_prose_change_run_nothing() -> None:
    assert not planned("tests/ruby/zones_test.rb", status="D").commands
    assert planned("docs/PRODUCT.md", "context/TECH_STACK.md") == Plan()
