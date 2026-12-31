"""Exercise the bridge client's transport and dialog guard without SketchUp, a port or a clock.

The client is what every host gate runs through, so a defect here reads as a host defect. The
socket, the child process, System Events and the clock are all replaced: what is under test is
the client's own decisions, not the machine it usually talks to.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import io
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from collections.abc import Callable, Generator, Iterator
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import ClassVar, Self
from unittest.mock import MagicMock, call, patch

import host_bridge as hb

# Process ids. SKETCHUP is the version under test; SKETCHUP_2027 is another version beside it.
SKETCHUP, SKETCHUP_2027, MAIL, TERMINAL, RHINO = 4242, 2700, 100, 200, 300


@contextlib.contextmanager
def window_list(ok: bool, titles: str, shows: str = "") -> Generator[MagicMock]:
    """What the window list answers: a window for each line of `titles`, or the reason it cannot be read. Each window
    shows the file `shows`."""
    windows = [hb.host_windows.Node("AXWindow", title=title) for title in titles.splitlines()]
    failure = None if ok else hb.host_windows.WindowError(titles)
    with (
        patch.object(hb.host_windows, "read_windows", return_value=windows, side_effect=failure) as read,
        patch.object(hb.host_windows, "document_path", return_value=shows),
    ):
        yield read


def opens(path: Path, title: str | None = None) -> Callable[..., object]:
    """`evaluate` on a host whose active Model reports `path`, and is called `title` or else what that file is."""
    active = {"open": True, "id": "1:7", "path": str(path), "title": path.stem if title is None else title}
    return lambda _version, code, **_options: active if code == hb.ACTIVE_DOCUMENT else None


class DefaultVersionTest(unittest.TestCase):
    """Every command acts on the same SketchUp when none is named. A bridge installed into one version and a launch of
    another would look like a bridge that does not answer."""

    def test_the_installers_and_the_host_kit_default_to_the_same_version(self) -> None:
        makefile = (hb.REPO_ROOT / "Makefile").read_text()
        build = (hb.REPO_ROOT / "tools" / "rbz" / "build.py").read_text()

        self.assertIn(f"\nSKETCHUP_VERSION ?= {hb.DEFAULT_VERSION}\n", makefile)
        self.assertIn(f'"--sketchup-version", default="{hb.DEFAULT_VERSION}"', build)

    def test_no_other_host_kit_tool_has_a_version_of_its_own(self) -> None:
        for tool in sorted((hb.REPO_ROOT / "tools" / "hostkit").glob("*.py")):
            with self.subTest(tool.name):
                self.assertNotRegex(tool.read_text(), r"""(?m)default=["']20\d\d|^VERSION = """)


class FakeSocket:
    """A connection that answers once, in as many chunks as the test asks for."""

    def __init__(self, chunks: list[bytes]) -> None:
        self.chunks = list(chunks)
        self.sent = b""

    def __enter__(self) -> Self:
        return self

    def __exit__(self, *_exception: object) -> None:
        self.chunks = []

    def sendall(self, payload: bytes) -> None:
        self.sent += payload

    def settimeout(self, _seconds: float) -> None:
        pass

    def recv(self, _size: int) -> bytes:
        return self.chunks.pop(0) if self.chunks else b""


class FakeChild:
    """A child process that stays alive for `alive_polls` polls, then exits with `returncode`."""

    def __init__(self, alive_polls: int, returncode: int = 0, out: bytes = b"saved\n") -> None:
        self.alive_polls = alive_polls
        self.returncode = returncode
        self.out = out
        self.killed = False

    def poll(self) -> int | None:
        if self.alive_polls > 0:
            self.alive_polls -= 1
            return None
        return self.returncode

    def communicate(self) -> tuple[bytes, bytes]:
        return self.out, b""

    def kill(self) -> None:
        self.killed = True


class FakeClock:
    """A clock that only advances when the code under test sleeps."""

    def __init__(self) -> None:
        self.now = 1000.0

    def monotonic(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.now += seconds


class Desk:
    """Which process is in front, and every change the code under test asked for."""

    def __init__(self, front: int | None) -> None:
        self.front = front
        self.moves: list[int] = []
        self.bundles: list[str] = []

    def move(self, pid: int) -> bool:
        self.front = pid
        self.moves.append(pid)
        return True

    def activate(self, bundle: str) -> None:
        self.bundles.append(bundle)
        self.move(SKETCHUP)

    @contextlib.contextmanager
    def patched(self) -> Generator[None]:
        with (
            patch.object(hb, "frontmost_process", side_effect=lambda: self.front),
            patch.object(hb, "restore_process", side_effect=self.move),
            patch.object(hb, "activate_app", side_effect=self.activate),
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb.time, "sleep"),
        ):
            yield


class ReadStateTest(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        support = Path(self.directory.name)
        patcher = patch.object(hb, "SUPPORT", support)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.path = hb.state_path("2026")
        self.path.parent.mkdir(parents=True)

    def write_state(self, pid: int) -> None:
        self.path.write_text(json.dumps({"pid": pid, "port": 51000, "token": "t"}))

    def test_no_state_file_means_no_bridge(self) -> None:
        self.assertIsNone(hb.read_state("2026"))

    def test_a_state_file_for_a_dead_process_is_not_a_live_bridge(self) -> None:
        # The file outlives the process it describes: SketchUp can be killed, or crash, and the
        # client must not report a bridge that nothing is listening on.
        self.write_state(2_000_000_000)
        self.assertIsNone(hb.read_state("2026"))

    def test_a_state_file_naming_a_process_group_or_an_impossible_pid_is_not_a_live_bridge(self) -> None:
        for pid in (0, -1, 99_999_999_999_999_999_999):
            with self.subTest(pid=pid):
                self.write_state(pid)
                self.assertIsNone(hb.read_state("2026"))

    def test_a_state_file_for_a_live_process_is_returned(self) -> None:
        self.write_state(os.getpid())  # this process: alive, and signalable without privileges
        state = hb.read_state("2026")
        assert state is not None
        self.assertEqual(state["port"], 51000)


class RequestTest(unittest.TestCase):
    state: ClassVar[dict[str, object]] = {"pid": 1, "port": 51000, "token": "secret-token"}

    def send(self, chunks: list[bytes]) -> FakeSocket:
        sock = FakeSocket(chunks)
        with patch.object(hb.socket, "create_connection", return_value=sock):
            self.reply = hb.request(self.state, {"code": ":ok"}, timeout=5.0)
        return sock

    def test_the_token_is_added_and_one_newline_terminated_line_is_sent(self) -> None:
        sock = self.send([b'{"ok":true,"value":1}\n'])

        self.assertEqual(sock.sent.count(b"\n"), 1)
        self.assertEqual(json.loads(sock.sent.decode()), {"code": ":ok", "token": "secret-token"})
        self.assertEqual(self.reply, {"ok": True, "value": 1})

    def test_a_reply_split_across_chunks_is_reassembled(self) -> None:
        # The bridge answers with whole result documents, which run past one recv.
        self.send([b'{"ok":true,"val', b'ue":{"a":1}}', b"\n"])

        self.assertEqual(self.reply, {"ok": True, "value": {"a": 1}})

    def test_a_closed_connection_with_no_reply_is_an_error_not_an_empty_result(self) -> None:
        with self.assertRaises(ConnectionError):
            self.send([])


class EvaluateTest(unittest.TestCase):
    def test_without_a_live_state_file_evaluate_refuses_before_connecting(self) -> None:
        with patch.object(hb, "read_state", return_value=None), self.assertRaises(hb.BridgeError):
            hb.evaluate("2026", ":ok")

    def test_a_ruby_error_reply_becomes_a_bridge_error_carrying_the_backtrace(self) -> None:
        answer = {"ok": False, "error": "NoMethodError", "backtrace": ["a.rb:1", "b.rb:2"]}
        with patch.object(hb, "reply", return_value=answer), self.assertRaises(hb.BridgeError) as raised:
            hb.evaluate("2026", "nope")

        self.assertIn("NoMethodError", str(raised.exception))
        self.assertIn("a.rb:1", str(raised.exception))

    def test_inspect_text_is_returned_when_the_value_did_not_serialize(self) -> None:
        with patch.object(hb, "reply", return_value={"ok": True, "result": "#<Sketchup::Model>"}):
            self.assertEqual(hb.evaluate("2026", "m"), "#<Sketchup::Model>")


class WaitReadTest(unittest.TestCase):
    """A wait poll is one eval: a host error is a read failure, a missing bridge is a lost connection."""

    def test_a_ruby_error_reply_is_a_read_error_and_a_value_is_returned(self) -> None:
        read = hb.bridge_read("2026")
        with patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}):
            with (
                patch.object(hb, "request", return_value={"ok": False, "error": "NameError"}),
                self.assertRaises(hb.host_wait.ReadError),
            ):
                read(":x", 1.0)
            with patch.object(hb, "request", return_value={"ok": True, "value": {"busy": None}}) as sent:
                self.assertEqual(read(":x", 2.5), {"busy": None})
        self.assertAlmostEqual(sent.call_args.kwargs["timeout"], 2.5, delta=0.1, msg="the request gets what is left")
        self.assertLessEqual(sent.call_args.kwargs["timeout"], 2.5)

    def test_no_live_bridge_is_a_connection_error(self) -> None:
        with patch.object(hb, "read_state", return_value=None), self.assertRaises(ConnectionError):
            hb.bridge_read("2026")(":x", 1.0)

    def test_a_malformed_state_file_or_truncated_reply_is_a_lost_bridge_not_a_crash(self) -> None:
        read = hb.bridge_read("2026")
        with (
            patch.object(hb, "read_state", side_effect=json.JSONDecodeError("partial", "{", 1)),
            self.assertRaises(ConnectionError),
        ):
            read(":x", 1.0)
        with (
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb.socket, "create_connection", return_value=FakeSocket([b'{"ok":tr'])),
            self.assertRaises(ConnectionError),
        ):
            read(":x", 1.0)

    def test_a_state_document_of_the_wrong_shape_is_a_lost_bridge(self) -> None:
        read = hb.bridge_read("2026")
        for state in ([], {"port": "invalid", "token": "t"}, {"port": 1}):
            with (
                self.subTest(state=state),
                patch.object(hb, "read_state", return_value=state),
                self.assertRaises(ConnectionError),
            ):
                read(":x", 1.0)

    def test_an_oversized_poll_reply_is_malformed_not_parsed(self) -> None:
        big = [b'{"ok":true,"value":"', b"x" * (hb.MAX_WHOLE_REPLY_BYTES + 1), b'"}\n']
        with (
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb.socket, "create_connection", return_value=FakeSocket(big)),
            self.assertRaises(ConnectionError),
        ):
            hb.bridge_read("2026")(":x", 1.0)

    def test_finding_the_bridge_counts_against_the_budget(self) -> None:
        def slow_state(_version: str) -> dict[str, object]:
            time.sleep(0.15)
            return {"port": 1, "token": "t"}

        with (
            patch.object(hb, "read_state", side_effect=slow_state),
            patch.object(hb, "request") as sent,
            self.assertRaises(TimeoutError),
        ):
            hb.bridge_read("2026")(":x", 0.1)
        sent.assert_not_called()

    def test_a_whole_request_deadline_bounds_a_slow_multipart_reply(self) -> None:
        # A real loopback socket: the reply arrives in three parts 200 ms apart, so each recv alone would
        # fit a 300 ms per-operation timeout while the request as a whole does not.
        server = socket.socket()
        server.bind(("127.0.0.1", 0))
        server.listen(1)

        def answer() -> None:
            connection, _address = server.accept()
            with connection:
                connection.recv(65536)
                for part in (b'{"ok":true,', b'"value":1', b"}\n"):
                    time.sleep(0.2)
                    with contextlib.suppress(OSError):  # the client has given up by the last part
                        connection.sendall(part)

        thread = threading.Thread(target=answer, daemon=True)
        thread.start()
        state = {"port": server.getsockname()[1], "token": "t"}
        started = time.monotonic()
        with self.assertRaises(TimeoutError):
            hb.request(state, {"code": ":x"}, timeout=0.3, whole=True)
        self.assertLess(time.monotonic() - started, 0.45)
        thread.join(2)
        server.close()


