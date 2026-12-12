#!/usr/bin/env python3
"""Run a frozen licence Agent binary and prove it behaves like the source.

This is not the unit suite. ``Agent/tests`` proves the logic; this file proves
that the PyInstaller bundle on this platform really carries argparse, urllib,
hashlib, ctypes and the hand-written Ed25519 verifier, that it starts without a
console attached, that it writes its state where it says it will, and that it
keeps the two rules the installer depends on:

* the serial never lands in a file or in the log;
* a refusal to talk to the licence server is an exit code the menu can read,
  not a crash.

Every run happens inside a throwaway ``MAPSIM_STATE_DIR`` and with
``MAPSIM_API_URL`` pointed at a closed local port, so a smoke test cannot reach
shop.mapsim.shop and cannot touch a real ``~/.mapsim`` even when it fails.

Usage::

    python smoke_test.py --artifact dist/mapsim-license-agent.exe --expect-version 2.4.0
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# A syntactically valid serial that is not a real one. It passes the local
# format check, so the Agent reaches the network step - which is the step the
# last two checks are about.
PROBE_SERIAL = "MAPSIM-3Q7F-HJKM-NPQR-STVW"
PROBE_PLAIN = "3Q7FHJKMNPQRSTVW"
# Every subcommand the two control centres call. `account-evidence` belongs here as
# of Agent 2.4.0: it is the offline evidence block the menu prints before the serial
# is spent, and a frozen build that lost it would leave the customer agreeing to an
# account the bundle cannot name - with nothing on screen to say so.
COMMANDS = (
    "activate", "refresh", "verify", "status", "uninstall",
    "device-info", "link-terminal", "terminals", "dashboard-login", "account-evidence",
)

_DETAILS: list[str] = []


def annotate(message: str) -> None:
    """Surface the failure as a GitHub Actions annotation."""
    text = " ".join(message.split()).replace("%", "%25")
    print(f"::error title=agent smoke::{text[:900]}")


def resolve_executable(artifact: Path) -> Path:
    if artifact.is_dir() and artifact.suffix == ".app":
        inner = artifact / "Contents" / "MacOS" / artifact.stem
        if inner.is_file():
            return inner
    if artifact.is_file():
        return artifact
    raise SystemExit(f"artifact not found or not an executable: {artifact}")


def kv(text: str) -> dict[str, str]:
    pairs = {}
    for line in text.splitlines():
        key, _, value = line.partition("=")
        if _ and key.strip() and "\n" not in key:
            pairs[key.strip()] = value.strip()
    return pairs


class Runner:
    def __init__(self, binary: Path, state: Path) -> None:
        self.binary = binary
        self.state = state
        self.runs = 0

    def __call__(self, *argv: str, stdin: str = "") -> subprocess.CompletedProcess:
        env = os.environ.copy()
        env["MAPSIM_STATE_DIR"] = str(self.state)
        # Port 9 (discard) on loopback: nothing listens, so an unexpected call
        # fails fast as a network error instead of reaching the licence host.
        env["MAPSIM_API_URL"] = "http://127.0.0.1:9"
        for name in ("EA_MQL5", "MAPSIM_SERIAL"):
            env.pop(name, None)
        env["PYTHONUNBUFFERED"] = "1"
        self.runs += 1
        try:
            return subprocess.run(
                [str(self.binary), *argv],
                input=stdin,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                env=env,
                timeout=180,
            )
        except subprocess.TimeoutExpired:
            _DETAILS.append(f"{' '.join(argv) or '(no args)'} did not finish in 180 s")
            raise SystemExit(f"the binary hung on: {' '.join(argv)}")

    def files(self) -> dict[str, str]:
        found = {}
        for path in sorted(self.state.rglob("*")):
            if path.is_file():
                found[path.name] = path.read_text(encoding="utf-8", errors="replace")
        return found


def check(name: str, condition: bool, detail: str = "") -> None:
    if not condition:
        _DETAILS.append(f"{name}: {detail or 'failed'}")
        raise SystemExit(f"smoke check failed: {name} - {detail}")
    print(f"  ok  {name}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Smoke-test a built licence Agent binary.")
    parser.add_argument("--artifact", required=True, help="path to the built executable")
    parser.add_argument("--expect-version", default="", help="AGENT_VERSION the binary must report")
    parser.add_argument("--json-out", default="", help="optional path for a machine-readable report")
    args = parser.parse_args()

    binary = resolve_executable(Path(args.artifact).expanduser().resolve())
    holder = Path(tempfile.mkdtemp(prefix="mapsim-agent-smoke-"))
    state = holder / "state"
    state.mkdir(parents=True, exist_ok=True)
    runner = Runner(binary, state)
    checks: list[str] = []

    def note(name: str) -> None:
        checks.append(name)

    try:
        print(f"smoke-testing {binary} on {platform.system().lower()}/{platform.machine().lower()}")

        # 1. --version answers, and answers with the version it was built from.
        version = runner("--version")
        check("version exits zero", version.returncode == 0,
              f"rc={version.returncode} out={version.stdout.strip()!r} err={version.stderr.strip()!r}")
        reported = version.stdout.strip()
        check("version names the agent", reported.startswith("mapsim-license-agent"), reported)
        match = re.search(r"(\d+\.\d+\.\d+)", reported)
        check("version is a triple", bool(match), reported)
        got = match.group(1) if match else ""
        if args.expect_version:
            check("version matches the source", got == args.expect_version,
                  f"binary says {got!r}, source says {args.expect_version!r}")
        note("version")

        # 2. The help text still lists every command the menus call.
        help_text = runner("--help")
        check("help exits zero", help_text.returncode == 0, f"rc={help_text.returncode}")
        missing = [name for name in COMMANDS if name not in help_text.stdout]
        check("every command is registered", not missing, f"missing from --help: {missing}")
        note("help")

        # 3. device-info identifies this machine from the frozen binary: the OS
        # hooks (WMI on Windows, ioreg on macOS, /etc/machine-id on Linux) must
        # survive packaging, because a device that cannot be identified cannot be
        # licensed at all.
        info = runner("device-info")
        check("device-info exits zero", info.returncode == 0,
              f"rc={info.returncode} out={info.stdout.strip()!r} err={info.stderr.strip()!r}")
        fields = kv(info.stdout)
        check("device-info reports a fingerprint", len(fields.get("dev", "")) >= 16, str(fields))
        check("device-info reports a stable device id",
              re.fullmatch(r"dev-[0-9a-f]{16}", fields.get("device_id", "")) is not None, str(fields))
        check("device-info reports this OS", fields.get("os") == platform.system().lower(), str(fields))
        check("device-info reports this CPU", fields.get("arch") == platform.machine().lower(), str(fields))
        check("device-info reports the built version", fields.get("agent") == got, str(fields))
        # Kept aside for check 9: ``device_id`` is the one thing an uninstall has to
        # survive with, and ``fields`` is reassigned by the status block below.
        machine_id = fields.get("device_id", "")
        note("device-info")

        # 4. A machine with no lease says so, and still lets the EA manage what
        # is already open (invariant I-3).
        verify = runner("verify", "--json")
        check("verify denies an empty machine", verify.returncode == 20,
              f"rc={verify.returncode} out={verify.stdout.strip()!r}")
        try:
            verdict = json.loads(verify.stdout)
        except ValueError:
            _DETAILS.append(f"verify --json printed: {verify.stdout[:300]!r}")
            raise SystemExit("verify --json did not print JSON - a stdlib module is missing from the bundle")
        check("verify reports NO_LEASE", verdict.get("status") == "NO_LEASE", json.dumps(verdict))
        check("no lease means no entries", verdict.get("entries") is False, json.dumps(verdict))
        check("no lease keeps management", verdict.get("management") is True, json.dumps(verdict))
        note("verify")

        # 5. status is the block the menus parse.
        status = runner("status")
        check("status exits zero", status.returncode == 0, f"rc={status.returncode}")
        fields = kv(status.stdout)
        check("status carries a verdict", fields.get("status") == "NO_LEASE", str(fields))
        check("status counts no terminals", fields.get("terminals") == "0", str(fields))
        note("status")

        # 6. A blank or malformed serial is refused before anything is sent.
        for label, stdin in (("blank", "\n"), ("malformed", "MAPSIM-1234\n")):
            refused = runner("activate", stdin=stdin)
            check(f"activate refuses a {label} serial", refused.returncode == 10,
                  f"rc={refused.returncode} out={refused.stdout.strip()!r}")
            check(f"a {label} serial prints the shape hint", "MAPSIM-XXXX" in refused.stdout,
                  refused.stdout[:200])
        check("no lease was written by a refusal", not (state / "lease.json").exists(),
              str(sorted(runner.files())))
        note("activate-refusal")

        # 7. A well-formed but unknown serial reaches the network and comes back
        # as a network error, not a traceback. This is the path the installer
        # sees when the customer has no connectivity.
        offline = runner("activate", stdin=PROBE_SERIAL + "\n")
        check("an unreachable server is exit 13", offline.returncode == 13,
              f"rc={offline.returncode} out={offline.stdout.strip()!r} err={offline.stderr.strip()[:300]!r}")
        check("the failure is reported as a field", "error=NETWORK" in offline.stdout, offline.stdout[:200])
        check("no traceback leaks to the customer", "Traceback" not in offline.stdout + offline.stderr,
              (offline.stdout + offline.stderr)[-300:])
        note("activate-offline")

        # 8. The credential is not written anywhere. The bundle is the thing
        # being tested here: sealing at rest is KeyStore behaviour that a
        # missing ctypes or a frozen path could break in silence.
        files = runner.files()
        check("the state folder is not empty", bool(files), str(sorted(files)))
        for name, body in files.items():
            check(f"{name} carries no serial",
                  PROBE_SERIAL not in body and PROBE_PLAIN not in body, name)
        check("agent.log recorded the attempt", "ERROR" in files.get("agent.log", ""),
              files.get("agent.log", "(no log)")[:200])
        note("serial-hygiene")

        # 9. uninstall takes the licence with it and leaves the machine's identity
        # alone, so activating again on this computer is not read as a new device.
        # This mirrors ``cmd_uninstall`` and its unit half in
        # ``tests/test_agent_commands.py``
        # (``test_uninstall_keeps_the_device_id_so_reactivation_works_here``). The
        # harness used to demand a wiped ``device.json``, which is the exact behaviour
        # that locked customers out of their own licence: when the two halves of the
        # contract move, move the source, the unit test and this file together, or the
        # release gate argues with the product it is gating.
        gone = runner("uninstall")
        check("uninstall exits zero", gone.returncode == 0, f"rc={gone.returncode} out={gone.stdout.strip()!r}")
        check("uninstall prints its verdict", "status=UNINSTALLED" in gone.stdout, gone.stdout[:200])
        kept = runner.files()
        for name in ("lease.json", "lease.json.lock", "keyring.json", "keyring_at.json",
                     "device.key", "device.key.dpapi", "device.key.provider", "agent.log"):
            check(f"uninstall removed {name}", name not in kept, str(sorted(kept)))
        check("uninstall keeps device.json", "device.json" in kept, str(sorted(kept)))
        try:
            identity = json.loads(kept.get("device.json") or "{}")
        except ValueError:
            _DETAILS.append(f"device.json after uninstall: {(kept.get('device.json') or '')[:300]!r}")
            raise SystemExit("uninstall left a device.json that is not JSON")
        check("the kept record still names this machine", identity.get("device_id") == machine_id,
              json.dumps(identity))
        check("the kept record carries no licence", not identity.get("serial") and not identity.get("lease"),
              json.dumps(identity))
        for name, body in kept.items():
            check(f"{name} carries no serial after uninstall",
                  PROBE_SERIAL not in body and PROBE_PLAIN not in body, name)
        # Removing a licence must not cost a running Expert its management rights
        # (invariant I-3), so the state has to stay readable after the cleanup.
        after = runner("verify", "--json")
        check("verify still answers after uninstall", after.returncode == 20,
              f"rc={after.returncode} out={after.stdout.strip()!r}")
        try:
            verdict = json.loads(after.stdout)
        except ValueError:
            _DETAILS.append(f"verify after uninstall printed: {after.stdout[:300]!r}")
            raise SystemExit("verify --json stopped being JSON after an uninstall")
        check("an uninstalled machine still keeps management", verdict.get("management") is True,
              json.dumps(verdict))
        note("uninstall")
    finally:
        shutil.rmtree(holder, ignore_errors=True)

    report = {
        # The name, never the build directory: this report is published in the
        # release manifest, and an absolute path only says how the builder's
        # machine was laid out.
        "binary": binary.name,
        "version": got,
        "os": platform.system().lower(),
        "arch": platform.machine().lower(),
        "runs": runner.runs,
        "checks": checks,
        "result": "passed",
    }
    print(f"smoke test ok: {len(checks)} groups, {runner.runs} invocations of {binary.name}")
    if args.json_out:
        Path(args.json_out).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except SystemExit as exc:
        if exc.code not in (0, None):
            annotate(" | ".join([str(exc.code), *_DETAILS]))
        raise
