"""SketchUp 2027, where one window holds every Model as a tab: what counts as an open Model, one click to show one,
and the bridge commands that differ from 2026. The trees copy what Accessibility returned on 27.0.300."""

from __future__ import annotations

import contextlib
import fcntl
import re
import shutil
import subprocess
import unittest
from collections.abc import Callable, Generator
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import host_bridge as hb
import host_windows
from host_windows import Node, WindowError

PID, MAIL = 2700, 100
MODEL = "AXStandardWindow"
MAIN = "QApplication.SketchUpMainWindow.QWidget.Group.SketchUpStackWidget"
FLOATING = "QApplication.SketchUpFloatingWindowWidget.DropArea.Group.SketchUpStackWidget"


def view(prefix: str) -> Node:
    """The part of a window that draws a Model."""
    bar = Node("AXStaticText", f"{prefix}.qt_tabwidget_stackedwidget.ViewDockWidget.ViewerWidget.SketchUpStatusBar")
    return Node("AXGroup", f"{prefix}.qt_tabwidget_stackedwidget", children=(bar,))


def main_window(*titles: str, views: int | None = None) -> Node:
    """The main window with one tab for each title; a title keeps its `*` and its description does not."""
    tabs = tuple(
        Node("AXRadioButton", title=title, description=title.removesuffix("*"), frame=(100.0 * n, 98.0, 100.0, 32.0))
        for n, title in enumerate(titles)
    )
    shown = min(len(titles), 1) if views is None else views
    tab_bar = Node("AXTabGroup", f"{MAIN}._SketchUpTabBarWidget_", children=tabs)
    tray = Node("AXGroup", MAIN, children=(Node("AXCheckBox", f"{MAIN}.Tray", title="Expand"),))
    return Node("AXWindow", title="beta - SketchUp 2027", children=(*[view(MAIN)] * shown, tab_bar, tray))


def floating(title: str, *parts: Node) -> Node:
    return Node("AXWindow", title=title, frame=(10.0, 200.0, 800.0, 600.0), children=(view(FLOATING), *parts))


def names(*windows: Node) -> list[str]:
    return [model.name for model in host_windows.open_models(windows)]


class OpenModelsTest(unittest.TestCase):
    """A Model left out of this list could be closed unsaved."""

    def test_tabs_and_pulled_out_windows_are_all_listed_without_their_unsaved_mark(self) -> None:
        dialog = Node("AXWindow", title="PH-Composer - SketchUp", children=(Node("AXStaticText"),))

        self.assertEqual(
            names(floating("gamma*"), dialog, main_window("alpha", "Untitled*")), ["gamma", "alpha", "Untitled"]
        )
        self.assertEqual(names(main_window()), [])

    def test_a_tab_is_called_what_its_title_says_since_save_as_leaves_the_description_behind(self) -> None:
        tab = Node("AXRadioButton", title="renamed*", description="alpha")
        window = main_window()
        bar = Node("AXTabGroup", f"{MAIN}._SketchUpTabBarWidget_", children=(tab,))

        self.assertEqual(names(Node("AXWindow", children=(view(MAIN), bar, *window.children[1:]))), ["renamed"])

    def test_a_pulled_out_window_with_tabs_of_its_own_lists_each_of_them(self) -> None:
        tabs = (Node("AXRadioButton", title="gamma"), Node("AXRadioButton", title="delta"))
        window = floating("delta", Node("AXTabGroup", f"{FLOATING}._SketchUpTabBarWidget_", children=tabs))

        self.assertEqual(names(main_window("alpha"), window), ["alpha", "gamma", "delta"])

    def test_a_list_that_may_be_short_is_an_error(self) -> None:
        nameless = Node("AXTabGroup", f"{MAIN}.SketchUpTabBarWidget", children=(Node("AXRadioButton"),))
        cases = (
            ((), "main window is not listed"),
            ((floating("gamma"),), "main window is not listed"),
            ((main_window("alpha", views=2),), "in no tab bar"),
            ((Node("AXWindow", children=(nameless,)),), "no readable name"),
            ((main_window("alpha"), Node("AXWindow", title="house")), "'house' holds could not be read"),
            ((main_window("alpha"), Node(title="house", children=(Node("AXGroup", FLOATING),))), "'house' holds could"),
        )
        for windows, message in cases:
            with self.subTest(message), self.assertRaisesRegex(WindowError, message):
                host_windows.open_models(windows)


