#!/usr/bin/env python3
"""Drives document text inputs with a hardware keyboard on a fresh iPad simulator.

Package tests cannot build a UIKit focus update, and XCUITest detaches the hardware keyboard after
each key, so this sends HID keys through idb instead: Tab, Shift-Tab, Return, Escape and typing
across two platform fields and the two inputs of the sample app's keyboard check screen. Each step
waits for its expected screen under a deadline and the app must stay alive throughout; a mismatch
or a crash exits 1 with the step log (and the crash reason when the app died). Each step's line is
printed as it passes; SIGTERM or SIGINT (a CI step's timeout) also ends with the FAIL line.

Needs the packaged simulator app (scripts/package-apple-player.sh), `idb` (pip install
fb-idb==1.5.7, as CI) and `idb_companion` (brew install facebook/fb/idb-companion). The simulator
is created for this run and deleted afterwards.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import json
import os
import pathlib
import plistlib
import re
import shutil
import signal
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
IDLE_INPUT_PREFIX = "rc-native-idle-text-input-"
# The idb describe-all keys of an element's accessibility value and label.
AX_VALUE = "AXValue"
AX_LABEL = "AXLabel"
LABEL_PREFIX = "rc-native-text-"
# Component ids of TextInputTestDocument.twoInputs(), which the screen plays.
FIRST_INPUT, MIRROR, SECOND_INPUT = 3, 5, 11
# The four keyboard stops in Tab order, and the text each starts with: the check screen's platform
# fields and the document's strings.
STOP_A, STOP_1, STOP_2, STOP_B = "platform field A", "input 1", "input 2", "platform field B"
STARTING_TEXT = {STOP_A: "field A", STOP_1: "initial", STOP_2: "second", STOP_B: "field B"}
# The check screen's label naming the view UIKit's focus system last focused, and what it names
# for each stop. Keyboard focus, not only first responder, decides where Tab goes.
FOCUSED_ITEM = "keyboard-check-focused-item"
NO_FOCUSED_ITEM = "none"
FOCUSED_ITEM_AT = {STOP_A: FIELD_A, STOP_1: f"{EDITOR_PREFIX}{FIRST_INPUT}",
                   STOP_2: f"{EDITOR_PREFIX}{SECOND_INPUT}", STOP_B: FIELD_B}

SIMCTL = ["xcrun", "simctl"]
# idb's per-simulator companion process, which the check needs installed.
IDB_COMPANION = "idb_companion"

# Deadlines. Each step's measured time is printed as it passes, to size these from CI logs.
LAUNCH_SECONDS = 180
INSTALL_SECONDS = 300
BOOT_SECONDS = 300
STEP_SECONDS = 30
COMMAND_SECONDS = 60
POLL_INTERVAL_SECONDS = 0.2
CRASH_LOG_LINES = 15


# Shown for a field the screen lacks: the app shows another screen, or the ids above drifted from
# TextInputTestDocument.twoInputs().
MISSING = "no element with that accessibility identifier"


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
    focused_item: str | None

    def differences(self, other: Screen) -> list[str]:
        pairs = ((field.name, getattr(self, field.name), getattr(other, field.name))
                 for field in dataclasses.fields(self))
        return [f"{name}: expected {wanted!r}, saw {MISSING if seen is None else seen!r}"
                for name, wanted, seen in pairs if wanted != seen]


def idle(text: str) -> str:
    return f"idle {text}"


def editing(text: str) -> str:
    """Shown in a text field that is first responder, which has keyboard focus."""
    return f"editing {text}"


def run(command: list[str], seconds: int | None = COMMAND_SECONDS) -> str:
    """`command`'s output; a non-zero exit or a missed deadline raises. The command runs in a
    process group of its own, so a timeout also stops what it started (simctl under bash)."""
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                               start_new_session=True)
    try:
        stdout, stderr = process.communicate(timeout=seconds)
    except BaseException as interruption:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        if isinstance(interruption, subprocess.TimeoutExpired):
            raise CheckFailed(f"timed out after {seconds}s: {' '.join(command)}") from None
        raise
    if process.returncode != 0:
        raise CheckFailed(f"exit {process.returncode}: {' '.join(command)}\n{stdout}{stderr}")
    return stdout


class Stopped(Exception):
    """SIGTERM or SIGINT, which is how a CI step's timeout ends the check."""


def stop(signal_number: int, frame: object) -> None:
    raise Stopped(f"stopped by signal {signal.Signals(signal_number).name}")


