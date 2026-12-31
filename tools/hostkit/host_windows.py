"""SketchUp's windows and tabs, read and used through the Accessibility API by process id.

System Events is not used for windows: it finds one again by its process's name, which every SketchUp version
shares, so with two versions open it can miss the window or reach the other version's. It also lists no tabs.

SketchUp 2027 holds several Models in one window as tabs. It names its parts in each element's identifier: a tab
bar, a window pulled out of it, and the view that draws one Model. An open Model that is not listed could be closed
unsaved, so anything unexpected raises `WindowError` rather than leaving one out.
"""

from __future__ import annotations

import ctypes
import functools
import hashlib
import os
import subprocess
import time
from collections.abc import Iterator, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlsplit

TAB_BAR = "SketchUpTabBarWidget"
MAIN_WINDOW = "SketchUpMainWindow"
FLOATING_WINDOW = "SketchUpFloatingWindowWidget"
MODEL_VIEW = "ViewDockWidget"
UNSAVED_MARK = "*"
POINTER_SOURCE = Path(__file__).resolve().parent / "native_pointer.swift"
CACHE = Path.home() / "Library" / "Caches" / "ph_composer_hostkit"
SETTLE_S = 0.3
# Windows, their parts, and the parts of those: a tab and a Model's view are both two levels down.
READ_DEPTH = 2


class WindowError(RuntimeError):
    pass


class MainWindowNotListed(WindowError):
    """The one unreadable list that bringing SketchUp to the front can cure."""


@dataclass(frozen=True)
class Node:
    """One Accessibility element as it was read. `ref` is the live element, absent in tests."""

    role: str = ""
    identifier: str = ""
    title: str = ""
    description: str = ""
    frame: tuple[float, float, float, float] = (0.0, 0.0, 0.0, 0.0)
    children: tuple[Node, ...] = ()
    subrole: str = ""
    ref: Any = None


@dataclass(frozen=True)
class OpenModel:
    """`target` is what a click on shows this Model: its tab, or the window it was pulled out into."""

    name: str
    target: Node
    window: Node

    @property
    def click_point(self) -> tuple[float, float]:
        """Near the left end, clear of a tab's close button and of a pulled-out window's icon."""
        x, y, _width, _height = self.target.frame
        return (x + 24.0, y + 16.0) if self.target is not self.window else (x + 80.0, y + 16.0)


def open_models(windows: Sequence[Node]) -> list[OpenModel]:
    """Every open Model: the tabs of each tab bar, and each window a tab was pulled out into."""
    if not any(MAIN_WINDOW in part.identifier for window in windows for part in window.children):
        raise MainWindowNotListed("SketchUp's main window is not listed; it may be on another Space or still opening")
    found: list[OpenModel] = []
    for window in windows:
        # A pulled-out window looks like any dialog until its parts are read, so one without them may be a Model.
        if (window.title and not window.children) or any(
            part.role == "AXGroup" and FLOATING_WINDOW in part.identifier and not part.children
            for part in window.children
        ):
            raise WindowError(f"what window {window.title!r} holds could not be read")
        bars = [part for part in window.children if part.role == "AXTabGroup" and TAB_BAR in part.identifier]
        views = [part for part in window.children if any(MODEL_VIEW in inner.identifier for inner in part.children)]
        tabs = [tab for bar in bars for tab in bar.children if tab.role == "AXRadioButton"]
        found += [OpenModel(without_mark(tab.title), tab, window) for tab in tabs]
        if len(views) > len(bars):
            if bars or len(views) > 1 or not any(FLOATING_WINDOW in part.identifier for part in views):
                raise WindowError(f"window {window.title!r} shows a Model that is in no tab bar")
            found.append(OpenModel(without_mark(window.title), window, window))
    if any(not model.name for model in found):
        raise WindowError("an open Model has no readable name")
    return found


def without_mark(title: str) -> str:
    return title.removesuffix(UNSAVED_MARK)


# ----------------------------------------------------------------------------- one real click


def click_model(pid: int, name: str) -> None:
    """Show the Model `name` with one click, with SketchUp already in front. Its window is raised first, and the
    click is refused when anything else is at that point: a second click close to the first would pull the tab
    out of the window, so nothing here clicks twice. The pointer goes back where it was."""
    pointer = pointer_tool()
    raise_window(the_one(open_models(read_windows(pid)), name).window)
    time.sleep(SETTLE_S)
    model = the_one(open_models(read_windows(pid)), name)
    x, y = model.click_point
    if not is_at(model.target, x, y):
        raise WindowError(f"something else covers {name!r} at {x:.0f}, {y:.0f}, so it was not clicked")
    home = pointer_location()
    try:
        # A click with no pointer movement before it does not switch the tab.
        for gesture, gesture_x, gesture_y in (("move", x - 6, y - 2), ("move", x, y), ("click", x, y)):
            run_pointer(pointer, pid, gesture, gesture_x, gesture_y)
            time.sleep(SETTLE_S)
    finally:
        run_pointer(pointer, pid, "move", *home, required=False)


