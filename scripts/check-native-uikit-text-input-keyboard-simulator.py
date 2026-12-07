#!/usr/bin/env python3
"""Drives document text inputs with a hardware keyboard on a fresh iPad simulator.

Package tests cannot build a UIKit focus update, and XCUITest detaches the hardware keyboard after
each key, so this sends HID keys through idb instead: Tab, Shift-Tab, Return, Escape and typing
across two platform fields and the two inputs of the sample app's keyboard check screen. Each step
waits for its expected screen under a deadline and the app must stay alive throughout; a mismatch
or a crash exits 1 with the step log (and the crash reason when the app died).

Needs the packaged simulator app (scripts/package-apple-player.sh), `idb` (pip install fb-idb) and
`idb_companion` (brew install facebook/fb/idb-companion). The simulator is created for this run and
deleted afterwards.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import time
from typing import Callable

REPO = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_APP = (
    REPO
    / "build/apple-player-derived-data/Build/Products/Release-iphonesimulator"
    / "Remote Compose.app"
)
LAUNCH_ARGUMENT = "--native-text-input-keyboard-check"

# Keyboard page usage IDs (USB HID Usage Tables 1.5, section 10).
TAB, RETURN, ESCAPE = 43, 40, 41

# Accessibility identifiers the check screen and the player set.
FIELD_A = "keyboard-check-field-a"
FIELD_B = "keyboard-check-field-b"
EDITOR_PREFIX = "rc-native-text-input-"
LABEL_PREFIX = "rc-native-text-"
# Component ids of TextInputTestDocument.twoInputs(), which the screen plays.
FIRST_INPUT, FIRST_LABEL, MIRROR = 3, 4, 5
SECOND_INPUT, SECOND_LABEL = 11, 12
# The four keyboard stops in Tab order, and the text each starts with: the check screen's platform
# fields and the document's strings.
STOP_A, STOP_1, STOP_2, STOP_B = "platform field A", "input 1", "input 2", "platform field B"
STARTING_TEXT = {STOP_A: "field A", STOP_1: "initial", STOP_2: "second", STOP_B: "field B"}

SIMCTL = ["xcrun", "simctl"]

# Deadlines. Each step's measured time is printed, to size these from CI logs.
LAUNCH_SECONDS = 180
INSTALL_SECONDS = 300
BOOT_SECONDS = 300
STEP_SECONDS = 30
CRASH_LOG_LINES = 15
COMMAND_SECONDS = 60
# Covers rc_await_boot's own two deadlines (300 s, then 420 s after an erase) and its erase.
AWAIT_BOOT_SECONDS = 900
POLL_INTERVAL_SECONDS = 0.2


class CheckFailed(Exception):
    pass


@dataclasses.dataclass(frozen=True)
class Screen:
    """What the check screen shows: each field's text, and for each input whether its editor is
    open and the text it shows."""

    field_a: str | None
    first_input: str | None
    # The text after input 1, which reads input 1's string.
    mirror: str | None
    second_input: str | None
    field_b: str | None

    def differences(self, other: Screen) -> list[str]:
        pairs = ((field.name, getattr(self, field.name), getattr(other, field.name))
                 for field in dataclasses.fields(self))
        return [f"{name}: expected {wanted!r}, saw {seen!r}"
                for name, wanted, seen in pairs if wanted != seen]


def idle(text: str) -> str:
    return f"idle {text}"


def editing(text: str) -> str:
    """Shown in a text field that is first responder, which has keyboard focus."""
    return f"editing {text}"


def run(command: list[str], seconds: int = COMMAND_SECONDS) -> str:
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=seconds)
    except subprocess.TimeoutExpired:
        raise CheckFailed(f"timed out after {seconds}s: {' '.join(command)}") from None
    if result.returncode != 0:
        raise CheckFailed(
            f"exit {result.returncode}: {' '.join(command)}\n{result.stdout}{result.stderr}"
        )
    return result.stdout


class Simulator:
    """A fresh iPad simulator, deleted on exit."""

    def __init__(self, minimum_os: str):
        runtime, device_type = self.ipad_on_newest_runtime(minimum_os)
        self.udid = run([*SIMCTL, "create", f"rc-keyboard-check-{os.getpid()}", device_type,
                         runtime]).strip()

    @staticmethod
    def ipad_on_newest_runtime(minimum_os: str) -> tuple[str, str]:
        """The newest iOS runtime at or above `minimum_os` that runs an iPad, and its largest
        iPad Pro (any iPad when it has none)."""

        def version(runtime: dict) -> tuple[int, ...]:
            return tuple(int(part) for part in runtime["version"].split("."))

        minimum = tuple(int(part) for part in minimum_os.split("."))
        listing = json.loads(run([*SIMCTL, "list", "runtimes", "available", "--json"]))
        candidates = [
            (runtime, [t for t in runtime.get("supportedDeviceTypes", [])
                       if t.get("productFamily") == "iPad"])
            for runtime in listing["runtimes"]
            if runtime.get("platform") == "iOS" and version(runtime) >= minimum
        ]
        candidates = [(runtime, ipads) for runtime, ipads in candidates if ipads]
        if not candidates:
            raise CheckFailed(f"no available iOS {minimum_os}+ runtime runs an iPad simulator")
        runtime, ipads = max(candidates, key=lambda candidate: version(candidate[0]))
        largest = [ipad for ipad in ipads if re.match(r"iPad Pro 13", ipad["name"])]
        chosen = (largest or ipads)[-1]
        return runtime["identifier"], chosen["identifier"]

    def boot(self) -> None:
        run([*SIMCTL, "boot", self.udid], seconds=BOOT_SECONDS)
        # The shared boot wait: its deadline and erase-and-retry live in simulator-boot.sh.
        run(["bash", "-c", '. "$1/scripts/simulator-boot.sh" && rc_await_boot "$2"',
             "rc_await_boot", str(REPO), self.udid], seconds=AWAIT_BOOT_SECONDS)

    def delete(self) -> None:
        for command in ([*SIMCTL, "shutdown", self.udid], [*SIMCTL, "delete", self.udid]):
            subprocess.run(command, capture_output=True, timeout=COMMAND_SECONDS)
        # idb starts a companion per simulator; it would outlive the deleted device.
        subprocess.run(["pkill", "-f", f"idb_companion.*{self.udid}"], capture_output=True)


def bundle_info(bundle: pathlib.Path) -> dict:
    return plistlib.loads((bundle / "Info.plist").read_bytes())


class App:
    def __init__(self, simulator: Simulator, bundle: pathlib.Path):
        self.simulator = simulator
        info = bundle_info(bundle)
        self.bundle_id = info["CFBundleIdentifier"]
        self.executable = info["CFBundleExecutable"]
        run([*SIMCTL, "install", simulator.udid, str(bundle)], seconds=INSTALL_SECONDS)
        output = run([*SIMCTL, "launch", simulator.udid, self.bundle_id, LAUNCH_ARGUMENT],
                     seconds=LAUNCH_SECONDS)
        match = re.search(r":\s*(\d+)\s*$", output)
        if not match:
            raise CheckFailed(f"simctl launch printed no pid: {output!r}")
        self.pid = int(match.group(1))

    def is_running(self) -> bool:
        # A simulator app is a host process.
        try:
            os.kill(self.pid, 0)
        except ProcessLookupError:
            return False
        except PermissionError:
            return True
        return True

    def crash_reason(self) -> str:
        """The app's last log lines, where UIKit logs an uncaught exception before it aborts."""
        predicate = (f'process == "{self.executable}" AND (messageType == fault'
                     ' OR messageType == error OR eventMessage CONTAINS "exception")')
        try:
            lines = run([*SIMCTL, "spawn", self.simulator.udid, "log", "show", "--last", "5m",
                         "--style", "compact", "--predicate", predicate]).splitlines()
        except CheckFailed as unavailable:
            return f"its log could not be read: {unavailable}"
        return "app log (last lines):\n" + "\n".join(lines[-CRASH_LOG_LINES:])