class DocumentPathTest(unittest.TestCase):
    def test_a_window_s_document_is_read_as_a_path(self) -> None:
        # As SketchUp 26.1.188 gave them, with the accent decomposed.
        cases = (
            ("file:///Users/someone/other%20ne%CC%81e%20name.skp", "/Users/someone/other ne\u0301e name.skp"),
            ("file:///Users/someone/100%25%20%231%3F.skp", "/Users/someone/100% #1?.skp"),
            ("", ""),
        )
        for url, path in cases:
            with patch.object(host_windows, "text", return_value=url) as read:
                self.assertEqual(host_windows.document_path(Node("AXWindow", ref="window")), path)
            read.assert_called_once_with("window", "AXDocument")


class ClickModelTest(unittest.TestCase):
    """The pointer moves first, clicks once, and goes back. Two clicks would pull the tab out of its window."""

    def click(
        self, name: str, *windows: Node, covered: bool = False, failing: str | None = None
    ) -> list[tuple[object, ...]]:
        self.steps: list[tuple[object, ...]] = []

        def run(command: list[str], **_options: object) -> subprocess.CompletedProcess[str]:
            tool, pid, gesture, x, y = command
            self.assertEqual((tool, pid), ("/pointer", str(PID)))
            self.steps.append((gesture, float(x), float(y)))
            return subprocess.CompletedProcess(command, int(gesture == failing), "", "SketchUp lost focus")

        with (
            patch.object(host_windows, "pointer_tool", return_value=Path("/pointer")),
            patch.object(host_windows, "read_windows", return_value=list(windows)),
            patch.object(
                host_windows, "raise_window", side_effect=lambda window: self.steps.append(("raise", window.title))
            ),
            patch.object(host_windows, "is_at", return_value=not covered),
            patch.object(host_windows, "pointer_location", return_value=(5.0, 6.0)),
            patch.object(host_windows.subprocess, "run", side_effect=run),
            patch.object(host_windows.time, "sleep"),
        ):
            host_windows.click_model(PID, name)
        return self.steps

    def test_a_tab_or_a_pulled_out_title_bar_gets_one_click_and_the_pointer_goes_back(self) -> None:
        windows = (main_window("alpha", "beta"), floating("gamma"))
        for name, window, x, y in (("beta", "beta - SketchUp 2027", 124.0, 114.0), ("gamma", "gamma", 90.0, 216.0)):
            moves = [("move", x - 6, y - 2), ("move", x, y), ("click", x, y), ("move", 5.0, 6.0)]
            self.assertEqual(self.click(name, *windows), [("raise", window), *moves])

    def test_a_covered_tab_or_two_of_one_name_is_never_clicked(self) -> None:
        with self.assertRaisesRegex(WindowError, "something else covers 'alpha'"):
            self.click("alpha", main_window("alpha"), covered=True)
        self.assertEqual(self.steps, [("raise", "beta - SketchUp 2027")])
        with self.assertRaisesRegex(WindowError, "2 open Models are named 'alpha'"):
            self.click("alpha", main_window("alpha"), floating("alpha"))
        self.assertEqual(self.steps, [])

    def test_a_click_that_fails_is_an_error_and_is_not_repeated(self) -> None:
        with self.assertRaisesRegex(WindowError, "the pointer click failed: SketchUp lost focus"):
            self.click("alpha", main_window("alpha"), failing="click")
        self.assertEqual([step[0] for step in self.steps], ["raise", "move", "move", "click", "move"])


class TabbedHost(unittest.TestCase):
    """A running SketchUp 2027 with these windows, whose active Model is `active`."""

    FIXTURE = "/private/tmp/agent/alpha.skp"

    @contextlib.contextmanager
    def host(
        self, *windows: Node, active: str | None = FIXTURE, known: int = 1, error: Exception | None = None
    ) -> Generator[None]:
        title = Path(active).stem if active else ""
        document = {"open": active is not None, "id": "1:7", "path": active, "title": title}

        def evaluate(_version: str, code: str, **_options: float) -> object:
            if code == f"load {hb.ruby_string(str(hb.HELPERS))}":
                return True
            return {hb.ACTIVE_DOCUMENT: document, hb.TabPerModel.KNOWN_MODELS: known}[code]

        with (
            patch.object(hb, "sketchup_pids", return_value=[PID]),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "evaluate", side_effect=evaluate),
            patch.object(host_windows, "read_windows", return_value=list(windows), side_effect=error),
        ):
            yield


