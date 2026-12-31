# /// script
# requires-python = ">=3.11"
# ///
"""Drive the real SketchUp host from a terminal through the development bridge.

The bridge (tools/hostkit/host_bridge.rb, installed with `make bridge-install`) evaluates Ruby inside
the running SketchUp on the main thread. This client wraps it with the lifecycle steps that need
care on macOS: launching with one document (and no recovered-version prompt for a scratch fixture),
quitting without a save dialog however many documents are open, saving past the Purge Unused prompt,
and waiting for deferred work.

    uv run tools/hostkit/host_bridge.py launch <model.skp> [--fresh-from <accepted.skp>] [--discard-open-documents]
    uv run tools/hostkit/host_bridge.py swap <model.skp> [--fresh-from <accepted.skp>]  # same process, no relaunch
    uv run tools/hostkit/host_bridge.py eval 'PhComposerHost.state'
    uv run tools/hostkit/host_bridge.py eval --file scenario.rb
    uv run tools/hostkit/host_bridge.py state
    uv run tools/hostkit/host_bridge.py save
    uv run tools/hostkit/host_bridge.py shot <name> --dir <evidence-dir>
    uv run tools/hostkit/host_bridge.py key 53            # Escape, through System Events
    uv run tools/hostkit/host_bridge.py show-model <title text>  # fronts SketchUp, then hands focus back
    uv run tools/hostkit/host_bridge.py console --tail 40  # what the Ruby Console showed
    uv run tools/hostkit/host_bridge.py wait-for session_settled --param session=<uuid> --deadline 30 --json
    uv run tools/hostkit/host_bridge.py diagnostics --session <uuid> --severity warning --json
    uv run tools/hostkit/host_bridge.py fault arm failed_write --session <uuid> --key unit_system --json
    uv run tools/hostkit/host_bridge.py quit [--discard-open-documents]

`eval` prints captured stdout, then the result (JSON when the value serializes, else `inspect`).
Exit status 1 on a Ruby error, 2 when the bridge is unreachable. `wait-for` polls a named read-only
condition in separate host calls (tools/hostkit/host_wait.py) and exits 0 only when it was met. `fault`
arms, observes and restores a named development fault (tools/hostkit/host_faults.py) and exits 0 only when
the operation held.
"""

from __future__ import annotations

import argparse
import contextlib
import ctypes
import errno
import fcntl
import json
import math
import os
import signal
import socket
import subprocess
import sys
import time
import unicodedata
from collections.abc import Callable, Generator
from dataclasses import dataclass
from pathlib import Path
from typing import Any

# ty checks a PEP 723 script in its own environment, without the script's directory that Python puts on
# sys.path at run time, so this sibling import resolves when run and not for ty.
import host_diagnostics  # ty: ignore[unresolved-import]
import host_faults  # ty: ignore[unresolved-import]
import host_wait  # ty: ignore[unresolved-import]
import host_windows  # ty: ignore[unresolved-import]

ruby_string = host_diagnostics.ruby_string
SUPPORT = Path.home() / "Library" / "Application Support"
APP = Path("/Applications/SketchUp {version}/SketchUp.app")
REPO_ROOT = Path(__file__).resolve().parents[2]
TEMP_ROOTS = (Path("/tmp"), Path("/private/tmp"), Path("/var/folders"), Path("/private/var/folders"))
HELPERS = Path(__file__).resolve().parent / "host_helpers.rb"
ESCAPE_KEY_CODE = 53
# SketchUp's window when it has opened no Model. SketchUp 26.1.188 stops there even when it was given one, and opens
# it about 2.5 s after that window is closed. A SketchUp that is not signed in stops there too, and opens nothing.
WELCOME_WINDOW = "Welcome to SketchUp"
WELCOME_GRACE_S = 3.0
OPENS_AFTER_WELCOME_S = 10.0
DISCARD_FLAG = "--discard-open-documents"
# The version every host kit command drives unless told otherwise. `make install` and `make bridge-install` have the
# same default, which a test compares.
DEFAULT_VERSION = "2027"
# A wait poll's reply is a small projection; anything larger is not one, and parsing it could outlast the budget.
MAX_WHOLE_REPLY_BYTES = 1024 * 1024
# Side-effect-free active document identity for the open-document guard: works even when SketchUp was
# opened manually without loading `host_helpers.rb`, and keeps absolute paths out of `PhComposerHost.state`.
# The global holds the Model that was read, so that its `object_id` is still its own when a close step compares it. The
# process counts too: each new SketchUp gives its first Models the same ids.
MODEL_ID = '->(m) { "#{Process.pid}:#{m.object_id}" }'
ACTIVE_DOCUMENT = (
    "->(; m) { m = $phc_checked = Sketchup.active_model; "
    f'm ? {{ "open" => true, "id" => {MODEL_ID}.call(m), '
    '"path" => m.path.to_s, "title" => m.title.to_s, '
    '"modified" => m.modified? } '
    ': { "open" => false } }.call'
)


class BridgeError(RuntimeError):
    pass


class StoppedAtWelcome(BridgeError):
    pass


class ProjectFileLeftOpen(BridgeError):
    """A project file could not be closed with its changes kept, so its SketchUp must not be killed."""


# ----------------------------------------------------------------------------- transport


def state_path(version: str) -> Path:
    return SUPPORT / f"SketchUp {version}" / "SketchUp" / "ph_composer_host_bridge.json"


def read_state(version: str) -> dict[str, Any] | None:
    path = state_path(version)
    if not path.is_file():
        return None
    state = json.loads(path.read_text())
    try:
        pid = int(state["pid"])
        if pid <= 0:  # 0 and negative pids signal process groups, and would look alive
            return None
        os.kill(pid, 0)
    except (OSError, ValueError, OverflowError):
        return None
    return state


def request(state: dict[str, Any], payload: dict[str, Any], timeout: float, *, whole: bool = False) -> dict[str, Any]:
    """One request and its reply. `timeout` bounds each socket operation; with `whole`, it bounds the request
    as a whole: every operation gets only what is left, and TimeoutError is raised once nothing is."""
    payload = dict(payload, token=state["token"])
    deadline = time.monotonic() + timeout

    def remaining() -> float:
        left = deadline - time.monotonic()
        if left <= 0:
            raise TimeoutError("the reply did not arrive within the remaining budget")
        return left

    with socket.create_connection(("127.0.0.1", int(state["port"])), timeout=timeout) as sock:
        if whole:
            sock.settimeout(remaining())
        sock.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        chunks: list[bytes] = []
        received = 0
        while True:
            if whole:
                sock.settimeout(remaining())
            chunk = sock.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
            received += len(chunk)
            if whole and received > MAX_WHOLE_REPLY_BYTES:
                raise ValueError(f"the reply exceeded {MAX_WHOLE_REPLY_BYTES} bytes")
    line = b"".join(chunks).decode("utf-8").strip()
    if not line:
        raise ConnectionError("empty reply from the bridge")
    return json.loads(line)


def stopped_at_welcome(pid: int) -> bool:
    """Whether this SketchUp shows its Welcome window and no Model. An unreadable window list is not a yes."""
    windows = shown_windows(pid) or []
    return not shows_model(windows) and any(window.title == WELCOME_WINDOW for window in windows)


def shown_windows(pid: int) -> list[host_windows.Node] | None:
    """The windows of a SketchUp that may have no bridge yet, or None when they cannot be read."""
    try:
        return host_windows.read_windows(pid, depth=0)
    except (host_windows.WindowError, OSError):
        return None


def shows_model(windows: list[host_windows.Node]) -> bool:
    """A Model's window is a standard window whatever its title, which 2027 leaves empty at times."""
    return any(window.subrole == "AXStandardWindow" for window in windows)


def wait(version: str, timeout: float) -> dict[str, Any]:
    """Wait for the bridge to answer. Ends early when SketchUp stays at its Welcome window, where it loads no
    extension until a person acts."""
    deadline = time.monotonic() + timeout
    at_welcome_since: float | None = None
    while time.monotonic() < deadline:
        state = read_state(version)
        if state is not None:
            try:
                answer = request(state, {"ping": True}, timeout=5.0)
                if answer.get("ok"):
                    return state
            except OSError:
                pass
        if not any(stopped_at_welcome(pid) for pid in sketchup_pids(version)):
            at_welcome_since = None
        elif at_welcome_since is None:
            at_welcome_since = time.monotonic()
        elif time.monotonic() - at_welcome_since >= WELCOME_GRACE_S:
            raise StoppedAtWelcome(
                f"SketchUp {version} stopped at its {WELCOME_WINDOW!r} window and opened no Model, so it loaded no "
                f"extension. Usually its sign-in was refused, which can pass by the next start: launch "
                f"again. If it stops here again, open SketchUp {version} and sign in"
            )
        time.sleep(1.0)
    raise TimeoutError(f"no host bridge within {timeout:.0f}s")


def reply(version: str, code: str, timeout: float = 300.0) -> dict[str, Any]:
    """Send Ruby to the live bridge and return its whole reply document, error replies included.
    The `eval` command needs the document (stdout, backtrace, ok); `evaluate` needs the value."""
    state = read_state(version)
    if state is None:
        raise BridgeError("host bridge is not running (no live state file)")
    return request(state, {"code": code}, timeout=timeout)


def evaluate(version: str, code: str, timeout: float = 300.0) -> Any:
    """Evaluate Ruby and return its JSON value (or `inspect` text). Raises BridgeError on a Ruby error."""
    answer = reply(version, code, timeout=timeout)
    if not answer.get("ok"):
        trace = "\n  ".join(answer.get("backtrace", [])[:6])
        raise BridgeError(f"{answer.get('error')}\n  {trace}".rstrip())
    value = answer.get("value")
    return value if value is not None else answer.get("result")