class DialogGuardTest(unittest.TestCase):
    """The guard exists because SketchUp's Purge Unused prompt blocks the save it was asked for."""

    def guard(self, child: FakeChild, **options: float) -> tuple[str, list[int], FakeChild]:
        clock = FakeClock()
        keys: list[int] = []
        with (
            patch.object(hb, "evaluate_in_background", return_value=child),
            patch.object(hb, "send_key", side_effect=lambda _version, key: keys.append(key)),
            patch.object(hb.time, "monotonic", clock.monotonic),
            patch.object(hb.time, "sleep", clock.sleep),
        ):
            return hb.run_with_dialog_guard("2026", ":ok", **options), keys, child

    def test_a_reply_within_escape_after_never_sends_a_key(self) -> None:
        out, keys, _ = self.guard(FakeChild(alive_polls=2))

        self.assertEqual(out, "saved")
        self.assertEqual(keys, [])

    def test_escape_goes_to_sketchup_once_per_second_after_the_grace_period(self) -> None:
        _out, keys, _ = self.guard(FakeChild(alive_polls=6), escape_after=3.0)

        # Polls at 1s to 6s: the first three are inside the grace period, the last three are not.
        self.assertEqual(keys, [hb.ESCAPE_KEY_CODE] * 3)

    def test_a_child_that_never_returns_is_killed_and_reported_as_an_open_dialog(self) -> None:
        child = FakeChild(alive_polls=100)
        with self.assertRaises(hb.BridgeError) as raised:
            self.guard(child, timeout=10.0)

        self.assertTrue(child.killed)
        self.assertIn("dialog may still be open", str(raised.exception))

    def test_a_failed_child_reports_its_own_error_rather_than_a_guard_timeout(self) -> None:
        with self.assertRaises(hb.BridgeError) as raised:
            self.guard(FakeChild(alive_polls=1, returncode=1, out=b"ERROR RuntimeError\n"))

        self.assertIn("RuntimeError", str(raised.exception))


class QuitTest(unittest.TestCase):
    """Every open document is closed before the quit; no document still means a clean quit."""

    FIXTURE = "/private/tmp/a09.skp"
    CLOSE = f"{hb.CLOSE_ACTIVE}.call('1:7', '{FIXTURE}', '{FIXTURE}', 'drop')"

    def quit_with(
        self,
        replies: list[object],
        active: Callable[[list[str]], str] = lambda _calls: "another-document",
        windows: list[str] | None = None,
        path: str = FIXTURE,
        then: str | None = None,
        shows: str | None = None,
        listed: int = 1,
    ) -> tuple[str, list[str]]:
        """`active` answers the active-document check, given the calls so far; `windows` answers each raise. The open
        document is the one at `path`, and the one at `then` after the first close step. Each of the `listed` document
        windows shows the file `shows`, or else the open document's."""

        def document() -> dict[str, object]:
            now = then if then is not None and calls else path
            return {"open": True, "id": "1:7", "path": now, "title": Path(now).stem, "modified": True}

        calls: list[str] = []
        answers = iter(replies)
        raises = iter(windows or [])

        def guard(_version: str, code: str, **_options: float) -> str:
            calls.append(code)
            answer = next(answers)
            if isinstance(answer, Exception):
                raise answer
            return f"console line mentioning none\n{answer}\n"

        def raise_document(_version: str) -> str:
            calls.append("raise")
            return next(raises, "phc_no_window")

        running = iter([[SKETCHUP], []])
        with (
            patch.object(hb, "sketchup_pids", side_effect=lambda _version: next(running)),
            patch.object(
                hb,
                "document_windows",
                return_value=[hb.host_windows.Node("AXWindow", title=f"{Path(path).name}{hb.DOCUMENT_MARK} 2026")]
                * listed,
            ),
            patch.object(
                hb.host_windows, "document_path", side_effect=lambda _window: shows or str(document()["path"])
            ),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "run_with_dialog_guard", side_effect=guard),
            patch.object(
                hb,
                "evaluate",
                side_effect=lambda _version, code, **_kw: document() if code == hb.ACTIVE_DOCUMENT else active(calls),
            ),
            patch.object(hb, "raise_remaining_document", side_effect=raise_document),
            patch.object(hb, "request", side_effect=lambda _state, payload, **_kw: calls.append(payload["code"])),
            patch.object(hb.time, "sleep"),
        ):
            return hb.quit_sketchup("2026", discard_open_documents=True), calls

    def test_each_open_document_is_closed_until_none_is_left_then_sketchup_quits(self) -> None:
        outcome, calls = self.quit_with(['"phc_closed:g1"', '"phc_closed:g2"', '"phc_no_document"'])
        self.assertEqual(outcome, "SketchUp quit cleanly (closed 2 documents)")
        self.assertEqual(calls[:2], [self.CLOSE, self.CLOSE])
        self.assertEqual(calls[-2:], ["raise", hb.QUIT])

    def test_a_failed_close_step_is_reported_and_still_quits(self) -> None:
        outcome, calls = self.quit_with([hb.BridgeError("the close step failed")])
        self.assertEqual(
            outcome, "SketchUp quit cleanly (closed 0 documents; the close step failed: the close step failed)"
        )
        self.assertEqual(calls[-1], hb.QUIT)

    def test_a_document_that_stays_active_is_reported_open_not_closed(self) -> None:
        # Counting a close that did nothing as closed on every pass reported "closed 8 documents" for one.
        outcome, calls = self.quit_with(['"phc_closed:g1"'], active=lambda _calls: "g1")
        self.assertEqual(
            outcome,
            "SketchUp quit cleanly (closed 0 documents; stopped: the active document stayed open after its close)",
        )
        self.assertEqual(calls[1:], [hb.QUIT])

    def test_a_document_left_without_an_active_model_is_raised_and_closed(self) -> None:
        # Closing the active document in the background leaves no active Model while another window is open.
        outcome, calls = self.quit_with(
            ['"phc_closed:g1"', '"phc_no_document"', '"phc_closed:g2"', '"phc_no_document"'], windows=["phc_raised"]
        )
        self.assertEqual(outcome, "SketchUp quit cleanly (closed 2 documents)")
        self.assertEqual(calls.count("raise"), 2)
        outcome, _calls = self.quit_with(['"phc_no_document"', '"phc_no_document"'], windows=["phc_raised"])
        self.assertIn("a document window is open but no Model is active", outcome)

    def test_a_raise_that_fails_or_an_unexpected_answer_stops_the_count_and_says_why(self) -> None:
        outcome, _calls = self.quit_with(['"phc_no_document"'], windows=["not allowed assistive access"])
        self.assertIn("no active Model and no window could be raised: not allowed assistive access", outcome)
        outcome, _calls = self.quit_with(['""'])
        self.assertEqual(outcome, "SketchUp quit cleanly (closed 0 documents; stopped: the close step answered '')")

    def test_the_raise_fronts_sketchup_only_for_a_document_window_and_says_why_it_failed(self) -> None:
        document = "a09.skp - SketchUp 2026"
        cases = (
            (True, f"designPH toolbar\n{document}", None, None, "phc_raised"),
            (True, "designPH toolbar", None, None, "phc_no_window"),
            (True, f"{document}\n{document}", document, None, "phc_changed"),
            (True, document, document, "AXRaise failed", "AXRaise failed"),
            (False, "SketchUp did not answer", None, None, "SketchUp did not answer"),
        )
        for ok, titles, wanted, failure, expected in cases:
            raising = hb.host_windows.WindowError(failure) if failure else None
            with (
                self.subTest(expected),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                window_list(ok, titles),
                patch.object(hb.host_windows, "raise_window", side_effect=raising) as raised,
                patch.object(hb, "osascript", return_value=(True, "")) as osascript,
            ):
                self.assertEqual(hb.raise_document("2026", wanted), expected)
            if raised.called:
                osascript.assert_called_once_with(hb.FRONT_PROCESS, str(SKETCHUP))
                self.assertEqual(raised.call_args.args[0].title, document)
            else:
                osascript.assert_not_called()

    def test_another_document_that_became_active_is_read_again_before_it_is_closed(self) -> None:
        with TemporaryDirectory() as folder, patch.object(hb, "SUPPORT", Path(folder)):
            outcome, calls = self.quit_with(
                ['"phc_changed"', '"phc_closed:g1"', '"phc_no_document"'], then="/Users/someone/house.skp"
            )
            copy = hb.set_aside_folder("2026") / "house-"
        self.assertEqual(outcome, "SketchUp quit cleanly (closed 1 documents)")
        self.assertEqual(calls[0], self.CLOSE)
        house = "/Users/someone/house.skp"
        self.assertTrue(calls[1].startswith(f"{hb.CLOSE_ACTIVE}.call('1:7', '{house}', '{house}', '{copy}"), calls[1])

    def test_a_document_no_window_confirms_as_a_fixture_is_closed_with_a_copy_of_its_changes(self) -> None:
        # SketchUp 2026 reports the path SketchUp 2027 wrote for a copy made since.
        copied = "/Users/someone/a09.skp"
        for shows, listed, file in (
            (copied, 1, copied),
            (self.FIXTURE, 0, self.FIXTURE),
            (self.FIXTURE, 2, self.FIXTURE),
        ):
            with self.subTest(shows=shows, listed=listed):
                _outcome, calls = self.quit_with(['"phc_closed:g1"', '"phc_no_document"'], shows=shows, listed=listed)
                copy = hb.set_aside_folder("2026") / f"{Path(file).stem}-"
                closes = f"{hb.CLOSE_ACTIVE}.call('1:7', '{self.FIXTURE}', '{file}', '{copy}"
                self.assertTrue(calls[0].startswith(closes), calls[0])

    def test_a_project_file_whose_changes_could_not_be_kept_leaves_sketchup_running(self) -> None:
        for path, name in (("/Users/someone/house.skp", "house"), ("", "Untitled")):
            with (
                self.subTest(name),
                TemporaryDirectory() as folder,
                patch.object(hb, "SUPPORT", Path(folder)),
                patch.object(hb.os, "kill", side_effect=AssertionError("SketchUp was killed")),
                patch("builtins.print") as printed,
                self.assertRaisesRegex(hb.BridgeError, "left running: no copy could be saved"),
            ):
                self.quit_with([hb.BridgeError("no copy could be saved")], path=path)
            printed.assert_not_called()

    def test_a_copy_that_cannot_be_prepared_leaves_sketchup_running_too(self) -> None:
        with (
            patch.object(hb, "set_aside_folder", side_effect=PermissionError("not allowed")),
            patch.object(hb.os, "kill", side_effect=AssertionError("SketchUp was killed")),
            self.assertRaisesRegex(hb.ProjectFileLeftOpen, "left running: not allowed"),
        ):
            self.quit_with([], path="/Users/someone/house.skp")

    def test_a_long_file_name_leaves_room_for_the_time_in_its_copy_s_name(self) -> None:
        path = "/Users/someone/" + "\u6751" * 80 + ".skp"
        with (
            TemporaryDirectory() as folder,
            patch.object(hb, "SUPPORT", Path(folder)),
            hb.unsaved_changes("2027", hb.OpenModel("1:7", path, ""), keep=True) as closing,
        ):
            pass
        self.assertLessEqual(len(Path(closing.changes).name.encode()), 255)

    def test_the_copy_of_a_project_file_is_named_for_it_and_printed_even_when_a_later_step_fails(self) -> None:
        for path, name in (("/Users/someone/house.skp", "house"), ("", "Untitled")):
            printed = io.StringIO()
            with (
                self.subTest(name),
                TemporaryDirectory() as folder,
                patch.object(hb, "SUPPORT", Path(folder)),
                contextlib.redirect_stdout(printed),
            ):
                with (
                    self.assertRaisesRegex(hb.BridgeError, "a later step"),
                    hb.unsaved_changes("2027", hb.OpenModel("1:7", path, ""), keep=True) as closing,
                ):
                    changes = closing.changes
                    Path(changes).write_text("copy")
                    raise hb.BridgeError("a later step")
                self.assertEqual(Path(changes).parent, hb.set_aside_folder("2027"))
                self.assertRegex(Path(changes).name, rf"^{name}-\d+\.skp$")
                self.assertIn(changes, printed.getvalue())

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the close step")
    def test_the_close_step_drops_refuses_or_copies_unsaved_changes_and_never_saves_as(self) -> None:
        # A save to a scratch path is a Save As, which moves a "This Model only" agent token onto it.
        stub = (
            "def Process.pid; $pid || 1; end; "
            "class M; attr_reader :path; def initialize(modified, copies, path = 'a.skp', id = 7); @path = path; "
            "@modified = modified; @copies = copies; @id = id; end; def object_id; @id; end; "
            "def modified?; @modified; end; def active_path; nil; end; "
            "def save(*); raise 'Model#save was called'; end; "
            "def save_copy(path); $did << :copy; File.write(path, @copies); @copies != 'refused'; end; "
            "def close(ignore_changes = false); $did << [:close, ignore_changes]; nil; end; end; "
            "module Sketchup; def self.active_model; $model; end; end; "
        )
        closed, copied = '"phc_closed:7" [[:close, true]]', '"phc_closed:7" [:copy, [:close, true]]'
        cases = (
            ("nil", "a.skp", "drop", ":phc_no_document []", False),
            ("M.new(true, 'x')", "b.skp", "drop", ":phc_changed []", False),
            # Another Model that reports the checked one's path, as SketchUp 2026 does for a copy of a 2027 file.
            ("M.new(true, 'x', 'a.skp', 8)", "a.skp", "drop", ":phc_changed []", False),
            # The first Model of another SketchUp, which has the same object_id.
            ("($pid = 2; M.new(true, 'x'))", "a.skp", "drop", ":phc_changed []", False),
            ("M.new(true, 'x')", "a.skp", "drop", closed, False),
            ("M.new(false, 'x')", "a.skp", "refuse", closed, False),
            (
                "M.new(true, 'x')",
                "a.skp",
                "refuse",
                '"a.skp has changes that are not on disk, so it was left open',
                False,
            ),
            (
                "M.new(false, 'x', 'gone.skp')",
                "gone.skp",
                "refuse",
                '"gone.skp has changes that are not on disk',
                False,
            ),
            ("M.new(false, 'x', 'gone.skp')", "gone.skp", "copy.skp", copied, True),
            ("M.new(false, 'x')", "a.skp", "copy.skp", closed, False),
            ("M.new(true, 'x')", "a.skp", "copy.skp", copied, True),
            ("M.new(true, '')", "a.skp", "copy.skp", '"no copy of the changes in a.skp', False),
            ("M.new(true, 'refused')", "a.skp", "copy.skp", '"no copy of the changes in a.skp', False),
        )
        # The file on disk decides whether it is gone, not the path the Model reports.
        reports = "M.new(false, 'x', 'reported.skp')"
        moved = (
            (reports, "reported.skp", "a.skp", "refuse", closed, False),
            (reports, "reported.skp", "gone.skp", "refuse", '"gone.skp has changes that are not on disk', False),
            ("M.new(false, 'x')", "a.skp", "gone.skp", "copy.skp", copied, True),
        )
        same = ((model, path, path, changes, expected, kept) for model, path, changes, expected, kept in cases)
        for model, path, file, changes, expected, kept in (*same, *moved):
            script = (
                f"{stub}$did = []; $model = {model}; m = name = 42; "
                f"value = begin; {hb.CLOSE_ACTIVE}.call('1:7', '{path}', '{file}', '{changes}'); "
                "rescue => e; e.message; end; "
                'puts "#{value.inspect} #{$did.inspect}", [m, name].sum'
            )
            with self.subTest(model=model, file=file, changes=changes), TemporaryDirectory() as folder:
                (Path(folder) / "a.skp").write_text("saved")
                done = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=True, cwd=folder)
                said, shared = done.stdout.splitlines()
                self.assertTrue(said.startswith(expected), said)
                self.assertEqual((":close" in said, shared), (":close" in expected, "84"))
                self.assertEqual((Path(folder) / "copy.skp").exists(), kept)


