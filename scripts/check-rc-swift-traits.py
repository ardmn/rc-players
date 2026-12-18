#!/usr/bin/env python3
"""Exercise both RemoteState configurations from a separate SwiftPM consumer."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile


STATE_VIEW = """
struct ToggleRow: RemoteView {
  @RemoteState private var isOn = false

  var body: some RemoteView {
    RemoteVStack {
      RemoteToggle("Wi-Fi", isOn: $isOn)
      RemoteIf(isOn) { RemoteText("Connected") }
    }
  }
}

let row = ToggleRow()
"""

BINDING_VIEW = """
struct ToggleRow: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView {
    RemoteVStack {
      RemoteToggle("Wi-Fi", isOn: $isOn)
      RemoteIf(isOn) { RemoteText("Connected") }
    }
  }
}

let row = ToggleRow(isOn: RemoteBinding(RemoteVariable("wifi", default: false)))
"""

PLAYBACK = """
func shownNodes(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  if node.visibility == NativeSwiftVisibility.gone { return [] }
  return [node] + node.children.flatMap(shownNodes)
}

let document = RemoteDocument(width: 320, height: 100) { row }
let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
let before = shownNodes(try session.snapshot().root)
precondition(!before.contains { $0.text?.value == "Connected" })
guard let toggle = before.first(where: { $0.isClickable }) else {
  fatalError("Missing toggle")
}
_ = try session.click(componentID: toggle.componentID, timeSeconds: 0)
let after = shownNodes(try session.snapshot().root)
precondition(after.contains { $0.text?.value == "Connected" })
"""

DIAGNOSTIC = "Enable the 'RemoteState' package trait to use @RemoteState."


def manifest(dependency: Path, *, opt_out: bool) -> str:
    path = json.dumps(str(dependency), ensure_ascii=False)
    identity = json.dumps(dependency.name.lower(), ensure_ascii=False)
    traits = ", traits: []" if opt_out else ""
    return f"""// swift-tools-version: 6.1
import PackageDescription

let package = Package(
  name: "TraitsProbe",
  platforms: [.macOS(.v12)],
  dependencies: [.package(path: {path}{traits})],
  targets: [
    .executableTarget(name: "TraitsProbe", dependencies: [
      .product(name: "RcCreation", package: {identity}),
      .product(name: "RcCreationAppleUI", package: {identity}),
      .product(name: "RcNativePlayerCore", package: {identity}),
    ]),
  ]
)
"""


def swift(command: str, package: Path, *arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["swift", command, "--package-path", str(package), "--jobs", "4", *arguments],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        check=False,
    )


def require_success(result: subprocess.CompletedProcess[str]) -> None:
    if result.returncode != 0:
        raise SystemExit(result.stdout)


def runtime_objects(package: Path) -> list[Path]:
    return [
        object_file
        for object_file in (package / ".build").rglob("RcSwiftRuntime*.o")
        if object_file.name in {"RcSwiftRuntime.o", "RcSwiftRuntime.c.o"}
    ]


def check_consumer(package: Path, dependency: Path, *, opt_out: bool) -> None:
    source = package / "Sources" / "TraitsProbe" / "main.swift"
    source.parent.mkdir(parents=True)
    (package / "Package.swift").write_text(manifest(dependency, opt_out=opt_out))
    imports = (
        "import RcCreation\nimport RcCreationAppleUI\n"
        "@_spi(RemoteComposeController) import RcNativePlayerCore\n"
    )
    source.write_text(imports + (BINDING_VIEW if opt_out else STATE_VIEW) + PLAYBACK)
    require_success(swift("run", package, "TraitsProbe"))

    if opt_out:
        if runtime_objects(package):
            raise SystemExit("An opted-out RcCreation consumer compiled RcSwiftRuntime")
        source.write_text(imports + STATE_VIEW + PLAYBACK)
        rejected = swift("build", package)
        errors = [line for line in rejected.stdout.splitlines() if "error:" in line]
        if rejected.returncode == 0 or not any(DIAGNOSTIC in line for line in errors):
            raise SystemExit(f"Expected the RemoteState opt-out diagnostic:\n{rejected.stdout}")
        print("Opt-out: named binding toggled, RcSwiftRuntime absent, @RemoteState diagnosed")
    else:
        if not runtime_objects(package):
            raise SystemExit("The default-trait fixture did not build RcSwiftRuntime")
        print("Default: view-owned state toggled with RcSwiftRuntime")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dependency", type=Path, help="path to an rc-swift package or checkout")
    dependency = parser.parse_args().dependency.resolve()
    with tempfile.TemporaryDirectory(prefix="rc-state-traits-") as temporary:
        clients = Path(temporary)
        check_consumer(clients / "default", dependency, opt_out=False)
        check_consumer(clients / "opt-out", dependency, opt_out=True)


if __name__ == "__main__":
    main()