class TabbedGuardTest(TabbedHost):
    def test_one_disposable_fixture_is_allowed_without_the_flag_edited_or_not(self) -> None:
        for windows in ((main_window("alpha"),), (main_window("alpha*"),), (main_window(), floating("alpha*"))):
            with self.host(*windows):
                hb.guard_open_documents("2027", "quit")
        with self.host(main_window(), active=None, known=0):
            hb.guard_open_documents("2027", "quit")

    def test_anything_else_is_refused_and_named(self) -> None:
        cases = (
            ("a second tab", (main_window("alpha", "house"),), self.FIXTURE, 2, "alpha, house"),
            ("a pulled-out Model", (main_window("alpha"), floating("house")), self.FIXTURE, 2, "alpha, house"),
            ("a user's Model", (main_window("house"),), "/Users/someone/house.skp", 1, "house.skp"),
            ("never saved", (main_window("Untitled*"),), "", 1, "Untitled \\(unsaved\\)"),
            ("another tab than the active Model", (main_window("house"),), self.FIXTURE, 1, "'house' does not match"),
            ("no active Model", (main_window("house"),), None, 1, "house"),
            (
                "a Model in no window",
                (main_window("alpha"),),
                self.FIXTURE,
                2,
                "has 2 Models open and its windows show 1",
            ),
            (
                "no tab for the active Model",
                (main_window(),),
                self.FIXTURE,
                1,
                "has 1 Models open and its windows show 0",
            ),
            ("no window listed", (), self.FIXTURE, 1, "main window is not listed"),
        )
        for name, windows, active, known, expected in cases:
            with (
                self.subTest(name),
                self.host(*windows, active=active, known=known),
                self.assertRaisesRegex(hb.BridgeError, expected) as raised,
            ):
                hb.guard_open_documents("2027", "quit")
            self.assertIn(hb.DISCARD_FLAG, str(raised.exception))

    def test_an_unreadable_window_list_is_refused(self) -> None:
        with (
            self.host(error=WindowError("AXWindows could not be read: SketchUp did not answer")),
            self.assertRaisesRegex(hb.BridgeError, "could not be read .*SketchUp did not answer"),
        ):
            hb.guard_open_documents("2027", "launch")


class CheckedQuitTest(TabbedHost):
    """Without the flag, only the fixture the guard checked may be closed, whatever opens in between."""

    def quit(self, *listings: list[Node], closes: str = "true", ends: bool = True) -> list[str]:
        """`listings` is what is open before the close and after it. Returns the Ruby that was asked to run."""
        self.asked: list[str] = []
        documents = [
            {"open": bool(self.names(windows)), "id": "1:7", "path": self.FIXTURE, "title": "alpha"}
            for windows in listings
        ]
        step = [0]

        def evaluate(_version: str, code: str, **_options: float) -> object:
            now = min(step[0], len(listings) - 1)
            return documents[now] if code == hb.ACTIVE_DOCUMENT else len(self.names(listings[now]))

        def read_windows(_pid: int, **_options: int) -> list[Node]:
            return listings[min(step[0], len(listings) - 1)]

        def close(_version: str, code: str, **_options: float) -> str:
            self.asked.append(code)
            step[0] += 1
            return closes

        def request(_state: object, payload: dict[str, str], **_options: float) -> None:
            self.asked.append(payload["code"])

        with (
            patch.object(
                hb, "sketchup_pids", side_effect=lambda _v: [] if ends and hb.QUIT_IF_NONE_OPEN in self.asked else [PID]
            ),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "evaluate", side_effect=evaluate),
            patch.object(host_windows, "read_windows", side_effect=read_windows),
            patch.object(hb, "run_with_dialog_guard", side_effect=close),
            patch.object(hb, "request", side_effect=request),
            patch.object(hb.os, "kill", side_effect=AssertionError("SketchUp was killed")),
            patch.object(hb.time, "sleep"),
        ):
            self.outcome = hb.quit_sketchup("2027")
        return self.asked

    @staticmethod
    def names(windows: list[Node]) -> list[str]:
        return [model.name for model in host_windows.open_models(windows)]

    CLOSE = f"{hb.CLOSE_CHECKED}.call('1:7', '{TabbedHost.FIXTURE}', '{TabbedHost.FIXTURE}', 'drop')"

    def test_the_checked_fixture_is_closed_by_its_path_then_sketchup_quits(self) -> None:
        self.assertEqual(self.quit([main_window("alpha")], [main_window()]), [self.CLOSE, hb.QUIT_IF_NONE_OPEN])
        self.assertEqual(self.outcome, "SketchUp quit cleanly (closed 1 documents)")

    def test_a_document_opened_since_the_check_is_never_closed_and_sketchup_is_left_running(self) -> None:
        with self.assertRaisesRegex(hb.BridgeError, "active Model changed after it was checked"):
            self.quit([main_window("alpha")], closes="false")
        self.assertEqual(self.asked, [self.CLOSE])
        with self.assertRaisesRegex(hb.BridgeError, r"another document may be open \(house\)"):
            self.quit([main_window("alpha")], [main_window("house")])
        self.assertEqual(self.asked, [self.CLOSE])

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the step")
    def test_a_document_opened_just_before_the_quit_stops_it(self) -> None:
        for active, expected in (("nil", "quit"), ("Object.new", "")):
            script = (
                f"module Sketchup; def self.active_model; {active}; end; def self.quit; print 'quit'; end; end; "
                f"module UI; def self.start_timer(*); yield; end; end; {hb.QUIT_IF_NONE_OPEN}"
            )
            done = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=True)
            self.assertEqual(done.stdout, expected)

    def test_a_sketchup_that_does_not_quit_is_not_killed(self) -> None:
        with self.assertRaisesRegex(hb.BridgeError, f"left running.*{hb.DISCARD_FLAG}"):
            self.quit([main_window("alpha")], [main_window()], ends=False)