class Simulator:
    """A fresh iPad simulator for this run."""

    # Unique to this run, so cleanup finds the device even when `create` timed out.
    name = f"rc-keyboard-check-{os.getpid()}"

    def __init__(self, minimum_os: str):
        runtime, device_type = self.ipad_on_newest_runtime(minimum_os)
        self.udid = run([*SIMCTL, "create", self.name, device_type, runtime]).strip()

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
        # The shared boot wait owns its deadlines and erase-and-retry (simulator-boot.sh).
        run(["bash", "-c", '. "$1/scripts/simulator-boot.sh" && rc_await_boot "$2"',
             "rc_await_boot", str(REPO), self.udid], seconds=None)

    @classmethod
    def delete_all(cls) -> list[str]:
        """Shuts down and deletes every device this run created; returns what could not be."""
        problems = []
        try:
            listing = json.loads(run([*SIMCTL, "list", "devices", "--json"]))
        except (CheckFailed, json.JSONDecodeError) as unreadable:
            return [f"could not list simulators to delete {cls.name}: {unreadable}"]
        created = [device for devices in listing["devices"].values() for device in devices
                   if device["name"] == cls.name]
        for device in created:
            udid = device["udid"]
            commands = [[*SIMCTL, "delete", udid]]
            if device["state"] != "Shutdown":
                commands.insert(0, [*SIMCTL, "shutdown", udid])
            for command in commands:
                try:
                    run(command)
                except CheckFailed as failure:
                    problems.append(str(failure))
            # idb starts a companion per simulator; it would outlive the deleted device.
            subprocess.run(["pkill", "-f", f"{IDB_COMPANION}.*{udid}"], capture_output=True)
        return problems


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

    def idb(self, *arguments: str, seconds: float = COMMAND_SECONDS) -> str:
        return run(["idb", *arguments, "--udid", self.udid], seconds=seconds)

    def connect_hardware_keyboard(self) -> None:
        """A simulator with no window on screen has none, so UIKit shows the software keyboard
        and Tab moves nothing."""
        self.idb("set", "hardware-keyboard", "enable")

    def key(self, code: int, shift: bool = False) -> None:
        self.idb("ui", "key", *(["--shift"] if shift else []), str(code))

    def type_text(self, text: str) -> None:
        self.idb("ui", "text", text)

    def elements(self, seconds: float = COMMAND_SECONDS) -> list[dict]:
        output = self.idb("ui", "describe-all", seconds=seconds)
        try:
            return json.loads(output)
        except json.JSONDecodeError:
            raise CheckFailed(f"idb ui describe-all printed no JSON: {output[:500]!r}") from None

    def tap(self, identifier: str, prefix: bool = False) -> None:
        element = find(self.elements(), identifier, prefix)
        if element is None:
            raise CheckFailed(f"no element {identifier} to tap")
        frame = element.get("frame")
        if not frame:
            raise CheckFailed(f"element {identifier} has no frame to tap: {element}")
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
    return element.get(AX_VALUE) or element.get(AX_LABEL) or ""


def field_state(element: dict | None) -> str | None:
    """A text field's text, and whether it is first responder (the IsEditing trait)."""
    if element is None:
        return None
    text = text_of(element) or ""
    return editing(text) if "IsEditing" in (element.get("traits") or []) else idle(text)


def input_state(elements: list[dict], input_id: int) -> str | None:
    editor = find(elements, f"{EDITOR_PREFIX}{input_id}")
    if editor is not None:
        state = field_state(editor)
        # An open editor that lost first responder is a bug of its own, not an idle input.
        return state if state.startswith("editing") else f"open but not editing {text_of(editor)}"
    element = find(elements, f"{IDLE_INPUT_PREFIX}{input_id}")
    # Its label is the input's semantics, never its text.
    return None if element is None else idle(element.get(AX_VALUE) or "")


def screen_of(elements: list[dict]) -> Screen:
    return Screen(
        field_a=field_state(find(elements, FIELD_A)),
        first_input=input_state(elements, FIRST_INPUT),
        mirror=text_of(find(elements, f"{LABEL_PREFIX}{MIRROR}-", prefix=True)),
        second_input=input_state(elements, SECOND_INPUT),
        field_b=field_state(find(elements, FIELD_B)),
        focused_item=text_of(find(elements, FOCUSED_ITEM)),
    )


def await_screen(app: App, keyboard: Keyboard, expected: Screen, seconds: float) -> Screen:
    deadline = time.monotonic() + seconds
    while True:
        if not app.is_running():
            raise CheckFailed(f"the app died (pid {app.pid})\n{app.crash_reason()}")
        try:
            elements = keyboard.elements(seconds=max(1.0, deadline - time.monotonic()))
            seen = screen_of(elements)
            mismatch = "; ".join(expected.differences(seen)) + "\nscreen: " + "; ".join(
                f"{element.get('type')} {element.get('AXUniqueId')!r} {text_of(element)!r}"
                for element in elements)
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

    def probe(self, probe: str, keyboard: Keyboard) -> None:
        """Types `probe`, which must land in the focused field. It also pins a step before it
        that changes nothing on screen (Escape), whose read may come before the key."""
        self.texts[self.focus] += probe
        self.steps.append((f"type {probe} into {self.focus}", lambda: keyboard.type_text(probe),
                           self.screen()))

    def screen(self) -> Screen:
        def shown(field: str) -> str:
            return (editing if field == self.focus else idle)(self.texts[field])

        return Screen(field_a=shown(STOP_A), first_input=shown(STOP_1),
                      mirror=self.texts[STOP_1], second_input=shown(STOP_2),
                      field_b=shown(STOP_B),
                      focused_item=FOCUSED_ITEM_AT.get(self.focus, NO_FOCUSED_ITEM))