def evaluate_in_background(version: str, code: str) -> subprocess.Popen[bytes]:
    """Start an eval in a child process so this process can dismiss a dialog it triggers."""
    return subprocess.Popen(
        [sys.executable, str(Path(__file__).resolve()), "--sketchup-version", version, "eval", code],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


# ----------------------------------------------------------------------------- macOS control


def executable_path(pid: int) -> str | None:
    """The file a process runs, asked of the kernel: `ps` can show only the name it was started with. None when
    the process has gone."""
    libproc = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
    path = ctypes.create_string_buffer(4096)
    if libproc.proc_pidpath(pid, path, len(path)) > 0:
        return os.fsdecode(path.value)
    if (code := ctypes.get_errno()) == errno.ESRCH:
        return None
    raise BridgeError(f"SketchUp process {pid} could not be identified: {os.strerror(code)}")


def runs_version(pid: int, version: str) -> bool:
    """Whether a process runs this version's executable. SketchUp hard-links that file into a `code_sign_clone`
    folder at each start, and the kernel may answer with any of its names, so the file is compared and not its
    path. A clone's folder is named for the version, which answers for one that has been removed since."""
    executable = f"{str(APP).format(version=version)}/Contents/MacOS/SketchUp"
    path = executable_path(pid)
    if path is None or path == executable:
        return path is not None
    if f"/{sketchup_bundle(version)}.code_sign_clone/" in path:
        return True
    try:
        return os.path.samefile(path, executable)
    except OSError:
        return False


def sketchup_pids(version: str) -> list[int]:
    """The processes of this SketchUp version. Every version's process is named `SketchUp`, so they are told
    apart by the file each one runs. A process that cannot be listed or identified raises: read as "not
    running", it would let a launch or a quit go ahead unchecked."""
    command = ["ps", "-ax", "-o", "pid=,ucomm="]
    try:
        done = subprocess.run(command, capture_output=True, text=True, errors="replace", check=True, timeout=15)
    except (subprocess.SubprocessError, OSError) as error:
        raise BridgeError(f"the process list could not be read: {error}") from error
    processes = (line.strip().partition(" ") for line in done.stdout.splitlines())
    named = [int(pid) for pid, _, name in processes if name.strip() == "SketchUp"]
    return [pid for pid in named if runs_version(pid, version)]


def refuse_several(version: str, pids: list[int], command: str) -> None:
    """The bridge answers for one process, so a second one of the same version may hold anyone's work."""
    if len(pids) > 1:
        raise BridgeError(
            f"refusing to {command}: {len(pids)} SketchUp {version} processes are running ({pids}) and the bridge "
            f"answers for only one of them; quit the others from their own windows"
        )


def sketchup_pid(version: str) -> int:
    """The one process of this version, which the key and focus scripts and `host_windows` address."""
    pids = sketchup_pids(version)
    if not pids:
        raise BridgeError(f"SketchUp {version} is not running")
    refuse_several(version, pids, "act")
    return pids[0]


# Opens each script that acts on one process, given its pid as the first argument.
TELL_PROCESS = 'tell application "System Events" to tell (first process whose unix id is ((item 1 of argv) as integer))'
SEND_KEY = f"on run argv\n{TELL_PROCESS} to key code ((item 2 of argv) as integer)\nend run"


def send_key(version: str, key_code: int) -> None:
    """Send a key to SketchUp through System Events (needs Accessibility for the terminal app)."""
    ok, detail = osascript(SEND_KEY, str(sketchup_pid(version)), str(key_code))
    if not ok:
        raise BridgeError(f"the key was not sent: {detail}")


def sketchup_bundle(version: str) -> str:
    return f"com.sketchup.SketchUp.{version}"


def activate_app(bundle_id: str) -> None:
    """Best effort: a focus change that fails or times out must not abort a launch or a quit."""
    with contextlib.suppress(subprocess.SubprocessError, OSError):
        subprocess.run(
            ["osascript", "-e", f'tell application id "{bundle_id}" to activate'],
            capture_output=True,
            check=False,
            timeout=15,
        )


def activate_sketchup_once(version: str) -> None:
    """Bring SketchUp to the front for a moment, then hand focus back to the process that had it.
    SketchUp 2026 opened by `open -a` in the background can load no Ruby extension, the bridge
    included, until it is activated once."""
    with focus_handed_back(version):
        activate_app(sketchup_bundle(version))
        time.sleep(1.0)


def document_windows(version: str) -> list[host_windows.Node]:
    """The document windows of this SketchUp in the current Space, the one in front first."""
    windows = host_windows.read_windows(sketchup_pid(version), depth=0)
    return [window for window in windows if DOCUMENT_MARK in window.title]


def raise_document(version: str, title: str | None = None) -> str:
    """Front this SketchUp and raise the document window called `title`, or the first one, which makes its Model the
    active one: "phc_raised", "phc_no_window", "phc_changed" (not exactly one is called that), or why it failed."""
    try:
        windows = [window for window in document_windows(version) if title in (None, window.title)]
        if title is not None and len(windows) != 1:
            return "phc_changed"
        if not windows:
            return "phc_no_window"
        ok, detail = osascript(FRONT_PROCESS, str(sketchup_pid(version)))
        if not ok:
            return detail
        host_windows.raise_window(windows[0])
    except (host_windows.WindowError, OSError) as error:
        return str(error)
    return "phc_raised"


def raise_remaining_document(version: str) -> str:
    """Make a remaining document window key, then hand focus back. Closing the active Model leaves
    `Sketchup.active_model` nil while SketchUp 2026 is in the background, even with another document window open."""
    with focus_handed_back(version):
        if (answer := raise_document(version)) == "phc_raised":
            time.sleep(1.0)
        return answer


# show-model: show the one open Model whose name contains the wanted text. The Models are listed and matched
# before SketchUp is fronted, so a refusal leaves the screen alone. Values arrive as `argv` after `--`, never in a
# script's source. Focus goes back by process id, since two SketchUp versions share one name.
DOCUMENT_MARK = " - SketchUp"
UNSAVED_TITLE = "Untitled"
FRONTMOST_PROCESS = 'tell application "System Events" to get unix id of first process whose frontmost is true'
FRONT_PROCESS = f"on run argv\n{TELL_PROCESS} to set frontmost to true\nend run"
# A lambda with a block-local variable: the bridge evaluates every call in one shared binding.
ACTIVE_TITLE = "->(; m) { m = Sketchup.active_model; m && m.title }.call"
SHOW_DEADLINE_S = 15.0
MAX_SHOW_DEADLINE_S = 120.0
SHOW_INTERVAL_S = 0.25
RESTORE_CHECKS = 8
SWAP_SETTLE_S = 3.0
# SketchUp 27.0.300 lists its window again 0.5 to 2 s after it comes to the front from another Space.
WINDOW_RETURNS_S = 10.0


def osascript(script: str, *args: str) -> tuple[bool, str]:
    """Run one AppleScript with `args` as its argv: whether it succeeded, and its output or why it failed."""
    try:
        done = subprocess.run(
            ["osascript", "-e", script, "--", *args], capture_output=True, text=True, check=False, timeout=15
        )
    except (subprocess.SubprocessError, OSError) as error:
        return False, str(error)
    if done.returncode != 0:
        return False, (done.stderr or "").strip() or f"osascript exited {done.returncode}"
    return True, (done.stdout or "").strip()


def frontmost_process() -> int | None:
    """The process id of the app in front, or None when it cannot be read."""
    ok, pid = osascript(FRONTMOST_PROCESS)
    return int(pid) if ok and pid.isdigit() else None


def restore_process(pid: int) -> bool:
    """Front the process `pid` and read back that it is frontmost; activation can lag the request."""
    osascript(FRONT_PROCESS, str(pid))
    for _ in range(RESTORE_CHECKS):
        if frontmost_process() == pid:
            return True
        time.sleep(SHOW_INTERVAL_S)
    return frontmost_process() == pid


@contextlib.contextmanager
def focus_handed_back(version: str) -> Generator[None]:
    """Front the process that was in front again on the way out, an interrupt included. Only when this SketchUp
    is in front by then: a user who has moved to another app, another SketchUp version included, is left there."""
    previous = frontmost_process()
    already_in_front = previous in sketchup_pids(version)

    def hand_back() -> None:
        # Best effort: a failed lookup must not replace the error that ended the action.
        with contextlib.suppress(BridgeError):
            if previous is not None and not already_in_front and frontmost_process() in sketchup_pids(version):
                restore_process(previous)

    try:
        yield
    finally:
        try:
            hand_back()
        except KeyboardInterrupt:  # hand back once more, then let the interrupt end the command
            hand_back()
            raise


def contains(title: str, wanted: str) -> bool:
    """The one match rule for a window's title part and the Model's title, so both sides agree."""
    return wanted.casefold() in title.casefold()


def wait_for_title(
    read: Callable[[str, float], Any], wanted: str, deadline_s: float
) -> tuple[str, str | None, str | None]:
    """Poll the active Model's title until it contains `wanted` under one deadline: the ending (`shown`,
    `timed_out`, `read_failed` or `bridge_unavailable`), the last title read, and why it ended when it was
    not shown. A reply that arrives after the deadline is `timed_out`, never `shown`."""
    started = time.monotonic()
    title: str | None = None
    while True:
        remaining = deadline_s - (time.monotonic() - started)
        if remaining <= 0:
            return "timed_out", title, "the active Model's title never contained the wanted text"
        try:
            observed = read(ACTIVE_TITLE, remaining)
        except host_wait.ReadError as error:
            return "read_failed", title, str(error)
        except TimeoutError:
            return "timed_out", title, "the last read did not answer within the remaining budget"
        except OSError as error:
            return "bridge_unavailable", title, str(error)
        title = observed if isinstance(observed, str) else None
        if time.monotonic() - started > deadline_s:
            return "timed_out", title, "the last read answered after the deadline"
        if title is not None and contains(title, wanted):
            return "shown", title, None
        time.sleep(min(SHOW_INTERVAL_S, max(0.0, deadline_s - (time.monotonic() - started))))


def show_model(version: str, wanted: str, deadline_s: float) -> dict[str, Any]:
    """Show the Model whose document window's title part contains `wanted`, then hand focus back to the
    process that had it. Refuses, without fronting SketchUp, when no window or more than one matches, the
    bridge is not answering, or the frontmost process cannot be read (focus could not go back). Once a raise
    is attempted, focus is handed back on every path. `deadline_s` bounds the wait for the switch only."""
    result: dict[str, Any] = {
        "ending": "refused",
        "wanted": wanted,
        "window": None,
        "before": None,
        "shown": None,
        "previous": None,
        "restored": None,
        "error": None,
    }
    if not wanted.strip():
        return result | {"error": "the wanted title text is empty"}
    if not (math.isfinite(deadline_s) and 0 < deadline_s <= MAX_SHOW_DEADLINE_S):
        return result | {"error": f"the deadline must be above 0 and at most {MAX_SHOW_DEADLINE_S:.0f} seconds"}
    try:
        raise_and_wait(version, wanted, deadline_s, result)
    except BridgeError as error:
        result["error"] = str(error)
    except KeyboardInterrupt:
        result |= {"ending": "cancelled", "error": "interrupted by the developer"}
    return result


def raise_and_wait(version: str, wanted: str, deadline_s: float, result: dict[str, Any]) -> None:
    """show_model's steps, filling `result` in place as they go, so an interrupt still reports what was done."""
    read = bridge_read(version)
    try:
        result["before"] = read(ACTIVE_TITLE, 10.0)
    except host_wait.ReadError as error:
        result["error"] = f"the active Model's title could not be read: {error}"
        return
    except OSError as error:
        result |= {"ending": "bridge_unavailable", "error": str(error)}
        return
    if (previous := frontmost_process()) is None:
        result["error"] = "the frontmost process could not be read, so focus could not be handed back"
        return
    result["previous"] = previous
    layout = model_layout(version)
    ok, windows, detail = layout.listed(version)
    if not ok:
        result["error"] = f"the document windows could not be read: {detail}"
        return
    matching = [name for name in windows if contains(layout.name_part(name), wanted)]
    if not matching:
        result["error"] = f"no document window's title contains the wanted text; open: {windows}"
        return
    if len(matching) > 1:
        result["error"] = f"more than one document window matches: {matching}"
        return
    if matching[0].startswith(UNSAVED_TITLE):
        # An unsaved Model's Ruby title is empty, so its switch could never be confirmed.
        result["error"] = f"an unsaved Model cannot be confirmed by its title: {matching[0]}"
        return
    result["window"] = matching[0]
    try:
        ok, answer = layout.show(version, matching[0], result["before"])
        if ok:
            result["ending"], result["shown"], result["error"] = wait_for_title(read, wanted, deadline_s)
        else:
            result |= {"ending": "raise_failed", "error": f"the Model could not be shown: {answer}"}
    finally:
        try:
            result["restored"] = restore_process(previous)
        except KeyboardInterrupt:  # restore once more, then let the interrupt end the command as cancelled
            result["restored"] = restore_process(previous)
            raise


def run_with_dialog_guard(version: str, code: str, timeout: float = 120.0, escape_after: float = 3.0) -> str:
    """Run `code`; if the reply has not returned after `escape_after` seconds, send Escape to
    dismiss a modal dialog (the SketchUp 2026 Purge Unused prompt on save) and keep waiting."""
    child = evaluate_in_background(version, code)
    started = time.monotonic()
    while child.poll() is None:
        time.sleep(1.0)
        if time.monotonic() - started > escape_after:
            with contextlib.suppress(BridgeError):  # the child reports what matters: its own error, or the timeout
                send_key(version, ESCAPE_KEY_CODE)
        if time.monotonic() - started > timeout:
            child.kill()
            raise BridgeError(
                f"the guarded eval did not return; a dialog may still be open in SketchUp. "
                f"Open windows: {open_windows(version)}"
            )
    out, err = child.communicate()
    if child.returncode != 0:
        raise BridgeError(err.decode("utf-8", "replace").strip() or out.decode("utf-8", "replace"))
    return out.decode("utf-8", "replace").strip()


# Closes a Model with no save prompt. `changes` says what becomes of unsaved changes: DROP_CHANGES, REFUSE_CHANGES, or
# the file to save a copy to first. The check, the copy and the close share one host call, so no edit falls between
# them. `file` is where the Model is on disk, and a project file that is no longer there counts as changed. The copy
# is a `save_copy`: a Save As would move a "This Model only" agent token onto its path. `Model#close(true)` also closes
# a document while SketchUp is in the background, where `performClose:` does nothing.
DROP_CHANGES, REFUSE_CHANGES = "drop", "refuse"
CLOSE_MODEL = (
    "->(m, file, changes; name) { "
    'name = file.empty? ? "Untitled" : File.basename(file); '
    f'if changes != "{DROP_CHANGES}" && (m.modified? || !file.empty? && !File.file?(file)); '
    f'raise "#{{name}} has changes that are not on disk, so it was left open; save it, or pass {DISCARD_FLAG}" '
    f'if changes == "{REFUSE_CHANGES}"; '
    "unless m.save_copy(changes) && File.size?(changes); "
    "File.delete(changes) if File.exist?(changes); "
    'raise "no copy of the changes in #{name} could be saved, so it was left open"; end; end; '
    "m.active_path = nil if m.active_path; m.close(true); true }"
)
# Whether `m` is the Model that was checked. The path alone cannot say: SketchUp 2026 can report one path for two
# files. The id alone cannot either: a Save As since the check may have made a fixture a project file.
IS_CHECKED = f"->(m, id, path) {{ {MODEL_ID}.call(m) == id && m.path.to_s == path }}"
# Only the active Model is reachable from Ruby, so a second document (after Cmd-N, say) is closed on the next pass,
# once its window is raised; quitting with one still dirty waits on a save prompt until the process is killed.
# Copies of one file share a guid, so the closed Model is told from the next by its object, kept in a global so
# that its id is not reused.
CLOSE_ACTIVE = (
    "->(id, path, file, changes) { $phc_closing = Sketchup.active_model; next :phc_no_document unless $phc_closing; "
    f"next :phc_changed unless {IS_CHECKED}.call($phc_closing, id, path); "
    f"{CLOSE_MODEL}.call($phc_closing, file, changes); "
    '"phc_closed:#{$phc_closing.object_id}" }'
)
ACTIVE_ID = "->(; m) { m = Sketchup.active_model; m ? m.object_id.to_s : :phc_no_document }.call"
# Closes only the Model that was checked: whichever Model is active is the one Ruby can close.
CLOSE_CHECKED = (
    "->(id, path, file, changes; m) { m = Sketchup.active_model; "
    f"next false unless m && {IS_CHECKED}.call(m, id, path); {CLOSE_MODEL}.call(m, file, changes) }}"
)
# Reads only, and leaves `$phc_checked` alone.
CHECKED_IS_ACTIVE = f"->(id, path; m) {{ m = Sketchup.active_model; m ? {IS_CHECKED}.call(m, id, path) : false }}"
MAX_DOCUMENTS = 50
CLOSE_TIMEOUT_S = 60.0
# A close that first saves a copy of a large project file.
COPY_TIMEOUT_S = 300.0
# From a timer, because SketchUp ends inside the call. `send_action("terminate:")` does nothing in SketchUp 2027.
QUIT = "UI.start_timer(0.3, false) { Sketchup.quit }"
# For a quit that was not told to discard anything: a document can open between the last check and this timer.
QUIT_IF_NONE_OPEN = "UI.start_timer(0.3, false) { Sketchup.quit unless Sketchup.active_model }"


def last_line(output: str) -> str:
    """The eval's printed value, which is its last output line: console prints come before it."""
    lines = output.strip().splitlines()
    return lines[-1].strip() if lines else ""


def last_value(output: str) -> str:
    return last_line(output).strip('"')


@dataclass(frozen=True)
class OpenModel:
    """The active Model as it was read: which one it is (`MODEL_ID`), `Model#path` and `Model#title`."""

    id: str
    path: str
    title: str

    @property
    def identity(self) -> str:
        """The arguments of `IS_CHECKED`."""
        return f"{ruby_string(self.id)}, {ruby_string(self.path)}"


def active_model(version: str, timeout: float = 10.0) -> OpenModel | None:
    active = evaluate(version, ACTIVE_DOCUMENT, timeout=timeout)
    return OpenModel(active["id"], active["path"], active["title"]) if active["open"] else None


def document_left(version: str, closed: str) -> bool:
    """Whether the document `closed` stopped being the active one within five seconds. The last check
    raises rather than reading a bridge error as "still open"."""
    for _ in range(9):
        time.sleep(0.5)
        with contextlib.suppress(BridgeError, OSError, TimeoutError):
            if evaluate(version, ACTIVE_ID, timeout=10.0) != closed:
                return True
    time.sleep(0.5)
    return evaluate(version, ACTIVE_ID, timeout=10.0) != closed


def set_aside_folder(version: str) -> Path:
    """Where the host kit keeps the files it must not lose, beside SketchUp's own `working` folder."""
    folder = SUPPORT / f"SketchUp {version}" / "SketchUp" / "ph_composer_set_aside"
    folder.mkdir(parents=True, exist_ok=True)
    return folder


@dataclass(frozen=True)
class OpenFile:
    """The active Model's file. `path` is where it is on disk, which `Model#path` can have wrong in SketchUp 2026.
    `doubt` says why it may be a project file, and is "" for a disposable fixture."""

    path: str
    doubt: str


@dataclass(frozen=True)
class Closing:
    """What a Ruby close step is told: the Model that was checked, its file on disk, and what to do with unsaved
    changes."""

    model: OpenModel
    file: str
    changes: str

    @property
    def arguments(self) -> str:
        return f"{self.model.identity}, {ruby_string(self.file)}, {ruby_string(self.changes)}"


@contextlib.contextmanager
def unsaved_changes(version: str, model: OpenModel, *, keep: bool) -> Generator[Closing]:
    """How a Ruby close step treats this Model. A fixture's changes are dropped. A project file's are refused, or with
    `keep` saved as a copy, whose place is printed even when a later step fails."""
    document = model_layout(version).open_file(version, model.path, model.title)
    if not document.doubt:
        yield Closing(model, document.path, DROP_CHANGES)
        return
    if not keep:
        yield Closing(model, document.path, REFUSE_CHANGES)
        return
    name = Path(document.path).stem or UNSAVED_TITLE
    # A file name may take 255 bytes, and one character up to 4.
    copy = set_aside_folder(version) / f"{name[:50]}-{time.time_ns()}.skp"
    try:
        yield Closing(model, document.path, str(copy))
    finally:
        if copy.is_file():
            print(f"saved a copy of {name} with its unsaved changes to {copy}")


def close_active(version: str) -> str:
    """Close the active document, with a copy of a project file's unsaved changes saved first."""
    model = active_model(version, timeout=CLOSE_TIMEOUT_S)  # a busy SketchUp is killed after this
    if model is None:
        return "phc_no_document"
    fixture = False
    try:
        with unsaved_changes(version, model, keep=True) as closing:
            fixture = closing.changes == DROP_CHANGES
            code = f"{CLOSE_ACTIVE}.call({closing.arguments})"
            timeout = CLOSE_TIMEOUT_S if fixture else COPY_TIMEOUT_S
            return last_value(run_with_dialog_guard(version, code, timeout=timeout))
    except (BridgeError, OSError) as error:
        if fixture:
            raise
        raise ProjectFileLeftOpen(f"SketchUp was left running: {error}") from error


def close_documents(version: str) -> str:
    """Close every open document, one active document at a time; say how far it got. A project file that could not
    be closed with its changes kept raises instead, since SketchUp is killed when it does not quit after this."""
    closed = 0
    for _ in range(MAX_DOCUMENTS):
        try:
            answer = close_active(version)
            if answer == "phc_no_document":
                if (raised := raise_remaining_document(version)) == "phc_no_window":
                    return f"closed {closed} documents"
                if raised != "phc_raised":
                    return (
                        f"closed {closed} documents; stopped: no active Model and no window could be raised: {raised}"
                    )
                if (answer := close_active(version)) == "phc_no_document":
                    return f"closed {closed} documents; stopped: a document window is open but no Model is active"
            if answer == "phc_changed":  # another document became active since it was read
                continue
            if not answer.startswith("phc_closed:"):
                return f"closed {closed} documents; stopped: the close step answered {answer!r}"
            if not document_left(version, answer.removeprefix("phc_closed:")):
                return f"closed {closed} documents; stopped: the active document stayed open after its close"
        except ProjectFileLeftOpen:
            raise
        except (BridgeError, OSError, TimeoutError) as error:
            return f"closed {closed} documents; the close step failed: {error}"
        closed += 1
    return f"closed {closed} documents; stopped at the limit of {MAX_DOCUMENTS}"


def checkout_roots() -> tuple[Path, ...]:
    """Repository roots whose `_private/host/` counts as disposable (this checkout and, in a worktree, main)."""
    repo_root = REPO_ROOT.resolve()
    roots = [repo_root]
    git_marker = repo_root / ".git"
    if git_marker.is_file():
        # A linked worktree's `.git` file points into `<main>/.git/worktrees/<name>`; allow its `_private/host/`.
        text = git_marker.read_text(encoding="utf-8", errors="replace").strip()
        if text.startswith("gitdir:"):
            raw_gitdir = Path(text.removeprefix("gitdir:").strip())
            gitdir = raw_gitdir.resolve() if raw_gitdir.is_absolute() else (repo_root / raw_gitdir).resolve()
            if gitdir.parent.name == "worktrees" and gitdir.parent.parent.name == ".git":
                main_root = gitdir.parent.parent.parent
                if main_root not in roots:
                    roots.append(main_root)
    return tuple(roots)


def is_disposable_fixture(raw_path: str) -> bool:
    """Whether `raw_path` is a disposable fixture under `_private/host/` or a fixed OS temporary folder.

    Checkout boundaries take precedence over temporary roots so a checkout or worktree under `/tmp` or
    `/var/folders` still protects `_private/clients/` and other non-host files inside it.
    """
    if not raw_path:
        return False
    candidate = Path(raw_path)
    if not candidate.is_absolute():
        return False
    resolved = candidate.resolve()
    for repo_root in checkout_roots():
        if resolved.is_relative_to(repo_root):
            host_root = repo_root / "_private" / "host"
            return resolved != host_root and resolved.is_relative_to(host_root)
    return any(
        resolved != temp_root and resolved.is_relative_to(temp_root)
        for temp_root in (root.resolve() for root in TEMP_ROOTS)
    )


def outside_the_fixture_folders(raw_path: str) -> str:
    if is_disposable_fixture(raw_path):
        return ""
    return "is not a disposable fixture (under _private/host/ or a temporary folder)"


# ----------------------------------------------------------------------------- SketchUp version differences

# Everything the host kit does differently for one SketchUp version is in this section. To drop SketchUp 2026,
# delete `WindowPerModel` with the scripts only it uses, and let `model_layout` return `TabPerModel`.
FIRST_TABBED_VERSION = 2027
OPENED = "[Sketchup::Model::LOAD_STATUS_SUCCESS, Sketchup::Model::LOAD_STATUS_SUCCESS_MORE_RECENT]"


def composed(name: str) -> str:
    """`name` with each accent joined to its letter. SketchUp 2026 gives a window's title so and `Model#title` not."""
    return unicodedata.normalize("NFC", name)


class WindowPerModel:
    """SketchUp 2026: each Model has a window of its own, read and raised through System Events."""

    # It would have to close the file first, and then has no Model active to open it beside.
    REOPENS_THE_OPEN_FILE = False
    # The document's window need not be on this Space: `open_file` doubts what it cannot see.
    in_reach = staticmethod(contextlib.nullcontext)
    # `Sketchup.open_file` crashes SketchUp 26.1.188 when no Model is active, so the next document is opened beside
    # the old one, never after closing it, and the check runs in the same host call as the open.
    OPEN_BESIDE = (
        "->(path; status) { "
        'raise "no Model is active; opening a file now would crash SketchUp, use `launch`" '
        "unless Sketchup.active_model; "
        "status = Sketchup.open_file(path, with_status: true); "
        f"next true if {OPENED}.include?(status); "
        'raise "SketchUp could not open #{File.basename(path)} (status #{status.inspect}); the open Model was kept" }'
    )

    @staticmethod
    def listed(version: str) -> tuple[bool, list[str], str]:
        """The document windows' titles, or why they could not be read."""
        try:
            return True, [window.title for window in document_windows(version)], ""
        except (host_windows.WindowError, OSError) as error:
            return False, [], str(error)

    @staticmethod
    def name_part(listed: str) -> str:
        return listed.rpartition(DOCUMENT_MARK)[0]

    @classmethod
    def is_model(cls, listed: str, raw_path: str, title: str) -> bool:
        """Whether a listed window is the active Model's."""
        name = composed(cls.name_part(listed)).strip().casefold()
        candidates = [composed(c).casefold() for c in (Path(raw_path).name, Path(raw_path).stem, title) if c]
        return any(
            name == candidate or name == f"{candidate}.skp" or name.startswith((f"{candidate} ", f"{candidate}\u2014"))
            for candidate in candidates
        )

    @classmethod
    def open_file(cls, version: str, raw_path: str, title: str) -> OpenFile:
        """The file of the active Model, whose `Model#path` is `raw_path`. When SketchUp 2027 wrote a file and it was
        then copied, the copy's `Model#path` is the path 2027 wrote. So the one document window says which file it is,
        and must agree for a fixture. With several windows none can be matched to the active Model. The one window can
        also be another Model's, with the active one on another Space. So when the paths differ, the window's counts
        only if its file is called by the Model's `title`, which 2026 has right."""
        outside = outside_the_fixture_folders(raw_path)
        if not raw_path:
            return OpenFile(raw_path, outside)
        shown = ""
        try:
            windows = document_windows(version)
            if len(windows) == 1:
                shown = host_windows.document_path(windows[0])
                found = f"SketchUp reports {raw_path}, but window {windows[0].title!r} shows {shown or 'no file'}"
            else:
                titles = ", ".join(window.title for window in windows) or "its window may be on another Space"
                found = f"{len(windows)} SketchUp documents are listed ({titles})"
        except (host_windows.WindowError, BridgeError, OSError) as error:
            found = f"its window could not be read ({error})"
        if not outside and is_disposable_fixture(shown) and same_file(Path(shown), Path(raw_path)):
            return OpenFile(shown, "")
        path = shown if shown and cls.is_named(shown, title) else raw_path
        return OpenFile(path, outside or f"cannot be confirmed as a disposable fixture: {found}")

    @staticmethod
    def is_named(path: str, title: str) -> bool:
        return composed(Path(path).stem) == composed(title)

    @classmethod
    def has_open(cls, version: str, active: OpenModel, model: Path) -> bool:
        """Whether the active Model is the file `model`. `Model#path` counts only when no window says otherwise and it
        has the Model's title: for a copy of a file SketchUp 2027 saved, it names the file 2027 wrote."""
        path = cls.open_file(version, active.path, active.title).path
        return cls.is_named(path, active.title) and same_file(Path(path), model)

    @staticmethod
    def show(version: str, listed: str, _active_title: str | None) -> tuple[bool, str]:
        answer = raise_document(version, listed)
        return answer == "phc_raised", answer

    @classmethod
    def replace(cls, version: str, model: Path, windows: list[str], timeout: float, closing: Closing) -> None:
        """Open `model` beside the document being closed, then close that one. In the background the new Model is not
        active until its window is raised, so SketchUp is fronted only for that."""
        open_in_host(version, f"{cls.OPEN_BESIDE}.call({ruby_string(str(model))})", model, "was kept", timeout)
        close_old = f"{CLOSE_CHECKED}.call({closing.arguments})"
        is_active = f"{CHECKED_IS_ACTIVE}.call({closing.model.identity})"

        def closes() -> bool:
            return evaluate(version, close_old, timeout=timeout) is True

        with focus_handed_back(version):
            if not closes():  # the new Model is already active
                for window in windows:
                    raise_document(version, window)
                comes_true(lambda: evaluate(version, is_active, timeout=10.0) is True)
                if not closes():
                    raise BridgeError(f"{Path(closing.file).name} could not be closed; {model.name} is open beside it")
            osascript(
                FRONT_PROCESS, str(sketchup_pid(version))
            )  # brings its Space forward, so the window can be raised
            raised = raise_document(version)
            if not becomes_active(version, model):
                raise BridgeError(f"{model.name} did not become the active Model ({raised}); use `launch`")


class TabPerModel:
    """SketchUp 2027: one window holds every Model as a tab, and a tab can be pulled out into its own window. Both
    are read through the Accessibility API (`host_windows.py`), which gives names and no paths."""

    REOPENS_THE_OPEN_FILE = True
    # Only the active Model can be closed, and a Model that opens is active at once, so closing the old one second
    # would take a click on its tab. Unlike 2026, SketchUp 27.0.300 opens a file with no Model active.
    CLOSE_THEN_OPEN = (
        "->(path, id, old, file, changes; m, status) { m = Sketchup.active_model; "
        f'raise "the active Model changed, so nothing was closed" unless m && {IS_CHECKED}.call(m, id, old); '
        f"{CLOSE_MODEL}.call(m, file, changes); "
        'raise "another Model is open, so #{File.basename(path)} was not opened" if Sketchup.active_model; '
        "status = Sketchup.open_file(path, with_status: true); "
        f"next true if {OPENED}.include?(status); "
        'raise "SketchUp could not open #{File.basename(path)} (status #{status.inspect}); the old Model is closed, '
        'use `launch`" }'
    )
    # Ruby holds an object only for a Model some code has asked for, so this can prove the list short, never whole.
    KNOWN_MODELS = "Sketchup.active_model; ObjectSpace.each_object(Sketchup::Model).count(&:valid?)"

    @staticmethod
    @contextlib.contextmanager
    def in_reach(version: str) -> Generator[None]:
        """Hold SketchUp in front for as long as its open Models are read, if its main window is on another Space,
        where Accessibility does not list it. Then hand the focus back. SketchUp stays where it is when no app can be
        read to hand it back to. That, every other unreadable list and a window that does not come are left for
        `listed` to refuse."""
        pids = sketchup_pids(version)
        missing = len(pids) == 1 and isinstance(reading_error(pids[0]), host_windows.MainWindowNotListed)
        if not missing or not bridge_is_live(version) or frontmost_process() is None:
            yield
            return
        try:
            with focus_handed_back(version):
                restore_process(pids[0])
                comes_true(lambda: reading_error(pids[0]) is None, within=WINDOW_RETURNS_S)
                yield
        finally:
            # The window stays listed while macOS slides back to the other Space, so a check that began then would not
            # bring SketchUp forward, and would lose the window before it had read it.
            comes_true(lambda: isinstance(reading_error(pids[0]), host_windows.MainWindowNotListed))

    @classmethod
    def listed(cls, version: str) -> tuple[bool, list[str], str]:
        """Every open Model's name, or why they could not all be read."""
        try:
            names = [model.name for model in host_windows.open_models(host_windows.read_windows(sketchup_pid(version)))]
            known = evaluate(version, cls.KNOWN_MODELS, timeout=10.0)
        except host_windows.MainWindowNotListed as error:
            forward = f"osascript -e 'tell application id \"{sketchup_bundle(version)}\" to activate'"
            return False, [], f"{error}; bring it forward with `{forward}`, then run this again"
        except (host_windows.WindowError, BridgeError, OSError, ValueError) as error:
            return False, [], str(error)
        if not isinstance(known, int) or known > len(names):
            return False, names, f"SketchUp has {known} Models open and its windows show {len(names)}: {names}"
        return True, names, ""

    @staticmethod
    def name_part(listed: str) -> str:
        return listed

    @staticmethod
    def is_model(listed: str, _raw_path: str, title: str) -> bool:
        return listed == title

    @staticmethod
    def open_file(_version: str, raw_path: str, _title: str) -> OpenFile:
        return OpenFile(raw_path, outside_the_fixture_folders(raw_path))

    @staticmethod
    def has_open(_version: str, active: OpenModel, model: Path) -> bool:
        return bool(active.path) and same_file(Path(active.path), model)

    @staticmethod
    def show(version: str, listed: str, active_title: str | None) -> tuple[bool, str]:
        """One real click, which is the only thing that switches a tab, and none when the Model is already active."""
        if listed == active_title:
            return True, "already active"
        pid = sketchup_pid(version)
        if not restore_process(pid):
            return False, "SketchUp could not be brought to the front"
        try:
            host_windows.click_model(pid, listed)
        except host_windows.WindowError as error:
            return False, str(error)
        return True, "clicked"

    @classmethod
    def replace(cls, version: str, model: Path, _windows: list[str], timeout: float, closing: Closing) -> None:
        """Close the old document and open `model` in one host call. SketchUp stays in the background."""
        code = f"{cls.CLOSE_THEN_OPEN}.call({ruby_string(str(model))}, {closing.arguments})"
        with focus_handed_back(version):
            open_in_host(version, code, model, "may be closed", timeout)
            if not becomes_active(version, model):
                raise BridgeError(f"{model.name} did not become the active Model; use `launch`")


def reading_error(pid: int) -> Exception | None:
    """Why this SketchUp's open Models cannot be read from its windows, or None when they can."""
    try:
        host_windows.open_models(host_windows.read_windows(pid))
    except (host_windows.WindowError, OSError) as error:
        return error
    return None


def bridge_is_live(version: str) -> bool:
    try:
        return read_state(version) is not None
    except (OSError, ValueError, TypeError, KeyError):
        return False


def model_layout(version: str) -> type[WindowPerModel] | type[TabPerModel]:
    return TabPerModel if int(version) >= FIRST_TABBED_VERSION else WindowPerModel


# ----------------------------------------------------------------------------- lifecycle


def guard_open_documents(version: str, command: str) -> OpenModel | None:
    """Refuse to close anything in a running SketchUp unless nothing is open, or the one open document is a disposable
    fixture or a file on disk with no unsaved changes. Returns that document's Model, or None when nothing is open."""
    pids = sketchup_pids(version)
    if not pids:
        return None
    refuse_several(version, pids, command)
    layout = model_layout(version)
    try:
        state = read_state(version)
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise BridgeError(
            f"refusing to {command}: SketchUp is running and the host bridge state could not be read ({error}); "
            f"save or close open documents, or pass {DISCARD_FLAG} to discard them"
        ) from error
    if state is None:
        raise BridgeError(
            f"refusing to {command}: SketchUp is running and the host bridge is not answering, "
            f"so open documents cannot be checked; save or close them, or pass {DISCARD_FLAG} to discard them"
        )
    try:
        active = evaluate(version, ACTIVE_DOCUMENT, timeout=10.0)
    except (BridgeError, OSError, TimeoutError, ValueError, TypeError, KeyError) as error:
        raise BridgeError(
            f"refusing to {command}: SketchUp is running and the host bridge did not answer ({error}), "
            f"so open documents cannot be checked; save or close them, or pass {DISCARD_FLAG} to discard them"
        ) from error
    if not isinstance(active, dict) or not isinstance(active.get("open"), bool):
        raise BridgeError(
            f"refusing to {command}: SketchUp is running and returned an unexpected active-document reply "
            f"({active!r}); save or close open documents, or pass {DISCARD_FLAG} to discard them"
        )
    if not active["open"]:
        ok, windows, detail = layout.listed(version)
        if not ok:
            raise BridgeError(
                f"refusing to {command}: no SketchUp Model is active and open document windows could not be read "
                f"({detail}); save or close open documents, or pass {DISCARD_FLAG} to discard them"
            )
        if windows:
            listed = ", ".join(windows)
            raise BridgeError(
                f"refusing to {command}: no SketchUp Model is active, but document window(s) are open ({listed}) "
                f"and cannot be checked; save or close them, or pass {DISCARD_FLAG} "
                f"to discard them"
            )
        return None
    model_id, raw_path, title = (active.get(key) for key in ("id", "path", "title"))
    if not isinstance(model_id, str) or not isinstance(raw_path, str) or not isinstance(title, str):
        raise BridgeError(
            f"refusing to {command}: SketchUp returned a malformed active-document identity ({active!r}); "
            f"save or close open documents, or pass {DISCARD_FLAG} to discard them"
        )
    if not raw_path:
        label = f"{title} (unsaved)" if title else f"{UNSAVED_TITLE} (unsaved)"
        raise BridgeError(
            f"refusing to {command}: active document {label!r} is unsaved and not a disposable fixture; "
            f"save or close it, or pass {DISCARD_FLAG} to discard open documents"
        )
    document = layout.open_file(version, raw_path, title)
    display = Path(document.path).name or raw_path
    if document.doubt:
        if active.get("modified") is not False:
            raise BridgeError(
                f"refusing to {command}: active document {display!r} has unsaved changes and {document.doubt}; "
                f"save it, or pass {DISCARD_FLAG} to close it, which saves a copy of the changes first"
            )
        if not Path(document.path).is_file():
            raise BridgeError(
                f"refusing to {command}: the file of active document {display!r} is no longer on disk; save it again, "
                f"or pass {DISCARD_FLAG} to discard open documents"
            )
    ok, windows, detail = layout.listed(version)
    if not ok:
        raise BridgeError(
            f"refusing to {command}: active document {display!r} can be closed, "
            f"but open SketchUp windows could not be read ({detail}) to confirm no other document is open; "
            f"close other documents or pass {DISCARD_FLAG} to discard open documents"
        )
    if len(windows) > 1:
        listed = ", ".join(windows)
        raise BridgeError(
            f"refusing to {command}: {len(windows)} SketchUp documents are open ({listed}); "
            f"the bridge can only verify the active document ({display!r}), so other open documents may hold "
            f"unsaved changes; close them or pass {DISCARD_FLAG} to discard open documents"
        )
    if len(windows) == 1 and not layout.is_model(windows[0], raw_path, title):
        raise BridgeError(
            f"refusing to {command}: open SketchUp document {windows[0]!r} does not match the active "
            f"document ({display!r}); close other documents or pass {DISCARD_FLAG} to discard open documents"
        )
    return OpenModel(model_id, raw_path, title)


def close_checked(version: str, model: OpenModel | None) -> str:
    """Close the one document the guard checked, and prove that no other has opened since. Raises with SketchUp left
    running otherwise, since whatever opened may be anyone's."""
    flag = f"save or close open documents, or pass {DISCARD_FLAG} to discard them"
    if model is not None:
        with unsaved_changes(version, model, keep=False) as closing:
            code = f"{CLOSE_CHECKED}.call({closing.arguments})"
            closed = run_with_dialog_guard(version, code, timeout=CLOSE_TIMEOUT_S)
        if last_value(closed) != "true":
            raise BridgeError(f"refusing to quit: the active Model changed after it was checked; {flag}")
    for _ in range(5):
        active = active_model(version)
        ok, names, detail = model_layout(version).listed(version)
        if ok and not names and active is None:
            return f"closed {int(model is not None)} documents"
        time.sleep(1.0)
    raise BridgeError(f"refusing to quit: another document may be open ({', '.join(names) or detail}); {flag}")


def quit_sketchup(version: str, *, discard_open_documents: bool = False) -> str:
    """Quit without a save dialog: close every open document, then quit. Refuses what `guard_open_documents` does unless
    `discard_open_documents` is set, and always when two processes of this version run. With it, a project file's
    unsaved changes are saved as a copy first, and SketchUp is left running when that fails. Only with it is a host
    killed that the bridge cannot reach, or that is still running after 30 seconds. Another SketchUp version is never
    touched."""
    pids = sketchup_pids(version)
    if not pids:
        return "SketchUp not running"
    refuse_several(version, pids, "quit")
    in_reach = contextlib.nullcontext() if discard_open_documents else model_layout(version).in_reach(version)
    # The focus goes back at the end of this block and not later: SketchUp ends next, and cannot hand it back then.
    with in_reach:
        checked = None if discard_open_documents else guard_open_documents(version, "quit")
        try:
            state = read_state(version)
        except (OSError, ValueError, TypeError, KeyError) as error:
            state = None
            note = f"bridge state unreadable ({error}), so no document could be closed"
        else:
            note = "no live bridge, so no document could be closed"
        if state is None and stopped_at_welcome(pids[0]):
            note = "it was at its Welcome window"
            if opens_past_welcome(version):
                with contextlib.suppress(BridgeError, TimeoutError):  # it still ends below, by the kill
                    state = wait(version, ACTIVATE_AFTER)
        if state is not None:
            note = close_documents(version) if discard_open_documents else close_checked(version, checked)
    if state is not None:
        with contextlib.suppress(BridgeError, OSError, TimeoutError):
            request(state, {"code": QUIT if discard_open_documents else QUIT_IF_NONE_OPEN}, timeout=10.0)
    for _ in range(30):
        if pids[0] not in sketchup_pids(version):
            return f"SketchUp quit cleanly ({note})"
        time.sleep(1.0)
    if pids[0] in sketchup_pids(version):
        if not discard_open_documents:
            raise BridgeError(
                f"SketchUp did not quit within 30s ({note}) and was left running. Open windows: "
                f"{open_windows(version)}. Pass {DISCARD_FLAG} to end it"
            )
        with contextlib.suppress(ProcessLookupError):
            os.kill(pids[0], signal.SIGKILL)
            return (
                f"SketchUp did not quit within 30s; killed ({note}; no copy was saved of a document still open then, "
                f"which SketchUp may restore on the next launch)"
            )
    return f"SketchUp quit cleanly ({note})"


def recovery_copy(version: str, model: Path) -> Path | None:
    """SketchUp's autosave copy of `model`, which it offers back ("The recovered version of this file is newer")
    on the next open, for a disposable fixture only. Any other document, a client Model under `_private/`
    included, keeps its recovery copy."""
    if not is_disposable_fixture(str(model)):
        return None
    return SUPPORT / f"SketchUp {version}" / "SketchUp" / "working" / model.name


def set_recovery_copy_aside(version: str, model: Path) -> None:
    """Move the fixture's recovery copy out of SketchUp's folder. Never delete it: SketchUp names a copy by file
    name alone, so it can belong to a user's document of the same name."""
    copy = recovery_copy(version, model)
    if copy is None or not copy.is_file():
        return
    kept = set_aside_folder(version) / f"{copy.stem}-{time.time_ns()}{copy.suffix}"
    copy.rename(kept)
    print(f"moved a recovery copy named {copy.name} aside to {kept}")


def open_windows(version: str) -> str:
    """The names of SketchUp's open windows, to say which prompt is blocking (needs Accessibility)."""
    try:
        names = [window.title or "(untitled)" for window in host_windows.read_windows(sketchup_pid(version), depth=0)]
    except (BridgeError, host_windows.WindowError, OSError) as error:
        return f"(not readable: {error})"
    return ", ".join(names) or "(none)"


ACTIVATE_AFTER = 25.0


def wait_for_launch(version: str, timeout: float) -> dict[str, Any]:
    """Wait for the bridge of a SketchUp just opened. If it has written no state file `ACTIVATE_AFTER`
    seconds in while SketchUp runs, startup is stalled in the background: activate SketchUp once.
    Either way the wait runs to the full `timeout`."""
    deadline = time.monotonic() + timeout
    first = min(ACTIVATE_AFTER, timeout)
    try:
        return wait(version, first)
    except TimeoutError:
        if timeout <= first:
            raise
    activated = not state_path(version).is_file() and bool(sketchup_pids(version))
    if activated:
        print(f"no bridge state file {first:.0f}s into the launch; activating SketchUp once")
        activate_sketchup_once(version)
    try:
        return wait(version, deadline - time.monotonic())
    except TimeoutError:
        note = f" (SketchUp activated once at {first:.0f}s)" if activated else ""
        raise TimeoutError(f"no host bridge within {timeout:.0f}s{note}") from None


def opens_past_welcome(version: str) -> bool:
    """Close the Welcome window, and say whether SketchUp then opened a Model. One that opens nothing is not signed in,
    or was given nothing to open. It is ended, since the next launch would be refused: SketchUp 2027 goes with that
    window and 2026 needs its Quit item, pressed only where that window was closed and none is left. Nothing is closed
    unsaved or killed."""
    closed = set()
    for pid in sketchup_pids(version):
        if stopped_at_welcome(pid):
            with contextlib.suppress(host_windows.WindowError, OSError):  # SketchUp 2027 goes at once
                if host_windows.close_window(pid, WELCOME_WINDOW):
                    closed.add(pid)
    deadline = time.monotonic() + OPENS_AFTER_WELCOME_S
    while pids := sketchup_pids(version):
        if any(shows_model(shown_windows(pid) or []) for pid in pids):
            return True
        if time.monotonic() >= deadline:
            break
        time.sleep(0.5)
    for pid in closed.intersection(pids):
        if shown_windows(pid) == []:  # a window now is a question about a Model, and an unreadable list may hold one
            with contextlib.suppress(host_windows.WindowError, OSError):
                host_windows.press_quit(pid)
    for _ in range(10):
        if not sketchup_pids(version):
            print(f"SketchUp {version} was quit from its Welcome window")
            return False
        time.sleep(1.0)
    print(f"SketchUp {version} is still running")
    return False


def wait_past_welcome(version: str, timeout: float) -> dict[str, Any]:
    """Wait for the bridge, closing the Welcome window once if SketchUp stops there."""
    deadline = time.monotonic() + timeout
    try:
        return wait_for_launch(version, timeout)
    except StoppedAtWelcome:
        if not opens_past_welcome(version):
            raise
    return wait_for_launch(version, deadline - time.monotonic())


def launch(
    version: str, model: Path, fresh_from: Path | None, timeout: float, *, discard_open_documents: bool = False
) -> dict[str, Any]:
    """Quit this version of SketchUp if it runs, open `model` as the only document, wait for the bridge, load helpers.
    `open -a` fronts SketchUp; focus goes back to the process that had it once the bridge answers."""
    if not discard_open_documents:
        with model_layout(version).in_reach(version):
            guard_open_documents(version, "launch")
    fresh_bytes = fresh_from.read_bytes() if fresh_from is not None else None
    print(quit_sketchup(version, discard_open_documents=discard_open_documents))
    for _ in range(20):
        if not sketchup_pids(version):
            break
        time.sleep(1.0)
    else:
        raise BridgeError(f"refusing to launch: a SketchUp {version} is still running after the quit")
    refuse_locked(model, "launch")
    if fresh_bytes is not None:
        model.write_bytes(fresh_bytes)
    set_recovery_copy_aside(version, model)
    state_path(version).unlink(missing_ok=True)
    app = Path(str(APP).format(version=version))
    with focus_handed_back(version):
        for _attempt in range(5):
            done = subprocess.run(["open", "-a", str(app), str(model)], capture_output=True, check=False)
            if done.returncode == 0:
                break
            time.sleep(3.0)
        else:
            raise BridgeError(f"could not open {model} with {app}")
        try:
            state = wait_past_welcome(version, timeout)
        except TimeoutError as error:
            raise TimeoutError(
                f"{error}; a SketchUp prompt may be waiting, possibly on another display. "
                f"Open windows: {open_windows(version)}"
            ) from error
        # While SketchUp is in front, so that its window is on this Space and can say which file it shows.
        if not becomes_active(version, model):
            raise BridgeError(
                f"SketchUp did not show {model.name} as its active document (open windows: {open_windows(version)}); "
                f"it may have restored another one. Quit cleanly and launch again"
            )
    evaluate(version, f"load {ruby_string(str(HELPERS))}")
    return state


def refuse_stale_install(version: str) -> None:
    """Refuse when an extension file is newer than the running SketchUp: Ruby loaded the old ones at startup.
    The bridge writes its state file once, as SketchUp loads it. `st_ctime` moves with every install, whatever
    modification dates the archive carries."""
    plugins = state_path(version).parent / "Plugins"
    installed = [*plugins.glob("ph_composer.rb"), *plugins.glob("ph_composer_host_bridge.rb")]
    installed += [path for path in (plugins / "ph_composer").rglob("*") if path.is_file()]
    if max((path.stat().st_ctime for path in installed), default=0.0) > state_path(version).stat().st_mtime:
        raise BridgeError(
            "refusing to swap: the extension was installed after this SketchUp started, so it still runs the "
            "earlier build; use `launch`"
        )


def comes_true(check: Callable[[], bool], within: float = SWAP_SETTLE_S) -> bool:
    """Whether `check` holds within the time SketchUp takes, by default to make another Model the active one."""
    deadline = time.monotonic() + within
    while not check():
        if time.monotonic() >= deadline:
            return False
        time.sleep(SHOW_INTERVAL_S)
    return True


def becomes_active(version: str, model: Path) -> bool:
    def is_active() -> bool:
        active = active_model(version)
        return active is not None and model_layout(version).has_open(version, active, model)

    return comes_true(is_active)


def open_in_host(version: str, code: str, model: Path, old: str, timeout: float) -> None:
    try:
        evaluate(version, code, timeout=timeout)
    except TimeoutError as error:  # a damaged file raises a SketchUp error box that holds the main thread
        raise TimeoutError(
            f"{model.name} did not open within {timeout:.0f}s and the old document {old}; a SketchUp prompt may be "
            f"waiting. Open windows: {open_windows(version)}"
        ) from error


def same_file(one: Path, other: Path) -> bool:
    """Whether two paths name one file: a case-insensitive volume or a hard link gives it several."""
    if one.exists() and other.exists():
        return one.samefile(other)
    return one.resolve() == other.resolve()


def refuse_locked(model: Path, command: str) -> None:
    """Refuse a file some SketchUp has open. SketchUp 2027 holds a lock on each open file, and asks "currently
    locked by another user" about a file that any process has locked, which blocks Ruby until answered."""
    if not model.is_file():
        return
    with model.open("rb") as file:
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise BridgeError(
                f"refusing to {command}: {model.name} is already open in a SketchUp, possibly another version; "
                f"close it there, or use a copy"
            ) from None


def swap(
    version: str, model: Path, fresh_from: Path | None, timeout: float, *, discard_open_documents: bool = False
) -> None:
    """Replace the one open document with `model` in the same SketchUp process, or reopen it when `model` is that
    document. A fixture's changes are discarded. A project file must have none, unless `discard_open_documents` is set,
    which saves a copy of them first."""
    if read_state(version) is None:
        raise BridgeError("no running SketchUp answers the bridge, so there is nothing to swap; use `launch`")
    refuse_stale_install(version)
    if not (fresh_from or model).is_file():
        raise BridgeError(f"no such file: {fresh_from or model}")
    layout = model_layout(version)
    with layout.in_reach(version):
        checked = None if discard_open_documents else guard_open_documents(version, "swap")
        old = active_model(version)
        ok, windows, detail = layout.listed(version)
        # SketchUp 2026's window can be on another Space, and then none is listed.
        if old is None or not ok or len(windows) > 1:
            raise BridgeError(
                f"refusing to swap: it needs exactly one open document ({windows or detail}); use `launch`"
            )
        # The guard read the active Model for itself; this one is what gets closed.
        if not discard_open_documents and old != checked:
            raise BridgeError(f"refusing to swap: the active Model changed after it was checked ({old.title!r})")
        if not layout.has_open(version, old, model):
            refuse_locked(model, "swap")
        elif fresh_from is not None or not layout.REOPENS_THE_OPEN_FILE:
            raise BridgeError(f"refusing to swap: {model.name} is already open; swap to a copy, or use `launch`")
        if fresh_from is not None:
            model.write_bytes(fresh_from.read_bytes())
        set_recovery_copy_aside(version, model)
        with unsaved_changes(version, old, keep=discard_open_documents) as closing:
            layout.replace(version, model, windows, timeout, closing)
    evaluate(version, f"load {ruby_string(str(HELPERS))}")


# Saves through the Save menu action. `Model#save` writes the file without updating the modification date its
# macOS document remembers, so the user's next save warns that another application changed the file. The
# action reports no failure of its own (a prompt, another document in front), so the file must have been
# rewritten. `modified?` cannot say so: it stays true after a save inside an edit context.
# SketchUp 2026 writes before the action returns and 2027 after it, so the file is checked again in later host
# calls. SketchUp saves on the thread that answers them, so none can see a half-written file.
# The lambdas keep their names out of the binding every bridge request shares.
# For a copy of a file SketchUp 2027 saved, `Model#path` in 2026 names the file 2027 wrote, which may be gone. It names
# the copy once that is saved, and not after a No to "Save anyway?", so a path that moved is a save too.
# A file that is not there has an empty stamp, which is the same in JSON and in Ruby, and is never a saved file.
FILE_STAMP = "->(path; s) { next [] unless File.exist?(path); s = File.stat(path); [s.ino, s.mtime.to_r.to_s, s.size] }"
IS_SAVED = f"->(path, before; now) {{ now = {FILE_STAMP}.call(path); now.any? && now != before }}"
SAVE_ACTIVE = (
    "->(;m, before) { m = Sketchup.active_model; "
    'raise "no Model is active" unless m; '
    'raise "the Model has no file yet; save it once from SketchUp" if m.path.to_s.empty?; '
    f"before = {FILE_STAMP}.call(m.path); "
    'Sketchup.send_action("saveDocument:"); '
    f'{{ "path" => m.path, "before" => before, "saved" => {IS_SAVED}.call(m.path, before) }} }}.call'
)
SAVED_SINCE = f'->(path, before) {{ {{ "saved" => {IS_SAVED}.call(path, before) }} }}'
SAVE_CONFIRM_S = 30.0


def save(version: str) -> str:
    """Save the active Model, and return once its file has been rewritten."""
    answer = json.loads(last_line(run_with_dialog_guard(version, SAVE_ACTIVE)))
    path = answer["path"]
    check = f"{SAVED_SINCE}.call({ruby_string(path)}, {json.dumps(answer['before'])})"
    deadline = time.monotonic() + SAVE_CONFIRM_S
    while not answer["saved"]:
        if time.monotonic() >= deadline:
            raise BridgeError(
                f"SketchUp did not save {Path(path).name}: the file had not changed {SAVE_CONFIRM_S:.0f}s after the "
                f"save was asked for. A prompt may be open"
            )
        answer = json.loads(last_line(run_with_dialog_guard(version, check)))
    return "saved"


def tail(path: Path, lines: int) -> str:
    if not path.is_file():
        return f"(no file at {path})"
    return "\n".join(path.read_text(errors="replace").splitlines()[-lines:])


# ----------------------------------------------------------------------------- commands

# One entry per command: how it extends the subparser, and what it does. A new command is one
# entry, not another branch in a chain that had grown to 82 lines and a second copy of `evaluate`.


def takes_nothing(parser: argparse.ArgumentParser) -> None:
    pass


def run_wait(args: argparse.Namespace, version: str) -> None:
    state = wait(version, args.timeout)
    print(f"bridge ready on port {state['port']} (pid {state['pid']})")


def run_ping(args: argparse.Namespace, version: str) -> None:
    print(evaluate(version, ":pong"))


def configure_quit(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        DISCARD_FLAG,
        action="store_true",
        help="close open SketchUp documents that would be refused; unsaved changes in one that is not a disposable "
        "fixture are saved as a copy first, if the bridge answers",
    )


def run_quit(args: argparse.Namespace, version: str) -> None:
    print(quit_sketchup(version, discard_open_documents=args.discard_open_documents))


def configure_launch(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("model")
    parser.add_argument("--fresh-from")
    parser.add_argument(
        DISCARD_FLAG,
        action="store_true",
        help="close open SketchUp documents that would be refused; unsaved changes in one that is not a disposable "
        "fixture are saved as a copy first, if the bridge answers",
    )


def run_launch(args: argparse.Namespace, version: str) -> None:
    state = launch(
        version,
        Path(args.model).resolve(),
        Path(args.fresh_from).resolve() if args.fresh_from else None,
        min(args.timeout, 180.0),
        discard_open_documents=args.discard_open_documents,
    )
    print(f"launched {args.model}; bridge on port {state['port']} (pid {state['pid']}); helpers loaded")


def run_swap(args: argparse.Namespace, version: str) -> None:
    swap(
        version,
        Path(args.model).resolve(),
        Path(args.fresh_from).resolve() if args.fresh_from else None,
        min(args.timeout, 180.0),
        discard_open_documents=args.discard_open_documents,
    )
    print(f"opened {args.model} in the same SketchUp process; helpers loaded")


def configure_eval(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("code", nargs="?")
    parser.add_argument("--file")
    parser.add_argument("--json", action="store_true")


def run_eval(args: argparse.Namespace, version: str) -> int:
    code = Path(args.file).read_text() if args.file else args.code
    if code is None:
        raise BridgeError("eval needs code or --file")
    answer = reply(version, code, timeout=args.timeout)
    if args.json:
        print(json.dumps(answer, indent=2))
        return 0 if answer.get("ok") else 1
    if answer.get("stdout"):
        text = answer["stdout"]
        sys.stdout.write(text if text.endswith("\n") else text + "\n")
    if not answer.get("ok"):
        print(f"ERROR {answer.get('error')}", file=sys.stderr)
        for line in answer.get("backtrace", []):
            print(f"  {line}", file=sys.stderr)
        return 1
    value = answer.get("value")
    print(json.dumps(value) if value is not None else answer.get("result"))
    return 0


def run_state(args: argparse.Namespace, version: str) -> None:
    print(json.dumps(evaluate(version, "PhComposerHost.state"), indent=2))


def run_save(args: argparse.Namespace, version: str) -> None:
    print(save(version))


def configure_shot(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("name")
    parser.add_argument("--dir", required=True)


def run_shot(args: argparse.Namespace, version: str) -> None:
    name = json.dumps(args.name)
    directory = json.dumps(str(Path(args.dir).resolve()))
    print(evaluate(version, f"PhComposerHost.shot({name}, {directory})"))


def configure_key(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("key_code", type=int)


def run_key(args: argparse.Namespace, version: str) -> None:
    send_key(version, args.key_code)
    print(f"sent key code {args.key_code} to SketchUp")


def configure_tail(default: int) -> Callable[[argparse.ArgumentParser], None]:
    def configure(parser: argparse.ArgumentParser) -> None:
        parser.add_argument("--tail", type=int, default=default)

    return configure


def run_console(args: argparse.Namespace, version: str) -> None:
    state = read_state(version)
    path = (
        Path(state["console_log"])
        if state and state.get("console_log")
        else state_path(version).with_suffix(".console.log")
    )
    print(tail(path, args.tail))


def configure_show_model(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("title", help="text the document window's name and the Model's title both contain")
    parser.add_argument("--deadline", type=float, default=SHOW_DEADLINE_S, help="seconds to wait for the switch")


def run_show_model(args: argparse.Namespace, version: str) -> int:
    result = show_model(version, args.title, args.deadline)
    print(json.dumps(result, indent=2, allow_nan=False))
    if result["ending"] == "bridge_unavailable":
        return 2
    return 0 if result["ending"] == "shown" and result["restored"] else 1


def configure_wait_for(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("condition", help=f"one of {', '.join(sorted(host_wait.CONDITIONS))}")
    parser.add_argument("--param", action="append", default=[], metavar="NAME=VALUE")
    parser.add_argument("--deadline", type=float, default=host_wait.DEFAULT_DEADLINE_S, help="overall seconds")
    parser.add_argument("--interval", type=float, default=host_wait.DEFAULT_INTERVAL_S, help="seconds between polls")
    parser.add_argument("--json", action="store_true", help="print the versioned result document")
    parser.add_argument(
        "--diagnostics", action="store_true", help="add the session's recent warnings and errors from the log"
    )


def bridge_read(version: str) -> Callable[[str, float], Any]:
    """One wait poll: a single eval that must finish, connection to last byte, within the wait's remaining
    budget. Malformed bridge data is a lost bridge, not a crash."""

    def read(code: str, timeout: float) -> Any:
        deadline = time.monotonic() + timeout
        try:
            state = read_state(version)
            if state is None:
                raise ConnectionError("host bridge is not running (no live state file)")
            if not (isinstance(state, dict) and isinstance(state.get("token"), str)):
                raise ConnectionError("the bridge's state file is not a state document")
            left = deadline - time.monotonic()
            if left <= 0:
                raise TimeoutError("finding the bridge used the whole remaining budget")
            answer = request(state, {"code": code}, timeout=left, whole=True)
        except (ValueError, TypeError, KeyError, OverflowError, UnicodeDecodeError) as error:
            # Includes JSONDecodeError: a partial state file or reply, or one of the wrong shape.
            raise ConnectionError(f"the bridge's state file or reply was malformed: {error}") from error
        if not isinstance(answer, dict):
            raise ConnectionError("the bridge's reply was not a result document")
        if not answer.get("ok"):
            raise host_wait.ReadError(str(answer.get("error")))
        return answer.get("value")

    return read


def run_wait_for(args: argparse.Namespace, version: str) -> int:
    params, refused = host_wait.parse_params(args.param)
    read = bridge_read(version)
    result = host_wait.wait_for(
        args.condition, params, read, refused=refused, deadline_s=args.deadline, interval_s=args.interval
    )
    # Read within what is left of the deadline; never after a cancel, a refusal or a lost bridge.
    if args.diagnostics and result.ending not in ("invalid_condition", "bridge_unavailable", "cancelled"):
        budget = args.deadline - result.elapsed_ms / 1000
        result.diagnostics = host_diagnostics.for_wait(read, params, budget)
    if args.json:
        print(json.dumps(result.document(), indent=2, allow_nan=False))
    else:
        print(result.summary())
        if result.diagnostics is not None:
            print(host_diagnostics.summary(result.diagnostics))
    if result.ending == "met":
        return 0
    return 2 if result.ending == "bridge_unavailable" else 1


def configure_diagnostics(parser: argparse.ArgumentParser) -> None:
    for name in ("session", "incident", "run-id", "severity", "cursor"):
        parser.add_argument(f"--{name}")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--newest", action="store_true", help="the most recent matches instead of a page")
    parser.add_argument("--json", action="store_true", help="print the versioned read document")


def run_diagnostics(args: argparse.Namespace, version: str) -> int:
    names = {"session": "session", "incident": "incident", "run_id": "run_id", "severity": "severity"}
    filters: dict[str, Any] = {key: getattr(args, attr) for key, attr in names.items() if getattr(args, attr)}
    if args.cursor:
        filters["cursor"] = args.cursor
    if args.limit is not None:
        filters["limit"] = args.limit
    if args.newest:
        filters["newest"] = True
    try:
        document = host_diagnostics.read(bridge_read(version), filters, timeout=args.timeout)
    except host_wait.ReadError as error:
        raise BridgeError(str(error)) from error
    print(json.dumps(document, indent=2, allow_nan=False) if args.json else host_diagnostics.summary(document))
    return 0 if document.get("status") == "read" else 1


def configure_fault(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("operation", choices=host_faults.OPERATIONS)
    parser.add_argument("fault", choices=host_faults.NAMES)
    parser.add_argument("--session")
    parser.add_argument("--request", help="lost_reply: the request id whose result is dropped")
    parser.add_argument("--drop", action="append", help="silent_runtime: a runtime message type to drop")
    parser.add_argument("--key", help="failed_write: the display-preference key whose writes fail")
    parser.add_argument("--json", action="store_true", help="print the versioned control document")


def run_fault(args: argparse.Namespace, version: str) -> int:
    target = {name: value for name in ("session", "request", "drop", "key") if (value := getattr(args, name))}
    try:
        document = host_faults.run(bridge_read(version), args.operation, args.fault, target)
    except host_wait.ReadError as error:
        raise BridgeError(str(error)) from error
    output = (
        json.dumps(document, indent=2, allow_nan=False) if args.json else host_faults.summary(args.operation, document)
    )
    print(output)
    return 0 if host_faults.succeeded(args.operation, document) else 1


COMMANDS: dict[str, tuple[Callable[[argparse.ArgumentParser], None], Callable[..., Any]]] = {
    "wait": (takes_nothing, run_wait),
    "ping": (takes_nothing, run_ping),
    "quit": (configure_quit, run_quit),
    "launch": (configure_launch, run_launch),
    "swap": (configure_launch, run_swap),
    "eval": (configure_eval, run_eval),
    "state": (takes_nothing, run_state),
    "save": (takes_nothing, run_save),
    "shot": (configure_shot, run_shot),
    "key": (configure_key, run_key),
    "console": (configure_tail(40), run_console),
    "show-model": (configure_show_model, run_show_model),
    "wait-for": (configure_wait_for, run_wait_for),
    "diagnostics": (configure_diagnostics, run_diagnostics),
    "fault": (configure_fault, run_fault),
}


# ----------------------------------------------------------------------------- CLI


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sketchup-version", default=DEFAULT_VERSION, help="default: %(default)s")
    parser.add_argument("--timeout", type=float, default=300.0, help="seconds to wait for a reply or a completion")
    sub = parser.add_subparsers(dest="command", required=True)
    for name, (configure, _run) in COMMANDS.items():
        # Require the full `--discard-open-documents` spelling on destructive lifecycle commands.
        configure(sub.add_parser(name, allow_abbrev=name not in ("launch", "swap", "quit")))
    args = parser.parse_args()

    try:
        return COMMANDS[args.command][1](args, args.sketchup_version) or 0
    except BridgeError as error:
        print(f"ERROR {error}", file=sys.stderr)
        return 1
    except (OSError, TimeoutError) as error:
        print(f"host bridge unreachable: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    sys.exit(main())