class OtherSpaceTest(TabbedHost):
    """An app on another Space is in front, and Accessibility lists SketchUp's main window only on its own Space."""

    NAMELESS = Node("AXWindow")  # all that 27.0.300 listed from there
    AWAY = "main window is not listed"
    STAYS_LISTED_S = 0.7  # macOS slides from one Space to the other

    def run_away(
        self,
        command: Callable[[], object],
        *windows: Node,
        returns_after: float = 1.5,
        known: int = 1,
        away: Node | Exception = NAMELESS,
        bridge: bool = True,
        front: int | None = MAIL,
    ) -> None:
        """Run `command`. The windows are listed `returns_after` seconds after SketchUp comes to the front, and for
        `STAYS_LISTED_S` after it leaves. `events` is what happened to the front and to the document."""
        self.events: list[str] = []
        self.front, self.now, moved_at = front, 1000.0, [0.0]
        listed, active, shown = [list(windows)], [self.FIXTURE], [False]

        def move(pid: int) -> bool:
            self.front, moved_at[0] = pid, self.now
            self.events.append("SketchUp in front" if pid == PID else "focus back")
            return True

        def read_windows(_pid: int, **_options: int) -> list[Node]:
            since = self.now - moved_at[0]
            shown[0] = since >= returns_after if self.front == PID else shown[0] and since < self.STAYS_LISTED_S
            if shown[0]:
                return listed[0]
            if isinstance(away, Exception):
                raise away
            return [away]

        def evaluate(_version: str, code: str, **_options: float) -> object:
            if code == hb.ACTIVE_DOCUMENT:
                title = Path(active[0]).stem
                return {"open": bool(active[0]), "id": "1:7", "path": active[0], "title": title}
            if code == hb.TabPerModel.KNOWN_MODELS:
                return known if active[0] else 0
            if code.startswith(hb.TabPerModel.CLOSE_THEN_OPEN):
                self.events.append("swapped")
                active[0] = str(self.model)
            return True

        def close(_version: str, _code: str, **_options: float) -> str:
            self.events.append("closed")
            listed[0], active[0] = [main_window()], ""
            return "true"

        with TemporaryDirectory() as directory:
            self.model = Path(directory) / "next.skp"
            self.model.write_text("next")
            with (
                patch.object(hb, "sketchup_pids", side_effect=lambda _version: [] if "quit" in self.events else [PID]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"} if bridge else None),
                patch.object(hb, "refuse_stale_install"),
                patch.object(hb, "frontmost_process", side_effect=lambda: self.front),
                patch.object(hb, "restore_process", side_effect=move),
                patch.object(hb, "evaluate", side_effect=evaluate),
                patch.object(hb, "run_with_dialog_guard", side_effect=close),
                patch.object(hb, "request", side_effect=lambda *_args, **_options: self.events.append("quit")),
                patch.object(host_windows, "read_windows", side_effect=read_windows),
                patch.object(hb.time, "monotonic", side_effect=lambda: self.now),
                patch.object(hb.time, "sleep", side_effect=lambda seconds: setattr(self, "now", self.now + seconds)),
            ):
                command()

    def swap(self) -> None:
        hb.swap("2027", self.model, None, 60.0)

    @staticmethod
    def quit() -> None:
        hb.quit_sketchup("2027")

    def test_swap_comes_forward_once_waits_for_the_window_and_gives_the_focus_back(self) -> None:
        self.run_away(self.swap, main_window("alpha"))
        self.assertEqual(self.events, ["SketchUp in front", "swapped", "focus back"])

    def test_swap_with_the_discard_flag_comes_forward_too(self) -> None:
        self.run_away(
            lambda: hb.swap("2027", self.model, None, 60.0, discard_open_documents=True), main_window("alpha")
        )
        self.assertEqual(self.events, ["SketchUp in front", "swapped", "focus back"])

    def test_quit_gives_the_focus_back_before_sketchup_ends(self) -> None:
        self.run_away(self.quit, main_window("alpha"))
        self.assertEqual(self.events, ["SketchUp in front", "closed", "focus back", "quit"])

    def test_a_second_check_soon_after_the_first_comes_forward_again(self) -> None:
        # As `launch` does. In 27.0.300 the window was still listed when the second began, and gone when it read.
        def check_twice() -> None:
            for _ in range(2):
                with hb.TabPerModel.in_reach("2027"):
                    self.now += 0.5
                    hb.guard_open_documents("2027", "launch")

        self.run_away(check_twice, main_window("alpha"))
        self.assertEqual(self.events, ["SketchUp in front", "focus back"] * 2)

    def test_a_window_that_does_not_come_is_refused_and_activating_is_offered_before_discarding(self) -> None:
        for command in (self.swap, self.quit):
            with self.subTest(command.__name__), self.assertRaisesRegex(hb.BridgeError, self.AWAY) as raised:
                self.run_away(command, main_window("alpha"), returns_after=60.0)
            self.assertEqual(self.events, ["SketchUp in front", "focus back"])
            self.assertLessEqual(self.now, 1000.0 + hb.WINDOW_RETURNS_S + hb.SHOW_INTERVAL_S)
            message = str(raised.exception)
            activate = message.index('tell application id "com.sketchup.SketchUp.2027" to activate')
            self.assertLess(activate, message.index(hb.DISCARD_FLAG))

    def test_a_second_document_found_there_is_refused(self) -> None:
        for windows, known in (((main_window("alpha", "house"),), 2), ((main_window("alpha"),), 2)):
            for command in (self.swap, self.quit):
                with self.assertRaisesRegex(hb.BridgeError, "alpha, house|has 2 Models open"):
                    self.run_away(command, *windows, known=known)
                self.assertEqual(self.events, ["SketchUp in front", "focus back"])

    def test_nothing_else_brings_sketchup_forward(self) -> None:
        unreadable = Node("AXWindow", title="house")
        cases: tuple[tuple[Node | Exception, bool, str], ...] = (
            (WindowError("this terminal app has no Accessibility permission"), True, "no Accessibility permission"),
            (Node("AXWindow", children=(*main_window("alpha").children, floating("").children[0])), True, "no tab bar"),
            (unreadable, False, "bridge is not answering"),
        )
        for away, bridge, message in cases:
            with self.subTest(message), self.assertRaisesRegex(hb.BridgeError, message):
                self.run_away(self.quit, main_window("alpha"), away=away, bridge=bridge)
            self.assertEqual(self.events, [])
        with self.assertRaisesRegex(hb.BridgeError, self.AWAY):  # no app to hand the focus back to
            self.run_away(self.quit, main_window("alpha"), front=None)
        self.assertEqual(self.events, [])


class TabbedShowModelTest(TabbedHost):
    def show(self, wanted: str, *titles: str, click: Exception | None = None, fronts: bool = True) -> dict[str, object]:
        """`titles` answers each read of the active Model's title, the last one from then on."""
        reads = list(titles)
        fronted: list[int] = []

        def front(pid: int) -> bool:
            fronted.append(pid)
            return pid != PID or fronts

        with (
            self.host(main_window("alpha", "beta"), known=2),
            patch.object(hb, "frontmost_process", return_value=MAIL),
            patch.object(hb, "restore_process", side_effect=front),
            patch.object(hb, "bridge_read", return_value=lambda *_a: reads.pop(0) if len(reads) > 1 else reads[0]),
            patch.object(host_windows, "click_model", side_effect=click) as self.click,
            patch.object(hb.time, "sleep"),
        ):
            result = hb.show_model("2027", wanted, 0.5)
        self.fronted = fronted
        return result

    def test_another_tab_is_clicked_once_and_focus_goes_back(self) -> None:
        result = self.show("bet", "alpha", "alpha", "beta")

        self.assertEqual((result["ending"], result["shown"], result["restored"]), ("shown", "beta", True))
        self.click.assert_called_once_with(PID, "beta")
        self.assertEqual(self.fronted, [PID, MAIL])

    def test_the_active_model_is_shown_without_a_click_or_the_front(self) -> None:
        self.assertEqual(self.show("beta", "beta")["ending"], "shown")
        self.click.assert_not_called()
        self.assertNotIn(PID, self.fronted)

    def test_a_refused_click_is_reported_and_focus_goes_back(self) -> None:
        result = self.show("beta", "alpha", click=WindowError("something else covers 'beta'"))

        self.assertEqual((result["ending"], result["restored"]), ("raise_failed", True))
        self.assertIn("something else covers", str(result["error"]))
        self.click.assert_called_once()
        result = self.show("beta", "alpha", fronts=False)
        self.assertIn("could not be brought to the front", str(result["error"]))
        self.click.assert_not_called()


class TabbedSwapTest(TabbedHost):
    def setUp(self) -> None:
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.model = Path(directory.name) / "next.skp"
        self.model.write_text("next")

    def test_a_file_any_sketchup_has_open_is_refused_before_it_is_overwritten(self) -> None:
        # SketchUp 2027 locks each file it opens, and asks a question that blocks Ruby about a locked one.
        source = self.model.with_name("blank.skp")
        source.write_text("fresh")
        with (
            self.host(main_window("alpha")),
            patch.object(hb, "refuse_stale_install"),
            patch.object(hb.TabPerModel, "replace") as replace,
            self.model.open("rb") as held,
        ):
            fcntl.flock(held, fcntl.LOCK_SH)
            with self.assertRaisesRegex(hb.BridgeError, r"next\.skp is already open in a SketchUp"):
                hb.swap("2027", self.model, source, 60.0)
            replace.assert_not_called()
            self.assertEqual(self.model.read_text(), "next")
            with (
                patch.object(hb, "quit_sketchup", return_value=""),
                patch.object(hb, "sketchup_pids", return_value=[]),
                patch("builtins.print"),
                self.assertRaisesRegex(hb.BridgeError, "refusing to launch"),
            ):
                hb.launch("2027", self.model, source, 60.0)
            self.assertEqual(self.model.read_text(), "next")
        hb.refuse_locked(self.model, "swap")

    def test_the_open_file_can_be_reopened_but_not_overwritten(self) -> None:
        source = self.model.with_name("blank.skp")
        source.write_text("fresh")
        with (
            self.host(main_window("next"), active=str(self.model)),
            patch.object(hb, "refuse_stale_install"),
            patch.object(hb.TabPerModel, "replace") as replace,
            self.model.open("rb") as held,
        ):
            fcntl.flock(held, fcntl.LOCK_SH)  # the lock of the SketchUp that reopens it
            hb.swap("2027", self.model, None, 60.0)
            replace.assert_called_once()
            with self.assertRaisesRegex(hb.BridgeError, "already open"):
                hb.swap("2027", self.model, source, 60.0)
            replace.assert_called_once()
        self.assertEqual(self.model.read_text(), "next")

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the step")
    def test_the_old_model_is_closed_before_the_next_opens_and_no_other_is_touched(self) -> None:
        stub = (
            "def Process.pid; 1; end; class M; attr_reader :path; def initialize(path); @path = path.delete('!'); "
            "@id = path.end_with?('!') ? 8 : 7; end; def object_id; @id; end; def active_path; nil; end; "
            "def modified?; path == 'edited'; end; "
            "def close(discard); $steps << [:close, path, discard]; $open.shift; end; end; "
            "module Sketchup; module Model; LOAD_STATUS_SUCCESS = 0; LOAD_STATUS_SUCCESS_MORE_RECENT = 1; end; "
            "def self.active_model; $open.first; end; "
            "def self.open_file(path, with_status:); $steps << [:open, path]; $status; end; end; "
        )
        cases = (
            (["a"], 0, 'true [[:close, "a", true], [:open, "b"]]'),
            (["a"], "false", r'could not open b .*old Model is closed.* \[\[:close, "a", true\], \[:open, "b"\]\]'),
            (["other"], 0, r"nothing was closed \[\]"),
            (["a!"], 0, r"nothing was closed \[\]"),  # another Model at the same path
            (["a", "c"], 0, r'b was not opened \[\[:close, "a", true\]\]'),
            (["edited"], 0, r"edited has changes that are not on disk, so it was left open.* \[\]"),
        )
        for documents, status, expected in cases:
            old = "edited" if "edited" in documents else "a"
            script = (
                f"{stub}$steps = []; $status = {status}; $open = {documents}.map {{ |path| M.new(path) }}; "
                f"said = begin; {hb.TabPerModel.CLOSE_THEN_OPEN}.call('b', '1:7', '{old}', '{old}', 'refuse'); "
                "rescue => e; e.message; end; "
                'puts "#{said} #{$steps.inspect}"'
            )
            with TemporaryDirectory() as folder:
                for name in documents:
                    (Path(folder) / name).touch()
                done = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=True, cwd=folder)
            self.assertRegex(done.stdout, expected if status != 0 or documents != ["a"] else re.escape(expected))