def the_one(models: Sequence[OpenModel], name: str) -> OpenModel:
    matching = [model for model in models if model.name == name]
    if len(matching) != 1:
        raise WindowError(f"{len(matching)} open Models are named {name!r}; open: {[model.name for model in models]}")
    return matching[0]


def run_pointer(tool: Path, pid: int, gesture: str, x: float, y: float, *, required: bool = True) -> None:
    command = [str(tool), str(pid), gesture, str(x), str(y)]
    try:
        done = subprocess.run(command, capture_output=True, text=True, check=False, timeout=15)
    except (subprocess.SubprocessError, OSError) as error:
        failure = str(error)
    else:
        failure = "" if done.returncode == 0 else done.stderr.strip() or f"exited {done.returncode}"
    if failure and required:
        raise WindowError(f"the pointer {gesture} failed: {failure}")


def pointer_tool() -> Path:
    """`native_pointer.swift`, compiled once per version of its source into this account's caches."""
    digest = hashlib.sha256(POINTER_SOURCE.read_bytes()).hexdigest()[:12]
    tool = CACHE / f"native_pointer-{digest}"
    if tool.is_file():
        return tool
    CACHE.mkdir(mode=0o700, parents=True, exist_ok=True)
    partial = tool.with_name(f"{tool.name}.{os.getpid()}")
    command = ["swiftc", str(POINTER_SOURCE), "-o", str(partial)]
    try:
        done = subprocess.run(command, capture_output=True, text=True, check=False, timeout=120)
    except (subprocess.SubprocessError, OSError) as error:
        raise WindowError(
            f"native_pointer.swift could not be compiled ({error}); run `xcode-select --install`"
        ) from error
    if done.returncode != 0:
        raise WindowError(f"native_pointer.swift could not be compiled: {done.stderr.strip()[-400:]}")
    partial.replace(tool)
    return tool


# ----------------------------------------------------------------------------- the Accessibility API

# Elements are never released: each command is one short process.

UTF8 = 0x08000100
POINT_VALUE, SIZE_VALUE = 1, 2
# "This element has no such attribute" and "it has no value": an answer, unlike every other error.
ABSENT = (-25205, -25212)
ERRORS = {
    -25202: "the window or tab has gone",
    -25204: "SketchUp did not answer",
    -25211: "this terminal app has no Accessibility permission",
}


class Pair(ctypes.Structure):
    """A CGPoint or a CGSize."""

    _fields_ = (("a", ctypes.c_double), ("b", ctypes.c_double))


@functools.cache
def frameworks() -> tuple[ctypes.CDLL, ctypes.CDLL]:
    """ApplicationServices and CoreFoundation, with the signatures used here."""
    ax = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
    cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    ref, out = ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)
    signatures: tuple[tuple[Any, Any, list[Any]], ...] = (
        (ax.AXUIElementCreateApplication, ref, [ctypes.c_int]),
        (ax.AXUIElementCreateSystemWide, ref, []),
        (ax.AXUIElementSetMessagingTimeout, ctypes.c_int, [ref, ctypes.c_float]),
        (ax.AXUIElementCopyAttributeValue, ctypes.c_int, [ref, ref, out]),
        (ax.AXUIElementCopyElementAtPosition, ctypes.c_int, [ref, ctypes.c_float, ctypes.c_float, out]),
        (ax.AXUIElementPerformAction, ctypes.c_int, [ref, ref]),
        (ax.AXValueGetValue, ctypes.c_bool, [ref, ctypes.c_int, ref]),
        (ax.CGEventCreate, ref, [ref]),
        (ax.CGEventGetLocation, Pair, [ref]),
        (cf.CFStringCreateWithCString, ref, [ref, ctypes.c_char_p, ctypes.c_uint32]),
        (cf.CFStringGetLength, ctypes.c_long, [ref]),
        (cf.CFStringGetCString, ctypes.c_bool, [ref, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]),
        (cf.CFStringGetTypeID, ctypes.c_ulong, []),
        (cf.CFGetTypeID, ctypes.c_ulong, [ref]),
        (cf.CFArrayGetCount, ctypes.c_long, [ref]),
        (cf.CFArrayGetValueAtIndex, ref, [ref, ctypes.c_long]),
        (cf.CFEqual, ctypes.c_bool, [ref, ref]),
    )
    for function, result, arguments in signatures:
        function.restype, function.argtypes = result, arguments
    return ax, cf