class SaveTest(unittest.TestCase):
    """`Model#save` makes the user's next save warn that another application changed the file."""

    def host(self, *, action: str, then: str = "", path: str = "Dir.pwd + '/a.skp'") -> list[str]:
        """The save step, run on a stub whose menu action is `action`; `then` happens before the later check. Returns
        the action's name, what each step answered, and the shared binding's own names afterwards."""
        stub = (
            f'class M; def path; {path}; end; def save(*); raise "Model#save was called"; end; end; '
            "module Sketchup; def self.active_model; $model ||= M.new; end; "
            f"def self.send_action(name); $action = name; {action}; true; end; end; "
        )
        with TemporaryDirectory() as folder:
            for name in ("a.skp", "other.skp"):
                (Path(folder) / name).write_text("before")
            # `save` writes the first answer's JSON into the later check's Ruby, so it has to be both.
            # The seeded names stand for another script's, in the binding every bridge request shares.
            script = (
                f'{stub}require "json"; m = before = stamp = 1; sent = ({hb.SAVE_ACTIVE}); {then}; '
                f'later = {hb.SAVED_SINCE}.call(sent["path"], eval(JSON.generate(sent["before"]))); '
                'puts $action, sent["saved"], later["saved"], [m, before, stamp].sum'
            )
            done = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=False, cwd=folder)
        self.stderr = done.stderr
        return done.stdout.split()

    def save(self, answers: list[dict[str, object]]) -> list[str]:
        """`save` on a host that gives these answers, one per call, and its last one from then on."""
        calls: list[str] = []
        clock = FakeClock()

        def guard(_version: str, code: str) -> str:
            calls.append(code)
            clock.sleep(1.0)
            return "console print\n" + json.dumps(answers.pop(0) if len(answers) > 1 else answers[0])

        with (
            patch.object(hb, "run_with_dialog_guard", side_effect=guard),
            patch.object(hb.time, "monotonic", clock.monotonic),
        ):
            self.assertEqual(hb.save("2027"), "saved")
        return calls

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the save step")
    def test_it_saves_through_the_menu_action_and_leaves_the_shared_binding_alone(self) -> None:
        written = self.host(action='File.write("a.skp", "after it")')

        self.assertEqual(written, ["saveDocument:", "true", "true", "3"], self.stderr)

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the save step")
    def test_a_file_written_after_the_action_returns_is_seen_by_the_later_check_only(self) -> None:
        # SketchUp 2027 writes the file once the action has returned.
        late = self.host(action="nil", then='File.write("a.skp", "after it")')
        never = self.host(action="nil")

        self.assertEqual((late[1:3], never[1:3]), (["false", "true"], ["false", "false"]), self.stderr)

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the save step")
    def test_a_copy_that_reports_another_file_until_it_is_saved_counts_as_saved(self) -> None:
        # SketchUp 26.1.188, for a copy of a file 2027 saved. The file it reports is often gone.
        for reported in ("gone.skp", "other.skp"):
            path = f"Dir.pwd + ($yes ? '/a.skp' : '/{reported}')"
            yes = self.host(action='$yes = true; File.write("a.skp", "after it")', path=path)
            no = self.host(action="nil", path=path)
            with self.subTest(reported=reported):
                self.assertEqual((yes[1], no[1:3]), ("true", ["false", "false"]), self.stderr)

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the save step")
    def test_a_file_that_disappears_is_not_a_save(self) -> None:
        during = self.host(action='File.delete("a.skp")')
        after = self.host(action="nil", then='File.delete("a.skp")')

        self.assertEqual((during[1:3], after[1:3]), (["false", "false"], ["false", "false"]), self.stderr)

    def test_a_late_save_is_awaited_and_a_save_already_written_asks_nothing_more(self) -> None:
        sent: dict[str, object] = {"path": "/tmp/a.skp", "before": [1, "2/1", 3], "saved": False}

        self.assertEqual(self.save([sent | {"saved": True}]), [hb.SAVE_ACTIVE])
        calls = self.save([sent, {"saved": False}, {"saved": True}])
        self.assertEqual(calls[1:], [f"{hb.SAVED_SINCE}.call('/tmp/a.skp', [1, \"2/1\", 3])"] * 2)

    def test_a_save_that_wrote_nothing_fails_once_the_wait_is_over(self) -> None:
        with self.assertRaisesRegex(hb.BridgeError, r"did not save a\.skp: the file had not changed 30s after"):
            self.save([{"path": "/tmp/a.skp", "before": [1, "2/1", 3], "saved": False}])

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the save step")
    def test_a_model_with_no_file_is_refused_before_the_action(self) -> None:
        self.host(action='warn "acted"', path="''")

        self.assertIn("no file yet", self.stderr)
        self.assertNotIn("acted", self.stderr)


class LaunchTest(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        patcher = patch.object(hb, "SUPPORT", Path(self.directory.name))
        patcher.start()
        self.addCleanup(patcher.stop)

    def launch(self, model: Path, wait: object, evaluate: Callable[..., object] | None = None) -> None:
        copy = hb.state_path("2026").parent / "working" / model.name
        running: list[int] = []
        clock = FakeClock()

        def run(command: list[str], **_options: object) -> subprocess.CompletedProcess[str]:
            if command[0] == "open":
                self.assertFalse(copy.exists(), "SketchUp would offer the recovery copy")
                running.append(SKETCHUP)
            return subprocess.CompletedProcess(command, 0, "", "")

        with (
            patch.object(hb, "quit_sketchup", return_value="SketchUp not running"),
            patch.object(hb, "sketchup_pids", return_value=running),
            patch.object(hb.subprocess, "run", side_effect=run),
            patch.object(hb, "wait", side_effect=wait),
            patch.object(hb, "evaluate", side_effect=evaluate or opens(model)),
            patch.object(hb, "open_windows", return_value="Open File"),
            patch.object(hb.time, "monotonic", clock.monotonic),
            patch.object(hb.time, "sleep", clock.sleep),
            patch("builtins.print"),
        ):
            hb.launch("2026", model, None, 5.0)

    def test_a_recovery_copy_is_moved_aside_before_the_open_and_never_deleted(self) -> None:
        # The copy carries only a file name, so it can be a client document's.
        copy = hb.state_path("2026").parent / "working" / "a09.skp"
        copy.parent.mkdir(parents=True)
        for text in ("first", "second"):
            copy.write_text(text)
            self.launch(hb.REPO_ROOT / "_private/host/run/a09.skp", lambda *_args: {"port": 1, "pid": 2})
            self.assertFalse(copy.exists())
        kept = (copy.parent.parent / "ph_composer_set_aside").iterdir()
        self.assertEqual({path.read_text() for path in kept}, {"first", "second"})

    def test_a_launch_that_never_reaches_the_bridge_names_the_open_windows_and_stays_a_timeout(self) -> None:
        with patch.object(hb, "recovery_copy", return_value=None), self.assertRaises(TimeoutError) as raised:
            self.launch(Path("/repo/_private/run/a09.skp"), TimeoutError("no host bridge within 5s"))
        self.assertIn("Open windows: Open File", str(raised.exception))

    def test_a_renamed_copy_of_a_file_2027_saved_is_accepted_and_no_other_document_is(self) -> None:
        # SketchUp 26.1.188 reported the path 2027 wrote for each of these copies. The title and the window are right.
        written, copy, other = (Path("/private/tmp/x") / name for name in ("house.skp", "copy.skp", "other.skp"))
        cases: tuple[tuple[str, Path, Path, str, tuple[Path, ...], bool], ...] = (
            ("a renamed copy", copy, written, "copy", (copy,), True),
            (
                "a copy of the same name",
                Path("/Users/x/house.skp"),
                written,
                "house",
                (Path("/Users/x/house.skp"),),
                True,
            ),
            ("the original in place of that copy", Path("/Users/x/house.skp"), written, "house", (written,), False),
            ("a copy open in place of the original", written, written, "copy", (copy,), False),
            ("such a copy with no window on this Space", written, written, "copy", (), False),
            ("another document", copy, other, "other", (other,), False),
            ("two windows, and a path that has the title", copy, copy, "copy", (copy, other), True),
            ("two windows, and a path that does not", copy, written, "copy", (copy, other), False),
            ("no window, and a path that has the title", copy, copy, "copy", (), True),
        )
        for name, model, reports, title, shown, accepted in cases:
            windows = [hb.host_windows.Node("AXWindow", title=f"{p.name}{hb.DOCUMENT_MARK} 2026", ref=p) for p in shown]
            refused = self.assertRaisesRegex(hb.BridgeError, f"did not show {model.name}.*launch again")
            with (
                self.subTest(name),
                patch.object(hb, "document_windows", return_value=windows),
                patch.object(hb.host_windows, "document_path", side_effect=lambda window: str(window.ref)),
                contextlib.nullcontext() if accepted else refused,
            ):
                self.launch(model, lambda *_args: {"port": 1}, opens(reports, title))


class FocusHandedBackTest(unittest.TestCase):
    """`open -a` fronts SketchUp, so a launch gives the screen back however it ends."""

    def launch(self, desk: Desk, wait: Callable[..., dict[str, int]]) -> None:
        running: list[int] = []

        def run(command: list[str], **_options: object) -> subprocess.CompletedProcess[bytes]:
            if command[0] == "open":
                desk.front = SKETCHUP
                running.append(SKETCHUP)
            return subprocess.CompletedProcess(command, 0)

        with (
            TemporaryDirectory() as folder,
            desk.patched(),
            patch.object(hb, "sketchup_pids", return_value=running),
            patch.object(hb, "SUPPORT", Path(folder)),
            patch.object(hb, "guard_open_documents"),
            patch.object(hb, "quit_sketchup", return_value="SketchUp not running"),
            patch.object(hb.subprocess, "run", side_effect=run),
            patch.object(hb, "wait", side_effect=wait),
            patch.object(hb, "evaluate", side_effect=opens(Path("/repo/_private/host/a09.skp"))),
            patch.object(hb, "open_windows", return_value="Open File"),
            patch("builtins.print"),
        ):
            hb.launch("2026", Path("/repo/_private/host/a09.skp"), None, 5.0)

    def test_a_launch_hands_focus_back_once_the_bridge_answers(self) -> None:
        desk = Desk(MAIL)
        self.launch(desk, lambda *_args: {"port": 1, "pid": 2})
        self.assertEqual(desk.moves, [MAIL])

    def test_a_launch_that_fails_or_is_interrupted_hands_focus_back(self) -> None:
        for ending in (TimeoutError, KeyboardInterrupt):

            def wait(*_args: object, ending: type[BaseException] = ending) -> dict[str, int]:
                raise ending

            desk = Desk(MAIL)
            with self.subTest(ending=ending), self.assertRaises(ending):
                self.launch(desk, wait)
            self.assertEqual(desk.moves, [MAIL])

    def test_an_interrupt_while_focus_goes_back_still_hands_it_back(self) -> None:
        for interrupted in ("frontmost_process", "restore_process"):
            desk = Desk(MAIL)
            with (
                self.subTest(interrupted),
                desk.patched(),
                self.assertRaises(KeyboardInterrupt),
                hb.focus_handed_back("2026"),
            ):
                desk.front = SKETCHUP
                real = getattr(hb, interrupted).side_effect
                answers = iter([KeyboardInterrupt()])

                def once(
                    *args: int, real: Callable[..., object] = real, answers: Iterator[BaseException] = answers
                ) -> object:
                    if (error := next(answers, None)) is not None:
                        raise error
                    return real(*args)

                getattr(hb, interrupted).side_effect = once
            self.assertEqual(desk.moves, [MAIL], interrupted)

    def test_a_user_who_moved_to_another_app_during_the_launch_is_left_there(self) -> None:
        desk = Desk(MAIL)

        def wait(*_args: object) -> dict[str, int]:
            desk.front = RHINO
            return {"port": 1, "pid": 2}

        self.launch(desk, wait)
        self.assertEqual(desk.moves, [])

    def test_sketchup_or_an_unreadable_process_in_front_beforehand_is_not_restored(self) -> None:
        for front in (SKETCHUP, None):
            desk = Desk(front)
            with desk.patched(), hb.focus_handed_back("2026"):
                desk.front = SKETCHUP
            self.assertEqual(desk.moves, [], front)

    def test_a_failed_process_lookup_on_the_way_out_keeps_the_action_s_own_error(self) -> None:
        desk = Desk(MAIL)
        with (
            desk.patched(),
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]) as lookup,
            self.assertRaises(TimeoutError),
            hb.focus_handed_back("2026"),
        ):
            desk.front = SKETCHUP
            lookup.side_effect = hb.BridgeError("the process list could not be read")
            raise TimeoutError