class Keyboard:
    """HID input and the accessibility tree through idb."""

    def __init__(self, udid: str):
        self.udid = udid

    def idb(self, *arguments: str) -> str:
        return run(["idb", *arguments, "--udid", self.udid])

    def connect_hardware_keyboard(self) -> None:
        """A simulator with no window on screen has none, so UIKit shows the software keyboard
        and Tab moves nothing."""
        self.idb("set", "hardware-keyboard", "enable")

    def key(self, code: int, shift: bool = False) -> None:
        self.idb("ui", "key", *(["--shift"] if shift else []), str(code))

    def type(self, text: str) -> None:
        self.idb("ui", "text", text)

    def elements(self) -> list[dict]:
        return json.loads(self.idb("ui", "describe-all"))

    def tap(self, identifier: str, prefix: bool = False) -> None:
        element = find(self.elements(), identifier, prefix)
        if element is None:
            raise CheckFailed(f"no element {identifier} to tap")
        frame = element["frame"]
        self.idb("ui", "tap", str(round(frame["x"] + frame["width"] / 2)),
                 str(round(frame["y"] + frame["height"] / 2)))


def find(elements: list[dict], identifier: str, prefix: bool = False) -> dict | None:
    for element in elements:
        unique_id = element.get("AXUniqueId") or ""
        if unique_id == identifier or (prefix and unique_id.startswith(identifier)):
            return element
    return None


