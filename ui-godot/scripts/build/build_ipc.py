#!/usr/bin/env python3
"""Build the C IPC extension and standalone Go backend/worker for a target."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import platform
import re
import shlex
import shutil
import subprocess
import uuid

UI=Path(__file__).resolve().parents[2]
ROOT=UI.parent

def require_tool(executable: str, name: str) -> str:
    resolved = shutil.which(executable)
    if not resolved:
        raise RuntimeError(f"{name} executable not found: {executable}")
    return os.path.abspath(resolved)


def desktop_compiler(target: str, zig: str | None) -> list[str]:
    if zig:
        triple = "x86_64-linux-gnu.2.31" if target == "linux" else "x86_64-windows-gnu"
        return [require_tool(zig, "Zig"), "cc", "-target", triple]
    if target == "linux" and platform.system() == "Linux" and platform.machine() in ("x86_64", "AMD64"):
        compiler = shlex.split(os.environ.get("CC", "cc"))
        if not compiler:
            raise RuntimeError("CC must name a C compiler")
        compiler[0] = require_tool(compiler[0], "C compiler")
        return compiler
    raise RuntimeError(f"Cross-compiling for {target} x86-64 requires Zig; pass --zig /path/to/zig")


def run_godot(command: list[str], *, cwd: Path) -> None:
    result = subprocess.run(command, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(result.stdout, end="", flush=True)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout)
    if result.returncode or re.search(
        r"^\s*(?:(?:SCRIPT|USER|SHADER)\s+)?(?:WARNING|ERROR):"
        r"|\[(?:WARN|WARNING|ERROR)\]|^\s*(?:Parse|Parser|Compile) Error:"
        r"|Leaked instance|Resource still in use", output, re.M | re.I,
    ):
        raise RuntimeError("Godot failed or produced diagnostics; inspect the build log")


def build(go: str, target: str|None=None, zig: str|None=None, sdk: str|None=None, godot: str|None=None) -> tuple[Path, Path, Path]:
    target=target or {"Darwin":"macos","Linux":"linux","Windows":"windows"}[platform.system()]
    engine=require_tool(godot or shutil.which("godot") or "godot","Godot")
    if target!="android":go=require_tool(go,"Go")
    compiler=desktop_compiler(target,zig) if target in ("linux","windows") else []
    work=UI/"temp"/f"ipc-build-{target}-{uuid.uuid4().hex[:8]}"
    work.mkdir(parents=True)
    (UI/"temp/.gdignore").touch()
    run_godot([engine,"--headless","--dump-extension-api","--","--test-profile"],cwd=work)
    api=json.loads((work/"extension_api.json").read_text())
    sizes=next(entry["sizes"] for entry in api["builtin_class_sizes"] if entry["build_configuration"]=="float_64")
    actual={entry["name"]:entry["size"] for entry in sizes}
    for name,size in {"Variant":24,"String":8,"StringName":8,"Array":8,"Dictionary":8}.items():
        if actual[name]!=size: raise RuntimeError(f"Unsupported Godot ABI: {name} has size {actual[name]}, expected {size}")
    destination=UI/"native/bin"
    destination.mkdir(exist_ok=True,parents=True)
    archs=["arm64","amd64"] if target=="macos" else (["arm64"] if target=="android" else ["amd64"])
    libs=[]
    bins: dict[str,list[Path]]={"backend":[],"worker":[]}
    ndk=Path(sdk or str(Path.home()/"Library/Android/sdk"))/"ndk/29.0.14206865/toolchains/llvm/prebuilt/darwin-x86_64/bin"
    for arch in archs:
        cpu="x86_64" if arch=="amd64" else "arm64"
        flags=["-std=c11","-D_DEFAULT_SOURCE","-DTUNGO_IPC","-shared","-fPIC","-Wall","-Wextra","-Werror"]
        if target=="macos":
            compiler=["clang"];flags += ["-arch",cpu,"-mmacosx-version-min=13.0"]
            filename="libtungo_ipc.macos.dylib"
        elif target=="android":
            compiler=[str(ndk/("aarch64-linux-android26-clang" if arch=="arm64" else "x86_64-linux-android26-clang"))]
            filename=f"libtungo_ipc.android.{cpu}.so"
        else:
            filename=f"libtungo_ipc.linux.{cpu}.so" if target=="linux" else f"tungo_ipc.windows.{cpu}.dll"
        lib=work/(arch+"-"+filename)
        sources=[UI/"native/tungo_extension.c",UI/"native/ipc_transport.c",UI/"native/vendor/cmp/cmp.c"]
        command=compiler+flags+["-I",str(UI/"native/vendor/godot"),"-I",str(ROOT/"src/cmd/native-library"),*(str(p) for p in sources),"-o",str(lib)]
        if target!="windows": command += ["-pthread"]
        subprocess.run(command,check=True)
        libs.append(lib)
        if target!="macos":shutil.copy2(lib,destination/filename)
        if target=="android":continue
        env=dict(os.environ,GOOS={"macos":"darwin","linux":"linux","windows":"windows"}[target],GOARCH=arch,CGO_ENABLED="0")
        for name in bins:
            binary=work/f"{arch}-tungo-{name}"
            subprocess.run([go,"build","-trimpath","-ldflags=-s -w","-o",str(binary),f"./cmd/{'ui-backend' if name=='backend' else 'desktop-worker'}"],cwd=ROOT/"src",env=env,check=True)
            bins[name].append(binary)
    if target=="macos":
        final=destination/"libtungo_ipc.macos.dylib"
        subprocess.run(["lipo","-create",*(str(p) for p in libs),"-output",str(final)],check=True)
        subprocess.run(["codesign","--force","--sign","-",str(final)],check=True)
    else:final=destination/filename
    output=UI/"temp/bin" if target=="macos" else UI/"temp/bin"/target
    output.mkdir(parents=True,exist_ok=True)
    results=[]
    for name in bins:
        path=output/("tungo-"+name+(".exe" if target=="windows" else ""))
        if target=="macos":
            subprocess.run(["lipo","-create",*(str(p) for p in bins[name]),"-output",str(path)],check=True)
            subprocess.run(["codesign","--force","--sign","-",str(path)],check=True)
        elif target!="android":shutil.copy2(bins[name][0],path)
        results.append(path)
    return final,*results

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--go",default=os.environ.get("GO_BIN") or shutil.which("go") or "go")
    p.add_argument("--godot",default=shutil.which("godot") or "godot")
    p.add_argument("--target",choices=["macos","linux","windows","android"],help="Defaults to the host OS")
    p.add_argument("--zig",help="Zig executable for Linux/Windows cross-builds; Linux targets glibc 2.31")
    p.add_argument("--sdk")
    a=p.parse_args();print(build(a.go,a.target,a.zig,a.sdk,a.godot))