class WelcomeTest(unittest.TestCase):
    """SketchUp that is not signed in stops at its Welcome window, where no wait can end well."""

    def wait(self, *readings: list[str] | Exception) -> float:
        """The seconds until `wait` gave up; each reading is one second's window titles, the last from then on."""
        now, left = [0.0], list(readings)

        def read_windows(_pid: int, depth: int) -> list[Node]:
            self.assertEqual(depth, 0)
            reading = left.pop(0) if len(left) > 1 else left[0]
            if isinstance(reading, Exception):
                raise reading
            return [Node(title=title, subrole="AXDialog" if title == hb.WELCOME_WINDOW else MODEL) for title in reading]

        with (
            patch.object(hb, "read_state", return_value=None),
            patch.object(hb, "sketchup_pids", return_value=[PID]),
            patch.object(host_windows, "read_windows", side_effect=read_windows),
            patch.object(hb.time, "monotonic", side_effect=lambda: now[0]),
            patch.object(hb.time, "sleep", side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds)),
        ):
            try:
                hb.wait("2027", 60.0)
            except (hb.BridgeError, TimeoutError) as error:
                self.error = error
        return now[0]

    def test_a_launch_stuck_at_the_welcome_window_ends_early_and_says_what_to_do(self) -> None:
        self.assertEqual(self.wait([hb.WELCOME_WINDOW]), hb.WELCOME_GRACE_S)
        self.assertIsInstance(self.error, hb.BridgeError)
        self.assertRegex(str(self.error), "launch again. If it stops here again, open SketchUp 2027 and sign in")

    def test_a_passing_welcome_window_a_model_or_an_unreadable_list_keeps_waiting(self) -> None:
        passing = ([hb.WELCOME_WINDOW], [hb.WELCOME_WINDOW], [])
        opened = ([hb.WELCOME_WINDOW, "alpha - SketchUp 2027"],)
        untitled = ([hb.WELCOME_WINDOW, ""],)
        for readings in (passing, opened, untitled, (WindowError("SketchUp did not answer"),)):
            self.assertEqual(self.wait(*readings), 60.0)
            self.assertIsInstance(self.error, TimeoutError)

    def past_welcome(self, *readings: list[str] | None, press: Callable[[list[int]], None] | None = None) -> bool:
        """What `opens_past_welcome` answers. Each reading is one look at the windows, None once SketchUp has gone, and
        the last holds from then on. `self.pressed` is what was pressed, and `self.waited` the seconds it took."""
        now, left, running = [0.0], list(readings), [PID]
        self.pressed: list[str] = []

        def read_windows(_pid: int, depth: int) -> list[Node]:
            reading = left.pop(0) if len(left) > 1 else left[0]
            if reading is None:
                running.clear()
                raise WindowError("SketchUp did not answer")
            close = Node("AXButton", subrole="AXCloseButton")
            return [Node(title=t, subrole="" if t == hb.WELCOME_WINDOW else MODEL, children=(close,)) for t in reading]

        def press_quit(_pid: int) -> None:
            self.pressed.append("Quit")
            running.clear()

        with (
            patch.object(hb, "sketchup_pids", side_effect=lambda _version: list(running)),
            patch.object(host_windows, "read_windows", side_effect=read_windows),
            patch.object(host_windows, "act", side_effect=lambda _node, _action: self.pressed.append("close")),
            patch.object(host_windows, "press_quit", side_effect=press_quit),
            patch.object(hb.os, "kill", side_effect=AssertionError("SketchUp was killed")),
            patch.object(hb.time, "monotonic", side_effect=lambda: now[0]),
            patch.object(hb.time, "sleep", side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds)),
            patch("builtins.print"),
        ):
            opened = hb.opens_past_welcome("2026")
        self.waited = now[0]
        return opened

    def test_closing_the_welcome_window_lets_sketchup_open_the_model_it_was_given(self) -> None:
        # SketchUp 26.1.188 shows no window for two seconds in between, when its Quit item would end it.
        welcome = [hb.WELCOME_WINDOW]
        self.assertTrue(self.past_welcome(welcome, welcome, [], [], [], [], ["house.skp - SketchUp 2026"]))
        self.assertEqual((self.pressed, self.waited), (["close"], 2.0))
        self.assertTrue(self.past_welcome([*welcome, "house"]))
        self.assertEqual(self.pressed, [])  # a Model opened by itself

    def test_a_sketchup_with_nothing_to_open_is_ended_soon(self) -> None:
        welcome = [hb.WELCOME_WINDOW]
        self.assertFalse(self.past_welcome(welcome, welcome, None))
        self.assertEqual((self.pressed, self.waited), (["close"], 0.5))  # as SketchUp 2027 ends
        self.assertFalse(self.past_welcome(welcome, welcome, []))
        self.assertEqual((self.pressed, self.waited), (["close", "Quit"], hb.OPENS_AFTER_WELCOME_S))

    def test_a_welcome_window_that_went_by_itself_leaves_sketchup_alone(self) -> None:
        # No window listed can also mean that its Model is on another Space.
        self.assertFalse(self.past_welcome([]))
        self.assertFalse(self.past_welcome([hb.WELCOME_WINDOW], []))
        self.assertEqual(self.pressed, [])

    def test_a_question_left_by_the_welcome_window_is_not_answered_by_quitting(self) -> None:
        self.assertFalse(self.past_welcome([hb.WELCOME_WINDOW], [hb.WELCOME_WINDOW], [hb.WELCOME_WINDOW]))
        self.assertEqual(self.pressed, ["close"])

    def test_launch_goes_on_only_when_the_model_opens(self) -> None:
        stuck, state = hb.StoppedAtWelcome("stopped at its Welcome window"), {"port": 1, "pid": PID}
        for opened, expected in ((True, state), (False, stuck)):
            with (
                self.subTest(opened),
                patch.object(hb, "wait_for_launch", side_effect=[stuck, state]),
                patch.object(hb, "opens_past_welcome", return_value=opened),
            ):
                if opened:
                    self.assertEqual(hb.wait_past_welcome("2026", 60.0), expected)
                else:
                    with self.assertRaises(hb.StoppedAtWelcome):
                        hb.wait_past_welcome("2026", 60.0)

    def test_quitting_at_the_welcome_window_closes_the_model_that_opens_then(self) -> None:
        # Without a bridge there is nothing to ask before that window goes, and the kill is the last resort.
        for opened, closed in ((True, 1), (False, 0)):
            running = iter([[PID], []])
            with (
                self.subTest(opened),
                patch.object(hb, "read_state", return_value=None),
                patch.object(hb, "sketchup_pids", side_effect=lambda _version, now=running: next(now)),
                patch.object(hb, "stopped_at_welcome", return_value=True),
                patch.object(hb, "opens_past_welcome", return_value=opened),
                patch.object(hb, "wait", return_value={"port": 1}),
                patch.object(hb, "request"),
                patch.object(hb, "close_documents", return_value="closed 1 documents") as close,
                patch.object(hb.time, "sleep"),
            ):
                self.assertRegex(hb.quit_sketchup("2027", discard_open_documents=True), "quit cleanly")
            self.assertEqual(close.call_count, closed)


class VersionDifferencesTest(unittest.TestCase):
    def test_only_the_version_section_asks_which_sketchup_it_is(self) -> None:
        # One place to delete when SketchUp 2026 is dropped.
        source = (hb.REPO_ROOT / "tools/hostkit/host_bridge.py").read_text()
        start, end = (source.index(f"- {title}\n") for title in ("SketchUp version differences", "lifecycle"))
        outside = source[:start] + source[end:]

        self.assertNotRegex(outside, r"int\(version\)|FIRST_TABBED_VERSION|WindowPerModel|TabPerModel")
        self.assertIs(hb.model_layout("2026"), hb.WindowPerModel)
        self.assertIs(hb.model_layout("2027"), hb.TabPerModel)


if __name__ == "__main__":
    unittest.main()