def cf_string(text: str) -> Any:
    _ax, cf = frameworks()
    return cf.CFStringCreateWithCString(None, text.encode(), UTF8)


def checked(code: int, action: str) -> None:
    if code != 0:
        raise WindowError(f"{action}: {ERRORS.get(code, f'Accessibility error {code}')}")


def attribute(element: Any, name: str) -> Any:
    """The attribute's value, or None when the element has none."""
    ax, _cf = frameworks()
    value = ctypes.c_void_p()
    code = ax.AXUIElementCopyAttributeValue(element, cf_string(name), ctypes.byref(value))
    if code in ABSENT:
        return None
    checked(code, f"{name} could not be read")
    return value.value


def text(element: Any, name: str) -> str:
    _ax, cf = frameworks()
    value = attribute(element, name)
    if value is None or cf.CFGetTypeID(value) != cf.CFStringGetTypeID():
        return ""
    buffer = ctypes.create_string_buffer(cf.CFStringGetLength(value) * 4 + 1)
    if not cf.CFStringGetCString(value, buffer, len(buffer), UTF8):
        raise WindowError(f"{name} could not be decoded")
    return buffer.value.decode()


def pair(element: Any, name: str, kind: int) -> tuple[float, float]:
    ax, _cf = frameworks()
    value, read = attribute(element, name), Pair()
    if value is None or not ax.AXValueGetValue(value, kind, ctypes.byref(read)):
        return 0.0, 0.0
    return read.a, read.b


def elements(element: Any, name: str) -> Iterator[Any]:
    _ax, cf = frameworks()
    if (array := attribute(element, name)) is not None:
        yield from (cf.CFArrayGetValueAtIndex(array, index) for index in range(cf.CFArrayGetCount(array)))


def node(element: Any, depth: int) -> Node:
    return Node(
        role=text(element, "AXRole"),
        subrole=text(element, "AXSubrole"),
        identifier=text(element, "AXIdentifier"),
        title=text(element, "AXTitle"),
        description=text(element, "AXDescription"),
        frame=(*pair(element, "AXPosition", POINT_VALUE), *pair(element, "AXSize", SIZE_VALUE)),
        children=tuple(node(child, depth - 1) for child in elements(element, "AXChildren")) if depth else (),
        ref=element,
    )


def read_windows(pid: int, depth: int = READ_DEPTH) -> list[Node]:
    """The windows of process `pid` in the current Space, without fronting it."""
    ax, _cf = frameworks()
    application = ax.AXUIElementCreateApplication(pid)
    ax.AXUIElementSetMessagingTimeout(application, 5.0)
    return [node(window, depth) for window in elements(application, "AXWindows")]


def document_path(window: Node) -> str:
    """The file `window` shows, or "" when it names none, as for a Model that was never saved."""
    url = urlsplit(text(window.ref, "AXDocument"))
    return unquote(url.path) if url.scheme == "file" else ""


def act(target: Node, action: str) -> None:
    ax, _cf = frameworks()
    checked(ax.AXUIElementPerformAction(target.ref, cf_string(action)), f"{action} on {target.title!r} failed")


def raise_window(window: Node) -> None:
    act(window, "AXRaise")


def close_window(pid: int, title: str) -> bool:
    """Press the close button of the window called `title`. False when it has gone."""
    for window in read_windows(pid, depth=1):
        for part in window.children:
            if window.title == title and part.subrole == "AXCloseButton":
                act(part, "AXPress")
                return True
    return False


def press_quit(pid: int) -> None:
    ax, _cf = frameworks()
    menu_bar = attribute(ax.AXUIElementCreateApplication(pid), "AXMenuBar")
    # The first menu is Apple's and the second is the application's own.
    for menu in list(elements(menu_bar, "AXChildren"))[1:2]:
        for item in (item for items in node(menu, 2).children for item in items.children):
            if item.title.startswith("Quit"):
                act(item, "AXPress")
                return


def is_at(target: Node, x: float, y: float) -> bool:
    """Whether `target`, or a part of the window `target`, is what a click at this screen point would reach."""
    ax, cf = frameworks()
    hit = ctypes.c_void_p()
    code = ax.AXUIElementCopyElementAtPosition(ax.AXUIElementCreateSystemWide(), x, y, ctypes.byref(hit))
    checked(code, f"what is at {x:.0f}, {y:.0f} could not be read")
    reached = (hit.value, attribute(hit.value, "AXWindow") if target.role == "AXWindow" else None)
    return any(found is not None and cf.CFEqual(found, target.ref) for found in reached)


def pointer_location() -> tuple[float, float]:
    ax, _cf = frameworks()
    location = ax.CGEventGetLocation(ax.CGEventCreate(None))
    return location.a, location.b