def text_of(element: dict | None) -> str | None:
    if element is None:
        return None
    return element.get("AXValue") or element.get("AXLabel") or ""


def field_state(element: dict | None) -> str | None:
    """A text field's text, and whether it is first responder (the IsEditing trait)."""
    if element is None:
        return None
    text = text_of(element) or ""
    return editing(text) if "IsEditing" in (element.get("traits") or []) else idle(text)


def input_state(elements: list[dict], input_id: int, label_id: int) -> str | None:
    editor = find(elements, f"{EDITOR_PREFIX}{input_id}")
    if editor is not None:
        state = field_state(editor)
        # An open editor that lost first responder is a bug of its own, not an idle input.
        return state if state.startswith("editing") else f"open but not editing {text_of(editor)}"
    label = find(elements, f"{LABEL_PREFIX}{label_id}-", prefix=True)
    return None if label is None else idle(text_of(label) or "")


def read_screen(keyboard: Keyboard) -> Screen:
    elements = keyboard.elements()
    return Screen(
        field_a=field_state(find(elements, FIELD_A)),
        first_input=input_state(elements, FIRST_INPUT, FIRST_LABEL),
        mirror=text_of(find(elements, f"{LABEL_PREFIX}{MIRROR}-", prefix=True)),
        second_input=input_state(elements, SECOND_INPUT, SECOND_LABEL),
        field_b=field_state(find(elements, FIELD_B)),
    )


def await_screen(app: App, keyboard: Keyboard, expected: Screen, seconds: float) -> Screen:
    deadline = time.monotonic() + seconds
    while True:
        if not app.is_running():
            raise CheckFailed(f"the app died (pid {app.pid})\n{app.crash_reason()}")
        try:
            seen = read_screen(keyboard)
            mismatch = "; ".join(expected.differences(seen))
        except CheckFailed as unreadable:
            # The accessibility service answers only once the app is frontmost.
            seen, mismatch = None, f"the screen could not be read: {unreadable}"
        if seen == expected:
            return seen
        if time.monotonic() >= deadline:
            raise CheckFailed(f"after {seconds}s: {mismatch}")
        time.sleep(POLL_INTERVAL_SECONDS)


class Journey:
    """Builds the steps and the screen each must reach. Exactly one field has keyboard focus (is
    first responder) after each step, or none, and typing appends to the focused field."""

    def __init__(self):
        self.texts = dict(STARTING_TEXT)
        self.focus: str | None = None
        self.steps: list[tuple[str, Callable[[], object], Screen]] = []

    def step(self, name: str, action: Callable[[], object], focus: str | None) -> None:
        self.focus = focus
        self.steps.append((name, action, self.screen()))

    def type(self, probe: str, keyboard: Keyboard) -> None:
        """Types `probe`, which must land in the focused field."""
        self.texts[self.focus] += probe
        self.steps.append((f"type {probe} into {self.focus}", lambda: keyboard.type(probe),
                           self.screen()))

    def screen(self) -> Screen:
        def shown(field: str) -> str:
            return (editing if field == self.focus else idle)(self.texts[field])

        return Screen(field_a=shown(STOP_A), first_input=shown(STOP_1),
                      mirror=self.texts[STOP_1], second_input=shown(STOP_2),
                      field_b=shown(STOP_B))


