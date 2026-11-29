"""Import and check the TunGo application shell with clean engine logs.

Default (also --all): import, application startup/modal checks and logging.
Use --scene tests/app_startup_test.tscn to select the directly runnable fixture.
Every launch uses --test-profile; the fixtures do not enable persistent writes.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime
from pathlib import Path
from time import monotonic
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
SELECTED_SCENES: list[str] = []
SCENE_ARGUMENTS: list[str] = []
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(
    r"^\s*(?:(?:SCRIPT|USER|SHADER)\s+)?(?:WARNING|ERROR):"
    r"|\[(?:WARN|WARNING|ERROR)\]"
    r"|^\s*(?:Parse|Parser|Compile) Error:"
    r"|(?:Leaked instance|Resource still in use):",
    re.IGNORECASE,
)


def diagnostics(output: str) -> list[str]:
    return [line for line in ANSI.sub("", output).splitlines() if DIAGNOSTIC.search(line)]


def launch(command: list[str], timeout: int) -> subprocess.CompletedProcess[str]:
    """Keep every output line and stop a broken launch instead of waiting on its scene."""
    lines: list[str] = []
    with subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace") as process:
        def collect() -> None:
            for line in process.stdout:
                lines.append(line)
                # Script failures abort the runner before it can finish; assertions
                # and other diagnostics must still reach their normal fixture cleanup.
                if re.search(r"SCRIPT ERROR:|(?:Parse|Parser|Compile) Error:", line) and process.poll() is None:
                    try:
                        process.terminate()
                    except ProcessLookupError:
                        pass

        reader = threading.Thread(target=collect, daemon=True)
        reader.start()
        try:
            process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            reader.join()
            raise subprocess.TimeoutExpired(command, timeout, output="".join(lines))
        reader.join()
        return subprocess.CompletedProcess(command, process.returncode, "".join(lines))


class GodotDiagnosticsTest(unittest.TestCase):
    def test_detector(self) -> None:
        dirty = (
            "WARNING: leaked objects\nERROR: resources still in use\n"
            "SCRIPT ERROR: invalid access\nUSER WARNING: fixture\n"
            "SHADER ERROR: invalid shader\nParse Error: invalid script\n"
            "[date] [WARN] (component) pool exhausted\n"
            "[date] [ERROR] (component) failed\n"
            "Leaked instance: GDScript\nResource still in use: res://fixture.gd\n"
            "\x1b[31mERROR: colored diagnostic\x1b[0m"
        )
        self.assertEqual(len(diagnostics(dirty)), 11)
        self.assertEqual(diagnostics("Godot Engine v4.7.2\n[date] [INFO] (DR) loaded\n478 checks, 0 failures"), [])

    def test_normal_launches_have_clean_logs(self) -> None:
        executable = os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
        self.assertIsNotNone(executable, "Install Godot or set GODOT_BIN to its executable path")
        output_dir = ROOT / "temp/ui-review/diagnostics" / (datetime.now().strftime("%Y%m%d-%H%M%S-") + uuid4().hex[:8])
        output_dir.mkdir(parents=True)
        (ROOT / "temp/.gdignore").touch()
        print(f"Godot diagnostics logs: {output_dir.relative_to(ROOT)}", flush=True)
        cases = []
        if SELECTED_SCENES:
            stories = SELECTED_SCENES
        else:
            # Finish import before concurrent read-only test processes load resources.
            command = [executable, "--headless", "--path", str(ROOT), "--editor", "--import", "--quit",
                       "--", "--test-profile"]
            started = monotonic()
            imported = launch(command, timeout=150)
            log = output_dir / "import.log"
            log.write_text(imported.stdout, encoding="utf-8")
            self.assertEqual(imported.returncode, 0, f"Import failed; see {log}")
            self.assertEqual(diagnostics(imported.stdout), [], f"Import produced diagnostics; see {log}")
            print(f"  import: {monotonic() - started:.2f}s", flush=True)
            stories = ["tests/ui_helpers_test.tscn", "tests/app_startup_test.tscn", "tests/responsive_mascot_test.tscn"]
            if os.uname().sysname == "Darwin":
                stories.append("tests/desktop_backend_test.tscn")
            cases.extend([
                ("logger", ["res://tests/logger_test.tscn"], [], r"Logger: [1-9]\d* checks, 0 failures"),
            ])
        for relative in stories:
            path = ROOT / relative.removeprefix("res://")
            self.assertTrue(path.is_file() and path.suffix == ".tscn", f"Missing scenario: {relative}")
            name = path.parent.name + "-" + path.stem
            cases.append((name, ["res://" + path.relative_to(ROOT).as_posix()], SCENE_ARGUMENTS,
                          rf"PASS {re.escape(path.stem)}: [1-9]\d* checks, 0 failures"))
        def run_case(arguments: list[str], user_arguments: list[str]) -> tuple[subprocess.CompletedProcess[str], float]:
            started = monotonic()
            command = [executable, "--headless", "--path", str(ROOT), *arguments, "--", "--test-profile", *user_arguments]
            return launch(command, timeout=60), monotonic() - started

        # Fixtures only inspect process-local state and never write user profiles.
        with ThreadPoolExecutor(max_workers=4) as workers:
            pending = {workers.submit(run_case, arguments, user_arguments): (name, summary)
                       for name, arguments, user_arguments, summary in cases}
            for future in as_completed(pending):
                name, summary = pending[future]
                with self.subTest(launch=name):
                    try:
                        result, elapsed = future.result()
                    except subprocess.TimeoutExpired as error:
                        captured = error.stdout or b""
                        output = captured.decode("utf-8", errors="replace") if isinstance(captured, bytes) else captured
                        (output_dir / f"{name}.log").write_text(output + "\nPROCESS TIMEOUT\n", encoding="utf-8")
                        self.fail(f"{name} timed out; see {output_dir / (name + '.log')}")
                    log = output_dir / f"{name}.log"
                    log.write_text(result.stdout, encoding="utf-8")
                    print(f"  {name}: {elapsed:.2f}s", flush=True)
                    self.assertEqual(result.returncode, 0, f"{name} exited with {result.returncode}; see {log}")
                    self.assertEqual(diagnostics(result.stdout), [], f"{name} produced diagnostics; see {log}")
                    self.assertRegex(result.stdout, summary, f"{name} did not finish its checks; see {log}")
                    if name == "logger":
                        self.assertIn("debug-enabled-marker", result.stdout)
                        self.assertNotIn("debug-disabled-marker", result.stdout)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--scene", action="append", default=[], help="Audit only this Godot scenario (repeatable)")
    selection.add_argument("--all", action="store_true", help="Check application startup and kit logging (the default)")
    parser.add_argument("--user-arg", action="append", default=[], help="Extra scene argument; requires --scene (use --user-arg=--flag)")
    options = parser.parse_args()
    if options.user_arg and not options.scene:
        parser.error("--user-arg requires an explicit --scene")
    SELECTED_SCENES = options.scene
    SCENE_ARGUMENTS = options.user_arg
    unittest.main(argv=[__file__])