class SwapTest(unittest.TestCase):
    """`swap` changes the open fixture inside the running SketchUp, so a run needs one launch, not one per fixture."""

    def setUp(self) -> None:
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name).resolve()
        patcher = patch.object(hb, "SUPPORT", self.root)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.plugins = hb.state_path("2026").parent / "Plugins"
        (self.plugins / "ph_composer").mkdir(parents=True)
        self.working = self.plugins.parent / "working"
        self.installed = self.plugins / "ph_composer" / "main.rb"
        self.installed.write_text("installed")
        hb.state_path("2026").write_text("{}")
        self.model = self.root / "next.skp"
        self.model.write_text("next")

    def swap(
        self,
        *,
        fresh_from: Path | None = None,
        front: int = MAIL,
        new_opens_active: bool = False,
        raises_work: bool = True,
        open_error: Exception | None = None,
        documents: tuple[str, ...] = ("old.skp",),
        answering: bool = True,
        other_space: bool = False,
        checked: str | None = None,
        reports: str | None = None,
        one_title: bool = False,
        **options: bool,
    ) -> None:
        """A host with `documents` open, where a Model opened in the background stays inactive until raised. Every
        Model reports its own path, or `reports`. With `one_title`, no window can be told from another by its title."""
        self.windows = list(documents)
        self.active: str | None = documents[0] if documents else None
        self.steps: list[str] = []
        self.closed_with = ""
        self.desk = desk = Desk(front)
        ids = {"old.skp": "1", "next.skp": "2"}

        def model(name: str) -> hb.OpenModel:
            return hb.OpenModel(ids.get(name, "3"), str(self.root / (reports or name)), Path(name).stem)

        def document_windows(_version: str) -> list[hb.host_windows.Node]:
            if other_space and desk.front != SKETCHUP:
                return []
            return [hb.host_windows.Node("AXWindow", title=f"{name}{hb.DOCUMENT_MARK}") for name in self.windows]

        def evaluate(_version: str, code: str, **_options: float) -> object:
            if code == hb.ACTIVE_DOCUMENT:
                if self.active is None:
                    return {"open": False}
                return {"open": True, "modified": False} | dataclasses.asdict(model(self.active))
            if code.startswith(hb.WindowPerModel.OPEN_BESIDE):
                self.assertFalse((self.working / "next.skp").exists(), "SketchUp would offer the recovery copy")
                if open_error is not None:
                    raise open_error
                self.steps.append(f"open {self.model.read_text()}")
                self.windows.append("next.skp")
                self.active = "next.skp" if new_opens_active else self.active
                return True
            if code.startswith(hb.CHECKED_IS_ACTIVE):
                self.assertLessEqual(_options["timeout"], 10.0, "a read that waits for a switch must stay short")
                return self.active is not None and code.endswith(f".call({model(self.active).identity})")
            if code.startswith(hb.CLOSE_CHECKED):
                told = code.removeprefix(hb.CLOSE_CHECKED)
                now = model(self.active) if self.active else None
                if now is None or not told.startswith(f".call({now.identity}, "):
                    return False
                self.steps.append(f"close {self.active}")
                self.closed_with = told
                self.windows.remove(self.active or "")
                self.active = None
                return True
            return None

        def osascript(script: str, *args: str) -> tuple[bool, str]:
            self.assertEqual((script, args), (hb.FRONT_PROCESS, (str(SKETCHUP),)))
            desk.front = SKETCHUP
            return True, ""

        def raise_document(_version: str, title: str | None = None) -> str:
            if desk.front != SKETCHUP and other_space:
                return "phc_no_window"
            if one_title and title is not None and len(self.windows) > 1:
                return "phc_changed"
            wanted = title.removesuffix(hb.DOCUMENT_MARK) if title else self.windows[0]
            self.steps.append(f"raise {wanted}")
            desk.front = SKETCHUP
            self.active = wanted if raises_work else self.active
            return "phc_raised"

        clock = FakeClock()
        titles = [] if other_space else [f"{name}{hb.DOCUMENT_MARK}" for name in documents]
        with (
            desk.patched(),
            patch.object(hb, "read_state", return_value={"port": 1} if answering else None),
            patch.object(hb, "guard_open_documents", return_value=model(checked or self.active or "")) as self.guard,
            patch.object(hb.WindowPerModel, "listed", return_value=(True, titles, "")),
            patch.object(hb, "document_windows", side_effect=document_windows),
            patch.object(
                hb.host_windows,
                "document_path",
                side_effect=lambda window: str(self.root / window.title.removesuffix(hb.DOCUMENT_MARK)),
            ),
            patch.object(hb, "evaluate", side_effect=evaluate),
            patch.object(hb, "osascript", side_effect=osascript),
            patch.object(hb, "raise_document", side_effect=raise_document),
            patch.object(hb.time, "monotonic", clock.monotonic),
            patch.object(hb.time, "sleep", clock.sleep),
        ):
            hb.swap("2026", self.model, fresh_from, 60.0, **options)

    def test_the_next_model_opens_before_the_old_one_closes_and_focus_goes_back(self) -> None:
        # Opening it after the close left no Model active, and `Sketchup.open_file` then crashed SketchUp.
        self.swap()
        self.assertEqual(self.steps, ["open next", "close old.skp", "raise next.skp"])
        self.assertEqual((self.windows, self.active), (["next.skp"], "next.skp"))
        self.assertEqual(self.desk.moves, [MAIL])
        self.guard.assert_called_once_with("2026", "swap")

    def test_a_sketchup_on_another_space_lists_no_window_and_still_swaps(self) -> None:
        self.swap(other_space=True)
        self.assertEqual(self.steps, ["open next", "close old.skp", "raise next.skp"])
        self.assertEqual(self.desk.moves, [MAIL])
        # No window says which file it is, so an edit made since the guard's check is not dropped.
        self.assertTrue(self.closed_with.endswith(", 'refuse')"), self.closed_with)

    def test_the_old_document_is_raised_to_close_it_when_the_next_model_is_already_active(self) -> None:
        self.swap(front=SKETCHUP, new_opens_active=True)
        self.assertEqual(self.steps, ["open next", "raise old.skp", "close old.skp", "raise next.skp"])
        self.assertEqual(self.windows, ["next.skp"])

    def test_two_models_that_report_one_path_are_told_apart(self) -> None:
        # SketchUp 26.1.188 in front, with two copies of one 2027 file: the new copy was closed and the old one left.
        # The path they report can also be the next file's own, when that is the one 2027 saved.
        for reports in ("house.skp", "next.skp", "old.skp"):
            with self.subTest(reports=reports):
                self.swap(front=SKETCHUP, new_opens_active=True, reports=reports)
                self.assertEqual(self.steps, ["open next", "raise old.skp", "close old.skp", "raise next.skp"])
                self.assertEqual((self.windows, self.desk.moves), (["next.skp"], []))
                self.swap(reports=reports)
                self.assertEqual(self.steps, ["open next", "close old.skp", "raise next.skp"])

    def test_two_windows_of_one_title_are_both_left_open(self) -> None:
        with self.assertRaisesRegex(hb.BridgeError, r"old\.skp could not be closed; next\.skp is open beside it"):
            self.swap(front=SKETCHUP, new_opens_active=True, reports="house.skp", one_title=True)
        self.assertEqual((self.steps, self.windows), (["open next"], ["old.skp", "next.skp"]))

    def test_a_model_that_never_becomes_active_is_an_error_and_focus_goes_back(self) -> None:
        with self.assertRaisesRegex(hb.BridgeError, r"next\.skp did not become the active Model"):
            self.swap(raises_work=False)
        self.assertEqual(self.desk.moves, [MAIL])

    def test_a_recovery_copy_is_moved_aside_before_the_open_and_never_deleted(self) -> None:
        self.working.mkdir()
        (self.working / "next.skp").write_text("autosave")
        self.swap()
        kept = (self.working.parent / "ph_composer_set_aside").iterdir()
        self.assertEqual([path.read_text() for path in kept], ["autosave"])

    def test_fresh_from_is_copied_before_the_open(self) -> None:
        source = self.root / "blank.skp"
        source.write_text("fresh")
        self.swap(fresh_from=source)
        self.assertEqual(self.steps[0], "open fresh")

    def test_a_file_that_does_not_open_leaves_the_old_document_open(self) -> None:
        cases = (
            (hb.BridgeError("could not open next.skp"), "could not open"),
            (TimeoutError(), "prompt may be waiting"),
        )
        for error, message in cases:
            with (
                self.subTest(message),
                patch.object(hb, "open_windows", return_value="old.skp"),
                self.assertRaisesRegex(type(error), message),
            ):
                self.swap(open_error=error)
            self.assertEqual((self.steps, self.windows), ([], ["old.skp"]))

    def test_a_model_that_replaced_the_checked_one_is_never_closed(self) -> None:
        for reports in (None, "house.skp"):
            with (
                self.subTest(reports=reports),
                self.assertRaisesRegex(hb.BridgeError, "active Model changed after it was checked"),
            ):
                self.swap(checked="checked.skp", reports=reports)
            self.assertEqual((self.steps, self.windows), ([], ["old.skp"]))

    def test_another_name_for_the_open_file_is_refused_before_it_is_overwritten(self) -> None:
        (self.root / "old.skp").hardlink_to(self.model)
        source = self.root / "blank.skp"
        source.write_text("fresh")
        with self.assertRaisesRegex(hb.BridgeError, "already open"):
            self.swap(fresh_from=source)
        self.assertEqual((self.steps, self.model.read_text()), ([], "next"))

    def test_a_refusal_opens_and_closes_nothing(self) -> None:
        cases: tuple[tuple[Callable[[], object], str], ...] = (
            (lambda: self.swap(answering=False), "launch"),
            (lambda: self.swap(documents=()), "exactly one open document"),
            (lambda: self.swap(documents=("old.skp", "other.skp")), "exactly one open document"),
            (lambda: self.swap(documents=("next.skp",)), "already open"),
            (lambda: self.swap(fresh_from=self.root / "absent.skp"), "no such file"),
            (self.swap_after_an_install, "installed after this SketchUp started"),
        )
        for act, message in cases:
            with self.subTest(message), self.assertRaisesRegex(hb.BridgeError, message):
                act()
            self.assertEqual((self.steps, self.model.read_text()), ([], "next"))

    def swap_after_an_install(self) -> None:
        started = self.installed.stat().st_ctime - 60
        os.utime(hb.state_path("2026"), (started, started))
        self.swap()

    def test_discard_open_documents_skips_the_guard(self) -> None:
        self.swap(discard_open_documents=True)
        self.guard.assert_not_called()

    def test_a_project_file_is_closed_only_unchanged_or_with_a_copy_of_its_changes(self) -> None:
        old = self.root / "old.skp"
        self.swap()
        self.assertEqual(self.closed_with, f".call('1', '{old}', '{old}', 'drop')")
        with patch.object(hb, "is_disposable_fixture", return_value=False):
            self.swap()
            self.assertEqual(self.closed_with, f".call('1', '{old}', '{old}', 'refuse')")
            self.swap(discard_open_documents=True)
        self.assertIn(f".call('1', '{old}', '{old}', '{hb.set_aside_folder('2026')}/old-", self.closed_with)

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the open and close steps")
    def test_the_ruby_steps_refuse_to_open_without_a_model_and_close_only_the_named_one(self) -> None:
        odd = hb.ruby_string("/b-#{1 + 1} 'é'.skp")
        script = (
            "def Process.pid; 1; end; class M; def object_id; 7; end; def path; '/a.skp'; end; "
            "def active_path; nil; end; def modified?; false; end; "
            "def close(discard); $closed = discard; end; end; "
            "module Sketchup; module Model; LOAD_STATUS_SUCCESS = 0; LOAD_STATUS_SUCCESS_MORE_RECENT = 1; end; "
            "def self.active_model; $m; end; "
            "def self.open_file(path, with_status:); $opened = path; $status; end; end; "
            f"def attempt; {hb.WindowPerModel.OPEN_BESIDE}.call({odd}); rescue => e; e.message; end; "
            "m = 42; puts attempt, $opened.inspect; $m = M.new; "
            "[0, 1, false].each { |status| $status = status; puts attempt }; puts $opened; "
            f"close = {hb.CLOSE_CHECKED}; "
            "p close.call('1:7', '/b.skp', '/b.skp', 'drop'), close.call('1:8', '/a.skp', '/a.skp', 'drop'), $closed, "
            "close.call('1:7', '/a.skp', '/a.skp', 'drop'), $closed, m"
        )
        done = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=True)
        lines = done.stdout.splitlines()
        self.assertIn("would crash SketchUp", lines[0])
        self.assertEqual(lines[1:4], ["nil", "true", "true"])
        self.assertIn("(status false); the open Model was kept", lines[4])
        self.assertEqual(lines[5:], ["/b-#{1 + 1} 'é'.skp", "false", "false", "nil", "true", "true", "42"])