def journey(keyboard: Keyboard) -> list[tuple[str, Callable[[], object], Screen]]:
    """Tab and Shift-Tab through field A, input 1, input 2 and field B, with Return, Escape, a
    tap and a typed probe after each move, so each step also proves where focus went."""
    route = Journey()

    def tab() -> None:
        keyboard.key(TAB)

    def shift_tab() -> None:
        keyboard.key(TAB, shift=True)

    def tap_field_a_and_connect() -> None:
        # The keyboard is attached after the run's first touch, and the focus system then moves
        # to field A, which the step waits for. Attached before it, under load, the focus system
        # never came on (1 run in 9) or Tab moved like a software keyboard's (1 in 7).
        keyboard.tap(FIELD_A)
        keyboard.connect_hardware_keyboard()

    route.step("the app starts with no focus", lambda: None, focus=None)
    route.step("tap field A and connect the hardware keyboard", tap_field_a_and_connect,
               focus=STOP_A)
    route.step("Tab from field A opens input 1", tab, focus=STOP_1)
    route.probe("X", keyboard)
    route.step("Tab from input 1 opens input 2", tab, focus=STOP_2)
    route.step("Tab from input 2 reaches field B", tab, focus=STOP_B)
    route.probe("B", keyboard)
    route.step("Shift-Tab from field B opens input 2", shift_tab, focus=STOP_2)
    route.step("Shift-Tab from input 2 opens input 1", shift_tab, focus=STOP_1)
    route.step("Shift-Tab from input 1 reaches field A", shift_tab, focus=STOP_A)
    route.probe("A", keyboard)
    route.step("Tab from field A opens input 1 again", tab, focus=STOP_1)
    route.step("Return closes input 1 and leaves no focus", lambda: keyboard.key(RETURN),
               focus=None)
    route.step("Tab after Return starts again at field A", tab, focus=STOP_A)
    route.step("Tab from field A opens input 1 once more", tab, focus=STOP_1)
    route.step("Escape keeps input 1 open", lambda: keyboard.key(ESCAPE), focus=STOP_1)
    route.probe("E", keyboard)
    route.step("Tab from input 1 opens input 2 again", tab, focus=STOP_2)
    route.probe("S", keyboard)
    route.step("tap input 1: input 2 closes and input 1 opens",
               lambda: keyboard.tap(f"{IDLE_INPUT_PREFIX}{FIRST_INPUT}"), focus=STOP_1)
    route.step("Tab from the tapped-open input 1 opens input 2", tab, focus=STOP_2)
    route.probe("T", keyboard)
    return route.steps


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--app", type=pathlib.Path, default=DEFAULT_APP)
    arguments = parser.parse_args()
    if not arguments.app.is_dir():
        print(f"expected the packaged simulator app at: {arguments.app}\n"
              "run scripts/package-apple-player.sh first", file=sys.stderr)
        return 2
    for tool, install in (("idb", "pip install fb-idb==1.5.7"),
                          (IDB_COMPANION, "brew install facebook/fb/idb-companion")):
        if shutil.which(tool) is None:
            print(f"{tool} is not installed: {install}", file=sys.stderr)
            return 2

    log: list[str] = []

    def report(line: str) -> None:
        log.append(line)
        print(line, flush=True)

    current = "create and boot a simulator, then launch the app"
    for stopping in (signal.SIGTERM, signal.SIGINT):
        signal.signal(stopping, stop)
    try:
        simulator = Simulator(bundle_info(arguments.app)["MinimumOSVersion"])
        report(f"simulator {simulator.udid}")
        simulator.boot()
        keyboard = Keyboard(simulator.udid)
        app = App(simulator, arguments.app)
        steps = journey(keyboard)
        for index, (name, action, expected) in enumerate(steps, start=1):
            current = f"{index} {name}"
            started = time.monotonic()
            action()
            await_screen(app, keyboard, expected,
                         LAUNCH_SECONDS if index == 1 else STEP_SECONDS)
            report(f"ok   {index:2} {name} ({time.monotonic() - started:.1f}s)")
        # Another read waits for the app's main thread again, which by then has run the work
        # the last key deferred to a later turn, such as removing a closed field.
        current = "the app outlives the last step"
        await_screen(app, keyboard, steps[-1][2], STEP_SECONDS)
    except Exception as failure:
        # An unexpected error (unreadable simctl output, a missing tool) shows its type too.
        reason = failure if isinstance(failure, (CheckFailed, Stopped)) else repr(failure)
        print(f"FAIL {current}: {reason}", file=sys.stderr)
        print("step log:\n" + "\n".join(log), file=sys.stderr)
        return 1
    finally:
        # A CI timeout sends SIGINT and then SIGTERM; the second must not cut the cleanup short.
        for stopping in (signal.SIGTERM, signal.SIGINT):
            signal.signal(stopping, signal.SIG_IGN)
        for problem in Simulator.delete_all():
            print(f"cleanup: {problem}", file=sys.stderr)
    print("native UIKit text input keyboard journey: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