def journey(keyboard: Keyboard) -> list[tuple[str, Callable[[], object], Screen]]:
    """Tab and Shift-Tab through field A, input 1, input 2 and field B, with Return, Escape, a
    tap and a typed probe after each move, so each step also proves where focus went."""
    route = Journey()

    def tab() -> None:
        keyboard.key(TAB)

    def shift_tab() -> None:
        keyboard.key(TAB, shift=True)

    def connect_and_tap_field_a() -> None:
        keyboard.connect_hardware_keyboard()
        keyboard.tap(FIELD_A)

    route.step("the app starts with no focus", lambda: None, focus=None)
    route.step("connect the hardware keyboard and tap field A", connect_and_tap_field_a,
               focus=STOP_A)
    route.step("Tab from field A opens input 1", tab, focus=STOP_1)
    route.type("X", keyboard)
    route.step("Tab from input 1 opens input 2", tab, focus=STOP_2)
    route.step("Tab from input 2 reaches field B", tab, focus=STOP_B)
    route.type("B", keyboard)
    route.step("Shift-Tab from field B opens input 2", shift_tab, focus=STOP_2)
    route.step("Shift-Tab from input 2 opens input 1", shift_tab, focus=STOP_1)
    route.step("Shift-Tab from input 1 reaches field A", shift_tab, focus=STOP_A)
    route.type("A", keyboard)
    route.step("Tab from field A opens input 1 again", tab, focus=STOP_1)
    route.step("Return closes input 1 and leaves no focus", lambda: keyboard.key(RETURN),
               focus=None)
    route.step("Tab after Return starts again at field A", tab, focus=STOP_A)
    route.step("Tab from field A opens input 1 once more", tab, focus=STOP_1)
    route.step("Escape keeps input 1 open", lambda: keyboard.key(ESCAPE), focus=STOP_1)
    route.type("E", keyboard)
    route.step("Tab from input 1 opens input 2 again", tab, focus=STOP_2)
    route.type("S", keyboard)
    route.step("tap input 1's label: input 2 closes and input 1 opens",
               lambda: keyboard.tap(f"{LABEL_PREFIX}{FIRST_LABEL}-", prefix=True),
               focus=STOP_1)
    route.step("Tab from the tapped-open input 1 opens input 2", tab, focus=STOP_2)
    route.type("T", keyboard)
    return route.steps


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--app", type=pathlib.Path, default=DEFAULT_APP)
    arguments = parser.parse_args()
    if not arguments.app.is_dir():
        print(f"expected the packaged simulator app at: {arguments.app}\n"
              "run scripts/package-apple-player.sh first", file=sys.stderr)
        return 2
    for tool, install in (("idb", "pip install fb-idb"),
                          ("idb_companion", "brew install facebook/fb/idb-companion")):
        if shutil.which(tool) is None:
            print(f"{tool} is not installed: {install}", file=sys.stderr)
            return 2

    minimum_os = bundle_info(arguments.app)["MinimumOSVersion"]
    simulator = None
    log: list[str] = []

    def report(line: str) -> None:
        log.append(line)
        print(line, flush=True)

    current = "create and boot a simulator, then launch the app"
    try:
        simulator = Simulator(minimum_os)
        report(f"simulator {simulator.udid}")
        simulator.boot()
        keyboard = Keyboard(simulator.udid)
        app = App(simulator, arguments.app)
        for index, (name, action, expected) in enumerate(journey(keyboard), start=1):
            current = f"{index} {name}"
            started = time.monotonic()
            action()
            await_screen(app, keyboard, expected,
                         LAUNCH_SECONDS if index == 1 else STEP_SECONDS)
            report(f"ok   {index:2} {name} ({time.monotonic() - started:.1f}s)")
    except CheckFailed as failure:
        print(f"FAIL {current}: {failure}", file=sys.stderr)
        print("step log:\n" + "\n".join(log), file=sys.stderr)
        return 1
    finally:
        if simulator is not None:
            simulator.delete()
    print("native UIKit text input keyboard journey: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