class StalledLaunchTest(unittest.TestCase):
    """SketchUp opened in the background can load no extension, the bridge included, until activated once."""

    def wait_for_launch(self, waits: list[object], running: bool = True, state_file: bool = False) -> list[str]:
        activated: list[str] = []
        with TemporaryDirectory() as folder, patch.object(hb, "SUPPORT", Path(folder)):
            if state_file:
                hb.state_path("2026").parent.mkdir(parents=True)
                hb.state_path("2026").write_text("{}")
            with (
                patch.object(hb, "wait", side_effect=waits),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP] if running else []),
                patch.object(hb, "activate_sketchup_once", side_effect=activated.append),
                patch("builtins.print"),
            ):
                self.state = hb.wait_for_launch("2026", 180.0)
        return activated

    def test_a_bridge_that_starts_on_its_own_is_never_activated(self) -> None:
        self.assertEqual(self.wait_for_launch([{"port": 1}]), [])

    def test_no_state_file_after_the_threshold_activates_sketchup_once_and_keeps_waiting(self) -> None:
        self.assertEqual(self.wait_for_launch([TimeoutError("no host bridge"), {"port": 1}]), ["2026"])
        self.assertEqual(self.state, {"port": 1})

    def test_time_spent_activating_comes_out_of_the_launch_timeout(self) -> None:
        clock = FakeClock()
        budgets: list[float] = []

        def waited(_version: str, budget: float) -> dict[str, int]:
            budgets.append(budget)
            clock.sleep(budget)
            if len(budgets) == 1:
                raise TimeoutError("no host bridge")
            return {"port": 1}

        with (
            TemporaryDirectory() as folder,
            patch.object(hb, "SUPPORT", Path(folder)),
            patch.object(hb.time, "monotonic", clock.monotonic),
            patch.object(hb, "activate_sketchup_once", side_effect=lambda _version: clock.sleep(10.0)),
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb, "wait", side_effect=waited),
            patch("builtins.print"),
        ):
            hb.wait_for_launch("2026", 180.0)
        self.assertEqual(budgets, [hb.ACTIVATE_AFTER, 180.0 - hb.ACTIVATE_AFTER - 10.0])

    def test_a_written_state_file_or_a_sketchup_not_running_is_not_the_stall_and_the_wait_runs_on(self) -> None:
        # The bridge writes its state before its main-thread pump answers, so a slow start is not a stall.
        for options in ({"state_file": True}, {"running": False}):
            self.assertEqual(self.wait_for_launch([TimeoutError("no host bridge"), {"port": 1}], **options), [])
            self.assertEqual(self.state, {"port": 1})

    def test_activation_fronts_that_sketchup_version_and_hands_focus_back(self) -> None:
        for front, moves in ((TERMINAL, [SKETCHUP, TERMINAL]), (None, [SKETCHUP])):
            desk = Desk(front)
            with desk.patched():
                hb.activate_sketchup_once("2026")
            self.assertEqual((desk.bundles, desk.moves), (["com.sketchup.SketchUp.2026"], moves), front)

    def test_a_focus_change_that_times_out_never_aborts_the_launch_or_quit(self) -> None:
        timeout = subprocess.TimeoutExpired(["osascript"], 15)
        with (
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb.subprocess, "run", side_effect=timeout),
            patch.object(hb.time, "sleep"),
            window_list(True, "a09.skp - SketchUp 2026"),
        ):
            hb.activate_sketchup_once("2026")
            self.assertEqual(hb.raise_remaining_document("2026"), str(timeout))


class ShowModelTest(unittest.TestCase):
    """show-model fronts SketchUp only for exactly one matching window, waits for the switch, and hands focus
    back by process id once a raise was attempted. osascript, the bridge and the clock are stubbed."""

    WINDOW = 'b07 "draft" - SketchUp Pro 2026'
    OTHER = "a09 - SketchUp Pro 2026"

    def show(
        self,
        windows: list[str] | None = None,
        raise_error: Exception | None = None,
        titles: list[object] | None = None,
        frontmost: list[object] | None = None,
        wanted: str = 'B07 "draft"',
        deadline: float = 5.0,
        read_takes: float = 0.0,
        interrupt: str | None = None,
    ) -> tuple[dict[str, object], list[list[str]]]:
        """`windows` answers the listing, `raise_error` fails the raise, `titles` each title read, `frontmost` each
        frontmost read; each read takes `read_takes` seconds, and the first call of the script labelled
        `interrupt` raises KeyboardInterrupt. Failures come back as osascript gives them: a non-zero exit."""
        calls: list[list[str]] = []
        listed = [hb.host_windows.Node(title=title) for title in (windows or [self.OTHER, self.WINDOW])]
        title_reads = iter(titles if titles is not None else ["a09", 'b07 "draft"'])
        frontmost_reads = iter(frontmost if frontmost is not None else [RHINO, RHINO])
        clock = FakeClock()

        def called(command: list[str]) -> None:
            nonlocal interrupt
            calls.append(command)
            if interrupt is not None and self.scripts([command]) == [interrupt]:
                interrupt = None
                raise KeyboardInterrupt

        def read_windows(pid: int, depth: int) -> list[hb.host_windows.Node]:
            self.assertEqual((pid, depth), (SKETCHUP, 0))
            called(["window", "list"])
            return listed

        def raise_window(window: hb.host_windows.Node) -> None:
            called(["window", "raise", window.title])
            if raise_error is not None:
                raise raise_error

        def run(command: list[str], **_options: object) -> subprocess.CompletedProcess[str]:
            called(command)
            script = command[2]
            if script == hb.FRONTMOST_PROCESS:
                return subprocess.CompletedProcess(command, 0, f"{next(frontmost_reads, '')}\n", "")
            return subprocess.CompletedProcess(command, 0, "", "")

        def read(code: str, _timeout: float) -> object:
            self.assertEqual(code, hb.ACTIVE_TITLE)
            clock.sleep(read_takes)
            answer = next(title_reads, "a09")
            if isinstance(answer, BaseException):
                raise answer
            return answer

        with (
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb.subprocess, "run", side_effect=run),
            patch.object(hb.host_windows, "read_windows", side_effect=read_windows),
            patch.object(hb.host_windows, "raise_window", side_effect=raise_window),
            patch.object(hb, "bridge_read", return_value=read),
            patch.object(hb.time, "monotonic", clock.monotonic),
            patch.object(hb.time, "sleep", clock.sleep),
        ):
            return hb.show_model("2026", wanted, deadline), calls

    def scripts(self, calls: list[list[str]]) -> list[str]:
        """Each call by name. Fronting SketchUp is "front"; fronting the app that had the screen is "restore"."""
        names = {hb.FRONTMOST_PROCESS: "frontmost", hb.FRONT_PROCESS: "front"}
        labels = [command[1] if command[0] == "window" else names[command[2]] for command in calls]
        restores = [command[3:] == ["--", str(RHINO)] for command in calls]
        return ["restore" if restore else label for label, restore in zip(labels, restores, strict=True)]

    def test_one_matching_window_is_raised_the_switch_awaited_and_focus_handed_back_by_process_id(self) -> None:
        result, calls = self.show()
        self.assertEqual(
            result,
            {
                "ending": "shown",
                "wanted": 'B07 "draft"',
                "window": self.WINDOW,
                "before": "a09",
                "shown": 'b07 "draft"',
                "previous": RHINO,
                "restored": True,
                "error": None,
            },
        )
        self.assertEqual(self.scripts(calls), ["frontmost", "list", "list", "front", "raise", "restore", "frontmost"])
        # Values travel as argv after `--`, never inside a script's source.
        self.assertEqual(calls[3][3:], ["--", str(SKETCHUP)])
        self.assertEqual(calls[4], ["window", "raise", self.WINDOW])

    def test_no_match_or_more_than_one_match_is_refused_without_fronting_or_restoring(self) -> None:
        for windows, wanted, error in (
            ([self.OTHER], "b07", "no document window's title contains"),
            # Only the title part counts: the suffix would match a window the Model's title never contains.
            ([self.OTHER, self.WINDOW], "SketchUp Pro", "no document window's title contains"),
            ([self.WINDOW, 'b07 "draft" copy - SketchUp Pro 2026'], "b07", "more than one document window"),
            # An unsaved Model's Ruby title is empty, so its switch could never be confirmed.
            ([self.OTHER, "Untitled - SketchUp Pro 2026"], "untitled", "an unsaved Model cannot be confirmed"),
        ):
            result, calls = self.show(windows=windows, wanted=wanted)
            self.assertEqual(result["ending"], "refused", wanted)
            self.assertIn(error, str(result["error"]))
            self.assertEqual((result["restored"], result["shown"]), (None, None))
            self.assertEqual(self.scripts(calls), ["frontmost", "list"])

    def test_nothing_is_fronted_when_a_check_before_the_raise_fails(self) -> None:
        cases = (
            ("unreadable frontmost", lambda: self.show(frontmost=[""]), "refused", ["frontmost"]),
            ("no bridge", lambda: self.show(titles=[ConnectionError("no bridge")]), "bridge_unavailable", []),
            ("blank text", lambda: self.show(wanted="  "), "refused", []),
            ("NaN deadline", lambda: self.show(deadline=float("nan")), "refused", []),
            ("zero deadline", lambda: self.show(deadline=0.0), "refused", []),
            ("long deadline", lambda: self.show(deadline=hb.MAX_SHOW_DEADLINE_S + 1), "refused", []),
        )
        for label, show, ending, scripts in cases:
            result, calls = show()
            self.assertEqual((result["ending"], self.scripts(calls)), (ending, scripts), label)

    def test_a_raise_that_fails_still_hands_focus_back(self) -> None:
        # The raise fronts SketchUp before AXRaise, so a failure after it may already have changed the screen.
        result, calls = self.show(raise_error=hb.host_windows.WindowError("AXRaise failed"))
        self.assertEqual((result["ending"], result["restored"]), ("raise_failed", True))
        self.assertIn("AXRaise failed", str(result["error"]))
        self.assertEqual(self.scripts(calls)[-2:], ["restore", "frontmost"])

    def test_a_switch_that_never_comes_ends_at_the_deadline_and_still_hands_focus_back(self) -> None:
        result, calls = self.show(titles=["a09"] * 100)
        self.assertEqual((result["ending"], result["shown"], result["restored"]), ("timed_out", "a09", True))
        self.assertEqual(self.scripts(calls)[-2:], ["restore", "frontmost"])
        for failure, ending in (
            (hb.host_wait.ReadError("NoMethodError"), "read_failed"),
            (ConnectionResetError("the bridge went away"), "bridge_unavailable"),
            (KeyboardInterrupt(), "cancelled"),
        ):
            result, _calls = self.show(titles=["a09", failure])
            self.assertEqual((result["ending"], result["restored"]), (ending, True))

    def test_a_matching_reply_that_arrives_after_the_deadline_is_timed_out_not_shown(self) -> None:
        result, _calls = self.show(titles=["a09", "a09", 'b07 "draft"'], read_takes=3.0, deadline=5.0)
        self.assertEqual((result["ending"], result["restored"]), ("timed_out", True))
        self.assertIn("after the deadline", str(result["error"]))

    def test_an_interrupt_anywhere_reports_cancelled_and_hands_focus_back_once_a_raise_was_tried(self) -> None:
        result, calls = self.show(titles=[KeyboardInterrupt()])
        self.assertEqual((result["ending"], result["restored"], calls), ("cancelled", None, []))
        result, calls = self.show(interrupt="raise")
        self.assertEqual((result["ending"], result["restored"]), ("cancelled", True))
        self.assertEqual(self.scripts(calls)[-2:], ["restore", "frontmost"])
        # An interrupt that cuts the restore short is followed by one more restore, and still cancels.
        result, calls = self.show(interrupt="restore")
        self.assertEqual((result["ending"], result["restored"]), ("cancelled", True))
        self.assertEqual(self.scripts(calls)[-3:], ["restore", "restore", "frontmost"])

    def test_a_restore_that_does_not_take_reports_restored_false(self) -> None:
        result, calls = self.show(frontmost=[RHINO, *[SKETCHUP] * 20])
        self.assertEqual((result["ending"], result["restored"]), ("shown", False))
        self.assertEqual(self.scripts(calls).count("frontmost"), 1 + hb.RESTORE_CHECKS + 1)

    def test_the_command_exits_zero_only_when_shown_and_restored(self) -> None:
        args = argparse.Namespace(title="b07", deadline=5.0)
        for result, code in (
            ({"ending": "shown", "restored": True}, 0),
            ({"ending": "shown", "restored": False}, 1),
            ({"ending": "raise_failed", "restored": True}, 1),
            ({"ending": "refused", "restored": None}, 1),
            ({"ending": "bridge_unavailable", "restored": None}, 2),
        ):
            with patch.object(hb, "show_model", return_value=result), patch("builtins.print"):
                self.assertEqual(hb.run_show_model(args, "2026"), code, result)


