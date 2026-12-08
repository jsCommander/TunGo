#!/usr/bin/env python3
"""Build a self-contained universal macOS TunGo app, DMG and matching source archive."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tarfile
from uuid import uuid4

from build_ipc import build as build_ipc

UI = Path(__file__).resolve().parents[2]
ROOT = UI.parent


def run(arguments: list[str], *, env: dict[str, str] | None = None, cwd: Path = ROOT, check_engine_logs: bool = False) -> str:
    result = subprocess.run(arguments, cwd=cwd, env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, check=False)
    print(result.stdout, end="", flush=True)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {arguments[0]}")
    if check_engine_logs and re.search(r"(?im)^\s*(?:SCRIPT )?(?:ERROR|WARNING):|Leaked instance|Resource still in use", result.stdout):
        raise RuntimeError("Godot produced diagnostics; inspect the build log")
    return result.stdout


def create_dmg(app: Path, destination: Path, staging: Path) -> None:
    """Package a bundle with an Applications shortcut in a verified read-only image."""
    if destination.exists() or destination.is_symlink():
        raise RuntimeError(f"DMG already exists; choose a fresh output: {destination}")
    if destination.suffix != ".dmg":
        raise RuntimeError("The macOS disk image output must end in .dmg")
    if app.suffix != ".app" or not (app / "Contents/Info.plist").is_file():
        raise RuntimeError(f"Missing macOS application bundle: {app}")
    staging.mkdir()
    shutil.copytree(app, staging / app.name, symlinks=True)
    (staging / "Applications").symlink_to("/Applications", target_is_directory=True)
    run(["/usr/bin/hdiutil", "create", "-volname", "TunGo", "-srcfolder", str(staging),
         "-fs", "HFS+", "-format", "UDZO", str(destination)])
    run(["/usr/bin/hdiutil", "verify", str(destination)])


def main() -> None:
    if os.uname().sysname != "Darwin":
        raise RuntimeError("Build and sign this bundle on macOS")
    version = re.search(r'^config/version="([^"]+)"', (UI / "project.godot").read_text(), re.M)[1]
    output = Path(OPTIONS.output).resolve() if OPTIONS.output else ROOT / "releases" / f"macos-{version}"
    if output.exists():
        raise RuntimeError(f"Output already exists; choose a fresh --output directory: {output}")
    work = UI / "temp" / f"macos-build-{uuid4().hex[:10]}"
    work.mkdir(parents=True)
    (UI / "temp/.gdignore").touch()
    app = work / "TunGo.app"
    _library, backend, worker = build_ipc(OPTIONS.go,godot=OPTIONS.godot)
    run([OPTIONS.godot, "--headless", "--path", str(UI), "--editor", "--import", "--quit", "--", "--test-profile"], check_engine_logs=True)
    run([OPTIONS.godot, "--headless", "--path", str(UI), "--export-release", "macOS", str(app), "--", "--test-profile"], check_engine_logs=True)
    helper = app / "Contents/MacOS/tungo-worker"
    shutil.copy2(worker, helper)
    helper.chmod(0o755)
    backend_helper=app/"Contents/MacOS/tungo-backend"
    shutil.copy2(backend,backend_helper)
    backend_helper.chmod(0o755)
    resources = app / "Contents/Resources"
    shutil.copy2(ROOT / "LICENSE", resources / "LICENSE")
    notices = resources / "ThirdPartyNotices.txt"
    run([OPTIONS.godot, "--headless", "--path", str(UI), "--script", "res://scripts/build/write_notices.gd", "--", "--test-profile", str(notices)], check_engine_logs=True)
    module_output = subprocess.check_output([OPTIONS.go, "list", "-deps", "-json", "./cmd/ui-backend", "./cmd/desktop-worker"], cwd=ROOT / "src", text=True)
    decoder = json.JSONDecoder()
    modules: dict[str, Path] = {}
    while module_output.strip():
        entry, position = decoder.raw_decode(module_output.lstrip())
        module_output = module_output.lstrip()[position:]
        module = entry.get("Module", {})
        if module.get("Dir") and not module.get("Main"):
            modules[module["Path"]] = Path(module["Dir"])
    with notices.open("a") as stream:
        stream.write("\n" + (UI / "resources/licenses/fonts.txt").read_text())
        stream.write("\n" + (UI / "resources/licenses/audio.txt").read_text())
        stream.write("\n" + (UI / "resources/licenses/godot_bridge.txt").read_text())
        stream.write("\nCMP MessagePack library\n"+(UI/"native/vendor/cmp/LICENSE").read_text())
        goroot = Path(subprocess.check_output([OPTIONS.go, "env", "GOROOT"], text=True).strip())
        stream.write("\nGo runtime\n" + (goroot / "LICENSE").read_text())
        for name, directory in sorted(modules.items()):
            for license_file in sorted(directory.iterdir()):
                if license_file.is_file() and license_file.name.upper().startswith(("LICENSE", "COPYING", "NOTICE")):
                    stream.write(f"\n{name} / {license_file.name}\n{license_file.read_text(errors='replace')}\n")
    plist_path = app / "Contents/Info.plist"
    with plist_path.open("rb") as stream:
        plist = plistlib.load(stream)
    plist["LSMinimumSystemVersion"] = "13.0"
    plist["NSHighResolutionCapable"] = True
    plist["NSHumanReadableCopyright"] = "AGPL-3.0-only; source: https://github.com/jsCommander/TunGo"
    with plist_path.open("wb") as stream:
        plistlib.dump(plist, stream)
    # Ad-hoc signing supports local testing. Public Gatekeeper distribution requires
    # a Developer ID identity and Apple notarization; this does not impersonate either.
    identity = OPTIONS.sign or "-"
    run(["/usr/bin/codesign", "--force", "--sign", identity, str(helper)])
    run(["/usr/bin/codesign", "--force", "--sign", identity, str(backend_helper)])
    for native_library in app.rglob("*.dylib"):
        run(["/usr/bin/codesign", "--force", "--sign", identity, str(native_library)])
    run(["/usr/bin/codesign", "--force", "--deep", "--sign", identity, str(app)])
    run(["/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app)])
    executable = app / "Contents/MacOS" / plist["CFBundleExecutable"]
    run([str(executable), "--headless", "--quit-after", "10", "--", "--test-profile"], check_engine_logs=True)
    output.mkdir(parents=True)
    final_app = output / "TunGo.app"
    shutil.copytree(app, final_app, symlinks=True)
    dmg_path = output / f"TunGo-{version}-macos-universal.dmg"
    create_dmg(final_app, dmg_path, work / "dmg")
    source_path = output / f"TunGo-{version}-source.tar.gz"
    files = subprocess.check_output(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=ROOT).decode().split("\0")
    with tarfile.open(source_path, "w:gz") as archive:
        for relative in sorted(set(files)):
            path = ROOT / relative
            if relative and path.is_file():
                archive.add(path, arcname=f"TunGo-{version}/{relative}", recursive=False)
    hashes = [f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n" for path in (dmg_path, source_path)]
    (output / "SHA256SUMS").write_text("".join(hashes))
    print(f"Ready: {final_app}\nDisk image: {dmg_path}\nCorresponding source: {source_path}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or "godot")
    parser.add_argument("--go", default=shutil.which("go") or "go")
    parser.add_argument("--output", help="Fresh directory for app, DMG, sources and checksums")
    parser.add_argument("--sign", help="Optional local signing identity (default: ad-hoc)")
    OPTIONS = parser.parse_args()
    main()
