"""The verify plan: which checks a set of changed files asks for, and what it leaves to the person."""

from __future__ import annotations

from pathlib import Path

from verify import TOOL_TESTS, Plan, plan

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
        ["uv", "run", "--frozen", "pytest", "-q", "tests/python/test_contract.py"],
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
    assert planned("tools/pr_guard.py").commands == [
        ["uv", "run", "--frozen", "pytest", "-q", "tests/python/test_pr_guard.py"]
    ]


def test_every_listed_tool_and_its_test_exist() -> None:
    assert [name for pair in TOOL_TESTS.items() for name in pair if not Path(name).is_file()] == []
    assert planned("tools/lint_architecture.rb").commands == [
        ["make", "test-ruby", "T=tests/ruby/architecture_lint_test.rb"]
    ]


def test_a_tool_with_no_known_test_asks_for_a_real_run() -> None:
    result = planned("tools/unknown_tool.py")
    assert not result.commands and "tools/unknown_tool.py" in result.notes[0]


def test_a_changed_round_trip_runs_with_its_dependency_group() -> None:
    name = "tests/python/test_site_phx_round_trip.py"
    assert planned(name).commands == [["uv", "run", "--frozen", "--group", "phx", "pytest", "-q", name]]


def test_a_tool_test_does_not_count_as_covering_shipped_code() -> None:
    result = planned("tools/pr_guard.py", "src/ph_composer/python/ph_composer_translation/entry.py")
    assert any("entry.py" in note for note in result.notes)


def test_a_deleted_test_and_a_prose_change_run_nothing() -> None:
    assert not planned("tests/ruby/zones_test.rb", status="D").commands
    assert planned("docs/PRODUCT.md", "context/TECH_STACK.md") == Plan()


def test_a_public_interface_change_asks_for_its_document() -> None:
    def asked(*names: str) -> bool:
        return any("context/AGENT_INTERFACE.md did not" in note for note in planned(*names).notes)

    assert asked("src/ph_composer/shell/api.rb") and asked("src/ph_composer/agent_access/tools.rb")
    assert not asked("src/ph_composer/shell/api.rb", "context/AGENT_INTERFACE.md")
    assert not asked("src/ph_composer/core/units.rb")