class SketchUpProcessTest(unittest.TestCase):
    """Every SketchUp version's process is named `SketchUp`. A command for one version must never reach
    another, which may hold a user's unsaved work."""

    FIXTURE: ClassVar[dict[str, object]] = {"open": True, "id": "1:7", "path": "/private/tmp/a09.skp", "title": "a09"}

    @contextlib.contextmanager
    def machine(self, processes: dict[int, str], *, ends: tuple[int, ...] = ()) -> Generator[list[int]]:
        """A Mac running `processes` (pid to SketchUp version). Those in `ends` end when asked to quit.
        Yields the pids killed. The parser reads a real `ps` layout; no real process is signalled."""
        running = dict(processes)
        killed: list[int] = []

        def run(command: list[str], **_options: object) -> subprocess.CompletedProcess[str]:
            self.assertEqual(command[0], "ps", "only the process list may be read here")
            rows = [
                "    1 launchd",
                "  900 SketchUp Helper",
                "  901 SketchUp",
                *(f"{pid:>5} SketchUp" for pid in running),
            ]
            return subprocess.CompletedProcess(command, 0, "\n".join(rows) + "\n", "")

        def executable(pid: int) -> str:
            if pid == 901:  # another program that happens to share the name
                return "/Applications/Other.app/Contents/MacOS/SketchUp"
            return f"/Applications/SketchUp {running[pid]}/SketchUp.app/Contents/MacOS/SketchUp"

        def terminate(_state: object, payload: dict[str, str], **_options: float) -> dict[str, object]:
            self.assertIn(payload["code"], (hb.QUIT, hb.QUIT_IF_NONE_OPEN))
            for pid in ends:
                running.pop(pid)
            return {}

        def kill(pid: int, sent: int) -> None:
            self.assertEqual(sent, hb.signal.SIGKILL)
            killed.append(pid)
            running.pop(pid)

        with (
            patch.object(hb.subprocess, "run", side_effect=run),
            patch.object(hb, "executable_path", side_effect=executable),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t", "pid": SKETCHUP}),
            patch.object(hb, "evaluate", return_value=self.FIXTURE),
            patch.object(hb, "osascript", return_value=(True, "")) as self.osascript,
            window_list(True, "a09.skp - SketchUp 2026", "/private/tmp/a09.skp") as self.window_list,
            patch.object(hb, "close_documents", return_value="closed 1 documents") as self.closed,
            patch.object(hb, "close_checked", return_value="closed 1 documents"),
            patch.object(hb, "request", side_effect=terminate),
            patch.object(hb.os, "kill", side_effect=kill),
            patch.object(hb.time, "sleep"),
        ):
            yield killed

    def test_a_version_is_found_by_its_executable_and_not_by_a_shared_name(self) -> None:
        with self.machine({SKETCHUP: "2026", SKETCHUP_2027: "2027"}):
            self.assertEqual(hb.sketchup_pids("2026"), [SKETCHUP])
            self.assertEqual(hb.sketchup_pids("2027"), [SKETCHUP_2027])
            self.assertEqual(hb.sketchup_pids("2025"), [])

    def test_a_process_reported_under_another_name_of_its_file_is_still_found(self) -> None:
        # Read as "not running", a launch would start a second SketchUp beside it, and a quit would do nothing.
        with TemporaryDirectory() as folder, patch.object(hb, "APP", Path(folder) / "SketchUp {version}"):
            executable = Path(folder) / "SketchUp 2026/Contents/MacOS/SketchUp"
            executable.parent.mkdir(parents=True)
            executable.write_text("2026")
            link = Path(folder) / "link"
            link.hardlink_to(executable)
            copy = Path(folder) / "copy"
            copy.write_text("2026")
            gone = "/var/X/com.sketchup.SketchUp.{}.code_sign_clone/code_sign_clone.a/SketchUp.app.bundle/SketchUp"
            for path, found in (
                (str(link), True),
                (gone.format(2026), True),
                (gone.format(2027), False),
                (str(copy), False),
            ):
                with self.subTest(path), patch.object(hb, "executable_path", return_value=path):
                    self.assertEqual(hb.runs_version(SKETCHUP, "2026"), found)

    def test_a_clean_quit_returns_at_once_and_leaves_the_other_version_running(self) -> None:
        with self.machine({SKETCHUP: "2026", SKETCHUP_2027: "2027"}, ends=(SKETCHUP,)) as killed:
            self.assertEqual(hb.quit_sketchup("2026"), "SketchUp quit cleanly (closed 1 documents)")
            self.assertEqual((killed, hb.sketchup_pids("2027")), ([], [SKETCHUP_2027]))

    def test_a_forced_quit_kills_only_the_requested_version(self) -> None:
        with self.machine({SKETCHUP: "2026", SKETCHUP_2027: "2027"}) as killed:
            self.assertIn("killed", hb.quit_sketchup("2026", discard_open_documents=True))
            self.assertEqual((killed, hb.sketchup_pids("2027")), ([SKETCHUP], [SKETCHUP_2027]))

    def test_the_other_version_alone_is_nothing_to_quit_even_when_discarding(self) -> None:
        with self.machine({SKETCHUP_2027: "2027"}) as killed:
            self.assertEqual(hb.quit_sketchup("2026", discard_open_documents=True), "SketchUp not running")
            self.assertEqual(killed, [])
            self.closed.assert_not_called()

    def test_the_guard_lists_the_windows_of_the_requested_version(self) -> None:
        with self.machine({SKETCHUP_2027: "2027", SKETCHUP: "2026"}):
            hb.guard_open_documents("2026", "quit")
            # Once for the file the window shows, once for the list of open documents.
            self.assertEqual(self.window_list.call_args_list, [call(SKETCHUP, depth=0)] * 2)

    def test_two_processes_of_one_version_are_refused_even_when_discarding(self) -> None:
        # The bridge's state file names one of them; the other can be anyone's.
        with self.machine({SKETCHUP: "2026", 4343: "2026"}) as killed:
            for discard in (False, True):
                with self.assertRaisesRegex(hb.BridgeError, "2 SketchUp 2026 processes are running"):
                    hb.quit_sketchup("2026", discard_open_documents=discard)
            self.assertEqual(killed, [])
            self.closed.assert_not_called()

    def test_an_unreadable_process_list_is_an_error_and_never_reads_as_not_running(self) -> None:
        failures = (subprocess.CalledProcessError(1, ["ps"]), subprocess.TimeoutExpired(["ps"], 15), OSError("no ps"))
        for failure in failures:
            with (
                self.subTest(failure=failure),
                patch.object(hb.subprocess, "run", side_effect=failure),
                self.assertRaisesRegex(hb.BridgeError, "process list could not be read"),
            ):
                hb.quit_sketchup("2026")

    def test_a_process_that_cannot_be_identified_is_an_error_and_one_that_has_gone_is_skipped(self) -> None:
        with self.machine({SKETCHUP: "2026"}), patch.object(hb, "executable_path", return_value=None) as path:
            self.assertEqual(hb.sketchup_pids("2026"), [])
            path.side_effect = hb.BridgeError("could not be identified: Operation not permitted")
            with self.assertRaisesRegex(hb.BridgeError, "could not be identified"):
                hb.quit_sketchup("2026", discard_open_documents=True)

    @unittest.skipUnless(sys.platform == "darwin", "asks the macOS kernel")
    def test_a_process_is_identified_by_its_file_and_not_by_the_name_it_was_started_with(self) -> None:
        child = subprocess.Popen(["./SketchUp", "30"], executable="/bin/sleep")
        try:
            self.assertEqual(hb.executable_path(child.pid), "/bin/sleep")
        finally:
            child.kill()
            child.wait()
        self.assertIsNone(hb.executable_path(child.pid))

    def test_a_process_that_ends_before_the_kill_is_reported_as_a_clean_quit(self) -> None:
        with self.machine({SKETCHUP: "2026"}), patch.object(hb.os, "kill", side_effect=ProcessLookupError):
            self.assertIn("quit cleanly", hb.quit_sketchup("2026", discard_open_documents=True))

    def test_a_launch_is_refused_when_a_process_of_that_version_survives_the_quit(self) -> None:
        with TemporaryDirectory() as folder, self.machine({SKETCHUP: "2026"}), patch("builtins.print"):
            model, source = Path(folder) / "a09.skp", Path(folder) / "blank.skp"
            model.write_text("kept")
            source.write_text("fresh")
            with (
                patch.object(hb, "quit_sketchup", return_value="SketchUp quit cleanly"),
                self.assertRaisesRegex(hb.BridgeError, "still running after the quit"),
            ):
                hb.launch("2026", model, source, 5.0)
            self.assertEqual(model.read_text(), "kept")

    def test_a_key_that_was_not_sent_is_an_error(self) -> None:
        with self.machine({SKETCHUP: "2026", SKETCHUP_2027: "2027"}):
            hb.send_key("2026", 53)
            self.osascript.assert_called_once_with(hb.SEND_KEY, str(SKETCHUP), "53")
            self.osascript.return_value = (False, "not allowed assistive access")
            with self.assertRaisesRegex(hb.BridgeError, "not allowed assistive access"):
                hb.send_key("2026", 53)

    def test_focus_goes_back_to_another_sketchup_version(self) -> None:
        # By name, the other version looked like the SketchUp being driven, so it lost the screen.
        desk = Desk(SKETCHUP_2027)
        with desk.patched():
            hb.activate_sketchup_once("2026")
        self.assertEqual(desk.moves, [SKETCHUP, SKETCHUP_2027])

    BY_NAME: ClassVar[re.Pattern[str]] = re.compile(
        r"""\b(?:pgrep|pkill|killall)\b|\b(?:process|application|name\s+(?:is|=|contains))\s+\\?["']SketchUp"""
    )

    # System Events finds a window again by its process's name, whichever way the process was selected.
    WINDOW_BY_NAME: ClassVar[re.Pattern[str]] = re.compile(r"\bwindows whose\b|\bevery window\b|\b(?:tell|of) window\b")

    def test_no_host_kit_source_selects_sketchup_by_its_shared_name(self) -> None:
        folder = Path(hb.__file__).parent
        sources = [path for suffix in ("*.py", "*.rb", "*.sh", "*.swift") for path in folder.glob(suffix)]
        self.assertGreater(len(sources), 5)
        for path in sources:
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                self.assertIsNone(
                    self.BY_NAME.search(line),
                    f"{path.name}:{number} selects SketchUp by name, which every version shares; "
                    f"use sketchup_pids(version) and address the process by id",
                )
                self.assertIsNone(
                    self.WINDOW_BY_NAME.search(line),
                    f"{path.name}:{number} reaches a window through System Events, which looks its process up by "
                    f"the name every SketchUp version shares; use host_windows, which takes the process id",
                )

    def test_the_name_check_knows_each_way_to_select_by_name(self) -> None:
        for line in (
            '["pkill", "-9", "-x", "SketchUp"]',
            'tell process "SketchUp"',
            'tell application \\"SketchUp\\"',
            'first process whose name is "SketchUp"',
        ):
            self.assertIsNotNone(self.BY_NAME.search(line), line)
        for line in ('windows whose name contains " - SketchUp"', "get name of every window", 'tell window "a"'):
            self.assertIsNotNone(self.WINDOW_BY_NAME.search(line), line)


