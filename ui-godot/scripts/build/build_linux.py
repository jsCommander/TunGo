#!/usr/bin/env python3
"""Cross-build and package the Linux x86-64 application and privileged worker."""
from __future__ import annotations
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
from build_ipc import build
from build_notices import collect

UI=Path(__file__).resolve().parents[2]
ROOT=UI.parent

def main(args: argparse.Namespace) -> None:
    version=re.search(r'^config/version="([^"]+)"',(UI/"project.godot").read_text(),re.M)[1]
    output=Path(args.output).resolve() if args.output else ROOT/"releases"/f"linux-{version}"
    if output.exists(): raise RuntimeError(f"Choose a fresh output directory: {output}")
    _library,backend,worker=build(args.go,"linux",args.zig,godot=args.godot)
    output.mkdir(parents=True)
    app=output/"TunGo"
    subprocess.run([args.godot,"--headless","--path",str(UI),"--export-release","Linux",str(app),"--","--test-profile"],check=True)
    for path in (backend,worker):shutil.copy2(path,output/path.name)
    for path in (app,output/"tungo-backend",output/"tungo-worker"):path.chmod(0o755)
    shutil.copy2(ROOT/"LICENSE",output/"LICENSE")
    (output/"THIRD-PARTY-NOTICES.txt").write_text(collect(args.go))
    (output/"install.sh").write_text('''#!/bin/sh
set -eu
if [ "$(id -u)" != 0 ]; then
    echo "Run sudo ./install.sh to install only the privileged network worker."
    exit 1
fi
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
install -d -m 755 /usr/local/lib/tungo /usr/share/polkit-1/actions
install -o root -g root -m 755 "$HERE/tungo-worker" /usr/local/lib/tungo/tungo-worker
install -o root -g root -m 644 "$HERE/io.github.jscommander.tungo.policy" /usr/share/polkit-1/actions/io.github.jscommander.tungo.policy
echo "Worker installed. Run ./TunGo as your normal user."
''')
    (output/"install.sh").chmod(0o755)
    (output/"io.github.jscommander.tungo.policy").write_text('''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN" "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig><action id="io.github.jscommander.tungo.worker">
<description>Start the TunGo network worker</description><message>Allow TunGo to create a VPN tunnel?</message>
<defaults><allow_any>no</allow_any><allow_inactive>no</allow_inactive><allow_active>auth_admin</allow_active></defaults>
<annotate key="org.freedesktop.policykit.exec.path">/usr/local/lib/tungo/tungo-worker</annotate>
</action></policyconfig>
''')
    (output/"INSTALL.txt").write_text("TunGo "+version+" / Linux x86-64\n\n1. Install iproute2, iptables, polkit and a graphical polkit authentication agent.\n2. Run sudo ./install.sh once to install the root-owned network worker.\n3. Run ./TunGo WITHOUT sudo. Import your TunGo configuration and press Connect.\n\nThe UI and backend run as your normal user. Connect requests system authorization.\nClosing the window keeps the VPN running; use tray > Exit to disconnect and quit.\nThis build requires a graphical desktop and glibc 2.31 or newer.\nDevice-level VPN connectivity/routes/DNS still require testing with your profile.\n")
    archive=output/f"TunGo-{version}-linux-x86_64.tar.gz"
    with tarfile.open(archive,"w:gz") as tar:
        for path in sorted(output.iterdir()):
            if path!=archive:tar.add(path,arcname="TunGo/"+path.name,recursive=False)
    (output/"SHA256SUMS").write_text(hashlib.sha256(archive.read_bytes()).hexdigest()+"  "+archive.name+"\n")
    print(archive)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--go",required=True);p.add_argument("--zig",required=True)
    p.add_argument("--godot",default=shutil.which("godot") or "godot");p.add_argument("--output")
    main(p.parse_args())
