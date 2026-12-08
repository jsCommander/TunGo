#!/usr/bin/env python3
"""Build the Go/GDExtension library and macOS worker, without exporting an app."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
from uuid import uuid4

UI = Path(__file__).resolve().parents[2]
ROOT = UI.parent


def run(command: list[str], *, cwd: Path, env: dict[str, str] | None = None) -> None:
    subprocess.run(command, cwd=cwd, env=env, check=True)


def build(go: str, godot: str, universal: bool = False) -> tuple[Path, Path | None]:
    system = platform.system()
    goos = {"Darwin": "darwin", "Linux": "linux", "Windows": "windows"}[system]
    arch = {"arm64": "arm64", "aarch64": "arm64", "x86_64": "amd64", "AMD64": "amd64"}[platform.machine()]
    if universal and system != "Darwin":
        raise RuntimeError("Universal builds are macOS-only")
    work = UI / "temp" / f"native-build-{uuid4().hex[:10]}"
    work.mkdir(parents=True)
    (UI / "temp/.gdignore").touch()
    # Validate storage against the selected engine, rather than assuming a C++
    # layout or depending on a second set of handwritten Godot declarations.
    run([godot, "--headless", "--dump-extension-api", "--", "--test-profile"], cwd=work)
    api = json.loads((work / "extension_api.json").read_text())
    sizes = next(e["sizes"] for e in api["builtin_class_sizes"] if e["build_configuration"] == "float_64")
    actual = {e["name"]: e["size"] for e in sizes}
    for name, expected in {"Variant": 24, "String": 8, "StringName": 8}.items():
        if actual[name] != expected:
            raise RuntimeError(f"Unsupported Godot ABI: {name} is {actual[name]} bytes, expected {expected}")
    output = UI / "native/bin"
    output.mkdir(parents=True, exist_ok=True)
    cpu = "x86_64" if arch == "amd64" else "arm64"
    filename = {"Darwin": "libtungo.macos.dylib", "Linux": f"libtungo.linux.{cpu}.so", "Windows": f"tungo.windows.{cpu}.dll"}[system]
    core_filename = filename.replace("libtungo.", "libtungo_core.").replace("tungo.windows", "tungo_core.windows")
    libraries, cores, workers = [], [], []
    for target in (("arm64", "amd64") if universal else (arch,)):
        env = dict(os.environ, GOOS=goos, GOARCH=target, CGO_ENABLED="1")
        if system == "Darwin":
            clang_arch = "x86_64" if target == "amd64" else "arm64"
            for flag in ("CGO_CFLAGS", "CGO_LDFLAGS"):
                env[flag] = f"{env.get(flag, '')} -arch {clang_arch} -mmacosx-version-min=13.0"
        library = work / f"{target}-{filename}"
        target_directory = work / target
        target_directory.mkdir()
        core = target_directory / core_filename
        run([go, "build", "-trimpath", "-buildmode=c-shared", "-o", str(core), "./cmd/native-library"], cwd=ROOT / "src", env=env)
        compiler = os.environ.get("CC", "clang" if system == "Darwin" else "cc")
        flags = ["-std=c11", "-Wall", "-Wextra", "-Werror", "-shared", "-fPIC"]
        if system == "Darwin":
            run(["/usr/bin/install_name_tool", "-id", f"@rpath/{core_filename}", str(core)], cwd=ROOT)
            flags += ["-arch", clang_arch, "-mmacosx-version-min=13.0", "-Wl,-rpath,@loader_path"]
        elif system == "Linux":
            flags += ["-Wl,-rpath,$ORIGIN"]
        core_link = [str(core)] if system == "Darwin" else ["-L", str(target_directory), f"-l:{core_filename}"]
        system_libraries = ["-ldl"] if system == "Linux" else []
        run([compiler, *flags, "-I", str(UI / "native/vendor/godot"), "-I", str(ROOT / "src/cmd/native-library"),
             str(UI / "native/tungo_extension.c"), *core_link, *system_libraries, "-o", str(library)], cwd=ROOT)
        libraries.append(library)
        cores.append(core)
        if system == "Darwin":
            worker = work / f"tungo-worker-{target}"
            run([go, "build", "-trimpath", "-o", str(worker), "./cmd/desktop-worker"], cwd=ROOT / "src", env=dict(env, CGO_ENABLED="0"))
            workers.append(worker)
    destination = output / filename
    worker_destination = UI / "temp/bin/tungo-worker" if workers else None
    for inputs, target in ((libraries, destination), (cores, output / core_filename), (workers, worker_destination)):
        if target is None:
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        if len(inputs) > 1:
            run(["/usr/bin/lipo", "-create", *(str(p) for p in inputs), "-output", str(target)], cwd=ROOT)
        else:
            shutil.copy2(inputs[0], target)
        if system == "Darwin":
            run(["/usr/bin/codesign", "--force", "--sign", "-", str(target)], cwd=ROOT)
    print(f"Native library: {destination}")
    if worker_destination:
        print(f"Network worker: {worker_destination}")
    return destination, worker_destination


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--go", default=shutil.which("go") or "go")
    parser.add_argument("--godot", default=shutil.which("godot") or "godot")
    parser.add_argument("--universal", action="store_true")
    args = parser.parse_args()
    build(args.go, args.godot, args.universal)