class OpenDocumentGuardTest(unittest.TestCase):
    """`launch` and `quit` refuse to close an open SketchUp document unless it is the only one and is a disposable
    fixture or a file with no unsaved changes, or the caller passed `--discard-open-documents`."""

    def test_fixture_path_classification_accepts_repo_host_worktree_and_temp_only(self) -> None:
        with TemporaryDirectory() as directory:
            # TemporaryDirectory itself lives under a macOS temp root (`/var/folders`), so this also
            # proves checkout boundaries take precedence over temp roots for `_private/clients/` and
            # non-host files inside a checkout or worktree located under a temp directory.
            root = Path(directory).resolve()
            main_repo = root / "main"
            worktree = main_repo / ".claude" / "worktrees" / "wt1"
            (main_repo / ".git" / "worktrees" / "wt1").mkdir(parents=True)
            worktree.mkdir(parents=True)
            (worktree / ".git").write_text(f"gitdir: {main_repo / '.git' / 'worktrees' / 'wt1'}\n")
            host_dir = main_repo / "_private" / "host" / "run"
            host_dir.mkdir(parents=True)
            outside = Path("/Users/someone/Projects/house.skp")
            escape_link = host_dir / "escape.skp"
            escape_link.symlink_to(outside)

            with patch.object(hb, "REPO_ROOT", worktree):
                self.assertTrue(hb.is_disposable_fixture(str(worktree / "_private" / "host" / "a09.skp")))
                self.assertTrue(hb.is_disposable_fixture(str(host_dir / "a09.skp")))
                self.assertTrue(hb.is_disposable_fixture(str(root / "scratch.skp")))

                self.assertFalse(hb.is_disposable_fixture(str(main_repo / "_private" / "clients" / "house.skp")))
                self.assertFalse(hb.is_disposable_fixture(str(worktree / "_private" / "clients" / "house.skp")))
                self.assertFalse(hb.is_disposable_fixture(str(main_repo / "working.skp")))
                self.assertFalse(hb.is_disposable_fixture(str(host_dir / ".." / ".." / "clients" / "house.skp")))
                self.assertFalse(hb.is_disposable_fixture(str(escape_link)))
                self.assertFalse(hb.is_disposable_fixture(str(outside)))
                self.assertFalse(hb.is_disposable_fixture(str(main_repo / "_private" / "host")))
                self.assertFalse(hb.is_disposable_fixture(""))
                self.assertFalse(hb.is_disposable_fixture("_private/host/a09.skp"))

        self.assertTrue(hb.is_disposable_fixture("/private/tmp/scratch.skp"))
        self.assertTrue(hb.is_disposable_fixture("/tmp/scratch.skp"))
        self.assertTrue(hb.is_disposable_fixture(str(Path(tempfile.gettempdir()) / "scratch.skp")))
        self.assertFalse(hb.is_disposable_fixture("/Users/someone/Projects/house.skp"))

    def test_quit_and_launch_refuse_changed_project_files_and_unsaved_documents(self) -> None:
        cases = (
            ("/Users/someone/Projects/house.skp", True, "house.skp"),
            (str(hb.REPO_ROOT / "_private" / "clients" / "tower.skp"), True, "tower.skp"),
            ("", True, "Untitled"),
            ("", False, "Untitled"),
            (str(hb.REPO_ROOT / "Makefile"), None, "Makefile"),  # a reply that does not say
            ("/Users/someone/Projects/moved.skp", False, "moved.skp"),  # only SketchUp still has it
        )
        for path, modified, expected_name in cases:
            active = {"open": True, "id": "1:7", "path": path, "title": Path(path).stem, "modified": modified}
            with (
                self.subTest(expected_name=expected_name),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                patch.object(hb, "evaluate", return_value=active),
                patch.object(hb, "close_documents") as close_mock,
                patch.object(hb, "request") as request_mock,
                patch.object(hb.subprocess, "run") as run_mock,
                patch.object(hb.time, "sleep"),
            ):
                with self.assertRaises(hb.BridgeError) as quit_error:
                    hb.quit_sketchup("2026")
                self.assertIn(expected_name, str(quit_error.exception))
                self.assertIn(hb.DISCARD_FLAG, str(quit_error.exception))
                close_mock.assert_not_called()
                request_mock.assert_not_called()
                run_mock.assert_not_called()

                with self.assertRaises(hb.BridgeError) as launch_error:
                    hb.launch("2026", Path("/private/tmp/next.skp"), None, 5.0)
                self.assertIn(expected_name, str(launch_error.exception))
                self.assertIn(hb.DISCARD_FLAG, str(launch_error.exception))
                close_mock.assert_not_called()
                request_mock.assert_not_called()
                run_mock.assert_not_called()

    def test_an_unchanged_project_file_is_allowed_only_as_the_one_open_document(self) -> None:
        path = str(hb.REPO_ROOT / "Makefile")  # any file outside the fixture folders
        active = {"open": True, "id": "1:7", "path": path, "title": "Makefile", "modified": False}
        with (
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "evaluate", return_value=active),
        ):
            with window_list(True, "Makefile - SketchUp 2026"):
                self.assertEqual(hb.guard_open_documents("2026", "launch"), hb.OpenModel("1:7", path, "Makefile"))
            with (
                window_list(True, "Makefile - SketchUp 2026\nhouse.skp - SketchUp 2026"),
                self.assertRaisesRegex(hb.BridgeError, "house.skp"),
            ):
                hb.guard_open_documents("2026", "launch")

    def test_refused_launch_with_fresh_from_does_not_overwrite_target_or_quit(self) -> None:
        with TemporaryDirectory() as directory:
            target = Path(directory) / "target.skp"
            source = Path(directory) / "blank.skp"
            target.write_bytes(b"original-bytes")
            source.write_bytes(b"fresh-bytes")
            with (
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                patch.object(
                    hb,
                    "evaluate",
                    return_value={
                        "open": True,
                        "id": "1:7",
                        "path": "/Users/someone/Projects/house.skp",
                        "title": "house",
                    },
                ),
                patch.object(hb, "quit_sketchup") as quit_mock,
                patch.object(hb.subprocess, "run") as run_mock,
                patch.object(hb, "wait") as wait_mock,
                self.assertRaises(hb.BridgeError),
            ):
                hb.launch("2026", target, source, 5.0)
            self.assertEqual(target.read_bytes(), b"original-bytes")
            quit_mock.assert_not_called()
            run_mock.assert_not_called()
            wait_mock.assert_not_called()

    def test_running_sketchup_without_answering_bridge_is_refused(self) -> None:
        def answer_or_raise(value: object) -> Callable[..., object]:
            def call(*_args: object, **_kwargs: object) -> object:
                if isinstance(value, BaseException):
                    raise value
                return value

            return call

        failures: list[tuple[str, object, object]] = [
            ("no state file", None, None),
            ("corrupt state file", json.JSONDecodeError("bad", "{", 1), None),
            ("connection refused", {"port": 1, "token": "t"}, ConnectionRefusedError("refused")),
            ("timeout", {"port": 1, "token": "t"}, TimeoutError("timed out")),
            ("ruby error", {"port": 1, "token": "t"}, hb.BridgeError("RuntimeError")),
            ("malformed reply", {"port": 1, "token": "t"}, "unexpected"),
        ]
        for label, state_result, eval_result in failures:
            with (
                self.subTest(label=label),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", side_effect=answer_or_raise(state_result)),
                patch.object(hb, "evaluate", side_effect=answer_or_raise(eval_result)),
                self.assertRaises(hb.BridgeError) as raised,
            ):
                hb.guard_open_documents("2026", "quit")
            self.assertIn(hb.DISCARD_FLAG, str(raised.exception))

    def test_fixture_active_document_allows_without_flag_only_when_it_is_the_sole_window(self) -> None:
        fixture_path = str((hb.REPO_ROOT / "_private" / "host" / "run" / "a09.skp").resolve())
        active = {"open": True, "id": "1:7", "path": fixture_path, "title": "a09"}

        for windows_reply in (
            (True, "a09.skp - SketchUp 2026"),
            (True, "a09 - SketchUp Pro 2026"),
            (True, "a09.skp — Edited - SketchUp 2026"),
        ):
            with (
                self.subTest(windows=windows_reply),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                patch.object(hb, "evaluate", return_value=active),
                window_list(*windows_reply, fixture_path),
            ):
                hb.guard_open_documents("2026", "launch")

        refused_windows = (
            (True, "a09.skp - SketchUp 2026\nhouse.skp - SketchUp 2026", "house.skp - SketchUp 2026"),
            (True, "a09.skp - SketchUp 2026\na09.skp - SketchUp 2026", "2 SketchUp documents"),
            (True, "", "may be on another Space"),
            (True, "house.skp - SketchUp 2026", "house.skp - SketchUp 2026"),
            (False, "not allowed assistive access", "not allowed assistive access"),
        )
        for ok, listing, expected in refused_windows:
            with (
                self.subTest(listing=listing),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                patch.object(hb, "evaluate", return_value=active),
                window_list(ok, listing, fixture_path),
                self.assertRaises(hb.BridgeError) as raised,
            ):
                hb.guard_open_documents("2026", "quit")
            self.assertIn(expected, str(raised.exception))
            self.assertIn(hb.DISCARD_FLAG, str(raised.exception))

    def test_a_copy_that_reports_a_fixture_s_path_is_a_project_file(self) -> None:
        # SketchUp 26.1.188 reported the path SketchUp 2027 wrote, and a changed copy was closed without a question.
        with TemporaryDirectory() as directory:
            reported = Path(directory) / "house.skp"
            reported.write_text("written by 2027")
            document = {"open": True, "id": "1:7", "path": str(reported), "title": "house", "modified": True}
            copy = "/Users/someone/Projects/house.skp"
            for shows, refused in (
                (copy, copy),
                ("", "shows no file"),
                (str(reported.with_name("other.skp")), "other.skp"),
                (str(reported), None),
                (str(reported.resolve()), None),
            ):
                with (
                    self.subTest(shows=shows),
                    patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                    patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                    patch.object(hb, "evaluate", return_value=document),
                    window_list(True, "house.skp - SketchUp 2026", shows),
                ):
                    if refused is None:
                        self.assertEqual(
                            hb.guard_open_documents("2026", "swap"), hb.OpenModel("1:7", str(reported), "house")
                        )
                        continue
                    with self.assertRaisesRegex(
                        hb.BridgeError, "has unsaved changes and cannot be confirmed"
                    ) as raised:
                        hb.guard_open_documents("2026", "swap")
                    self.assertIn(refused, str(raised.exception))
                    self.assertIn(hb.DISCARD_FLAG, str(raised.exception))

    def test_the_file_the_window_shows_must_be_on_disk_and_not_the_reported_path(self) -> None:
        # The temporary file SketchUp 2027 wrote is often gone by the time its copy is open. A window with another
        # title is another Model's, with the active one on another Space, so it says nothing about the active one.
        with TemporaryDirectory() as directory:
            there, gone = Path(directory) / "there.skp", Path(directory) / "gone.skp"
            accented = Path(directory) / "n\u00e9e.skp"
            there.write_text("saved")
            accented.write_text("saved")
            doubled = Path(directory) / "there.skp.skp"
            for reported, shows, title, refused in (
                (gone, there, "there", False),
                (gone, accented, "ne\u0301e", False),  # as SketchUp gave the title of that window's Model
                (there, gone, "gone", True),
                (gone, there, "gone", True),
                (there, doubled, "there.skp", True),
                (gone, there, "there.skp", True),  # the active Model is `there.skp.skp`, on another Space
            ):
                document = {"open": True, "id": "1:7", "path": str(reported), "title": title, "modified": False}
                with (
                    self.subTest(shows=shows.name, title=title),
                    patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                    patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                    patch.object(hb, "evaluate", return_value=document),
                    window_list(True, f"{shows.name} - SketchUp 2026", str(shows)),
                ):
                    if refused:
                        with self.assertRaisesRegex(hb.BridgeError, r"'(gone|there\.skp)\.skp' is no longer on disk"):
                            hb.guard_open_documents("2026", "quit")
                    else:
                        self.assertEqual(
                            hb.guard_open_documents("2026", "quit"), hb.OpenModel("1:7", str(reported), title)
                        )

    def test_single_letter_fixture_stem_does_not_match_unrelated_window(self) -> None:
        fixture_path = str((hb.REPO_ROOT / "_private" / "host" / "run" / "a.skp").resolve())
        with (
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "evaluate", return_value={"open": True, "id": "1:7", "path": fixture_path, "title": "a"}),
            window_list(True, "plan_b.skp - SketchUp 2026", fixture_path),
            self.assertRaises(hb.BridgeError) as raised,
        ):
            hb.guard_open_documents("2026", "quit")
        self.assertIn("plan_b.skp - SketchUp 2026", str(raised.exception))

    def test_no_active_model_allows_only_when_no_document_windows_are_open(self) -> None:
        with (
            patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
            patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
            patch.object(hb, "evaluate", return_value={"open": False}),
            window_list(True, ""),
        ):
            hb.guard_open_documents("2026", "quit")

        for ok, listing, expected in (
            (True, "house.skp - SketchUp 2026", "house.skp - SketchUp 2026"),
            (False, "not allowed assistive access", "not allowed assistive access"),
        ):
            with (
                self.subTest(listing=listing),
                patch.object(hb, "sketchup_pids", return_value=[SKETCHUP]),
                patch.object(hb, "read_state", return_value={"port": 1, "token": "t"}),
                patch.object(hb, "evaluate", return_value={"open": False}),
                window_list(ok, listing),
                self.assertRaises(hb.BridgeError) as raised,
            ):
                hb.guard_open_documents("2026", "quit")
            self.assertIn(expected, str(raised.exception))
            self.assertIn(hb.DISCARD_FLAG, str(raised.exception))

    def test_discard_open_documents_flag_bypasses_the_guard_on_quit_and_launch(self) -> None:
        running = iter([[SKETCHUP], []])
        with (
            patch.object(hb, "sketchup_pids", side_effect=lambda _version: next(running)),
            patch.object(hb, "read_state", return_value=None),
            patch.object(hb.subprocess, "run") as run_mock,
            patch.object(hb.time, "sleep"),
        ):
            outcome = hb.quit_sketchup("2026", discard_open_documents=True)
        self.assertIn("SketchUp quit cleanly", outcome)
        run_mock.assert_not_called()

        model = Path("/private/tmp/a09.skp")
        with (
            patch.object(hb, "guard_open_documents") as guard_mock,
            patch.object(hb, "quit_sketchup", return_value="SketchUp quit cleanly") as quit_mock,
            patch.object(hb, "recovery_copy", return_value=None),
            patch.object(hb, "sketchup_pids", return_value=[]),
            patch.object(hb.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)),
            patch.object(hb, "wait", return_value={"port": 1, "pid": 2}),
            patch.object(hb, "evaluate", side_effect=opens(model)),
            patch.object(hb.time, "sleep"),
            patch("builtins.print"),
        ):
            hb.launch("2026", model, None, 5.0, discard_open_documents=True)
        guard_mock.assert_not_called()
        quit_mock.assert_called_once_with("2026", discard_open_documents=True)

    def test_discard_open_documents_handles_corrupt_bridge_state_on_quit_and_launch(self) -> None:
        running = iter([[SKETCHUP], []])
        with (
            patch.object(hb, "sketchup_pids", side_effect=lambda _version: next(running)),
            patch.object(hb, "read_state", side_effect=json.JSONDecodeError("bad", "{", 1)),
            patch.object(hb.subprocess, "run") as run_mock,
            patch.object(hb.time, "sleep"),
        ):
            outcome = hb.quit_sketchup("2026", discard_open_documents=True)
        self.assertIn("SketchUp quit cleanly", outcome)
        self.assertIn("bridge state unreadable", outcome)
        run_mock.assert_not_called()

        with TemporaryDirectory() as directory:
            support = Path(directory)
            state_file = support / "SketchUp 2026" / "SketchUp" / "ph_composer_host_bridge.json"
            state_file.parent.mkdir(parents=True)
            state_file.write_text("{corrupt")
            model = Path("/private/tmp/a09.skp")
            running_launch = iter([[SKETCHUP], []])
            with (
                patch.object(hb, "SUPPORT", support),
                patch.object(hb, "sketchup_pids", side_effect=lambda _version: next(running_launch, [])),
                patch.object(hb, "recovery_copy", return_value=None),
                patch.object(hb.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)),
                patch.object(hb, "wait", return_value={"port": 1, "pid": 2}),
                patch.object(hb, "evaluate", side_effect=opens(model)),
                patch.object(hb.time, "sleep"),
                patch("builtins.print"),
            ):
                state = hb.launch("2026", model, None, 5.0, discard_open_documents=True)
            self.assertEqual(state, {"port": 1, "pid": 2})
            self.assertFalse(state_file.exists())

    def test_cli_parses_discard_open_documents_for_launch_and_quit_and_exits_one_on_refusal(self) -> None:
        stderr = io.StringIO()
        with (
            patch.object(hb.sys, "argv", ["host_bridge.py", "quit"]),
            patch.object(
                hb,
                "quit_sketchup",
                side_effect=hb.BridgeError(f"refusing to quit: pass {hb.DISCARD_FLAG}"),
            ),
            patch.object(hb.sys, "stderr", stderr),
        ):
            self.assertEqual(hb.main(), 1)
        self.assertIn(hb.DISCARD_FLAG, stderr.getvalue())

        with (
            patch.object(hb.sys, "argv", ["host_bridge.py", "quit", hb.DISCARD_FLAG]),
            patch.object(hb, "quit_sketchup", return_value="SketchUp not running") as quit_mock,
            patch("builtins.print"),
        ):
            self.assertEqual(hb.main(), 0)
        quit_mock.assert_called_once_with(hb.DEFAULT_VERSION, discard_open_documents=True)

        with (
            patch.object(hb.sys, "argv", ["host_bridge.py", "launch", "/private/tmp/a.skp", hb.DISCARD_FLAG]),
            patch.object(hb, "launch", return_value={"port": 1, "pid": 2}) as launch_mock,
            patch("builtins.print"),
        ):
            self.assertEqual(hb.main(), 0)
        self.assertTrue(launch_mock.call_args.kwargs["discard_open_documents"])

        for abbreviated in (
            ["host_bridge.py", "quit", "--d"],
            ["host_bridge.py", "launch", "/private/tmp/a.skp", "--d"],
            ["host_bridge.py", "swap", "/private/tmp/a.skp", "--d"],
        ):
            with (
                self.subTest(argv=abbreviated),
                patch.object(hb.sys, "argv", abbreviated),
                patch.object(hb, "quit_sketchup") as quit_mock,
                patch.object(hb, "launch") as launch_mock,
                patch.object(hb.sys, "stderr", io.StringIO()),
                self.assertRaises(SystemExit) as exited,
            ):
                hb.main()
            self.assertEqual(exited.exception.code, 2)
            quit_mock.assert_not_called()
            launch_mock.assert_not_called()

    @unittest.skipUnless(shutil.which("ruby"), "needs a ruby to run the active-document read")
    def test_active_document_ruby_reads_identity_and_changes_without_touching_shared_binding(self) -> None:
        stub = (
            'require "json"; '
            "def Process.pid; 1; end; class M; def initialize(p, t); @p = p; @t = t; end; def object_id; 7; end; "
            "def path; @p; end; def title; @t; end; "
            "def modified?; @p.empty?; end; end; "
            "module Sketchup; def self.active_model; $model; end; end; "
        )
        cases = (
            ("nil", {"open": False}),
            (
                'M.new("/tmp/a09.skp", "a09")',
                {"open": True, "id": "1:7", "path": "/tmp/a09.skp", "title": "a09", "modified": False},
            ),
            ('M.new("", "")', {"open": True, "id": "1:7", "path": "", "title": "", "modified": True}),
        )
        for model, expected in cases:
            script = f"{stub}m = 42; $model = {model}; puts JSON.generate({hb.ACTIVE_DOCUMENT}); "
            script += "puts m, $phc_checked.equal?($model)"
            result = subprocess.run(["ruby", "-e", script], capture_output=True, text=True, check=True)
            lines = result.stdout.splitlines()
            self.assertEqual(json.loads(lines[0]), expected, model)
            self.assertEqual(lines[1:], ["42", "true"], model)


class RecoveryCopyTest(unittest.TestCase):
    def test_only_a_scratch_fixture_has_its_recovery_copy_cleared(self) -> None:
        working = hb.SUPPORT / "SketchUp 2026" / "SketchUp" / "working"
        self.assertEqual(hb.recovery_copy("2026", hb.REPO_ROOT / "_private/host/run/a09.skp"), working / "a09.skp")
        self.assertEqual(hb.recovery_copy("2026", Path("/private/tmp/scratch.skp")), working / "scratch.skp")
        for kept in (Path("/Users/someone/Projects/house.skp"), hb.REPO_ROOT / "_private/clients/tower.skp"):
            self.assertIsNone(hb.recovery_copy("2026", kept), kept)


class TailTest(unittest.TestCase):
    def test_tail_names_a_missing_file_instead_of_printing_nothing(self) -> None:
        with TemporaryDirectory() as directory:
            absent = Path(directory) / "console.log"
            self.assertIn(str(absent), hb.tail(absent, 10))

    def test_tail_returns_the_last_lines_and_survives_undecodable_bytes(self) -> None:
        with TemporaryDirectory() as directory:
            path = Path(directory) / "console.log"
            path.write_bytes(b"one\ntwo\n" + b"\xff\xfe" + b"\nfour\n")

            self.assertEqual(hb.tail(path, 2).splitlines()[-1], "four")


class CommandRegistryTest(unittest.TestCase):
    def test_the_registry_is_exactly_the_documented_command_set(self) -> None:
        # Exact, not a subset: a command silently dropped from the registry is a command the
        # usage block still promises.
        self.assertEqual(
            set(hb.COMMANDS),
            {
                "wait",
                "ping",
                "quit",
                "launch",
                "swap",
                "eval",
                "state",
                "save",
                "shot",
                "key",
                "console",
                "show-model",
                "wait-for",
                "diagnostics",
                "fault",
            },
        )
        for name, (configure, run) in hb.COMMANDS.items():
            self.assertTrue(callable(configure), name)
            self.assertTrue(callable(run), name)
