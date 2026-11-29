#!/usr/bin/env python3
"""Start a built dashboard in demo mode on a free port and verify it answers.

2.1.0: there is no username, no password and no licence file to pass. A healthy
licence answers /api/snapshot with data; an unhealthy one answers with the
bilingual licence notice (403 locked / 503 fixable) and serves the branded
notice page instead of the app. Both outcomes prove the build starts, gates
backstage and shuts down cleanly - the smoke accepts either.
"""

from __future__ import annotations

import argparse
import json
import os
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


_DETAIL: list[str] = []


def annotate(message: str) -> None:
    """Surface the failure as a GitHub Actions annotation (readable without admin rights)."""
    text = " ".join(message.split()).replace("%", "%25")
    print(f"::error title=smoke test::{text[:900]}")


def app_log_tail(lines: int = 8) -> str:
    home = Path.home()
    candidates = [
        home / "Library" / "Application Support" / "MapsimDashboard" / "dashboard.log",
        home / ".local" / "share" / "MapsimDashboard" / "dashboard.log",
        Path(os.environ.get("APPDATA", "/nonexistent")) / "MapsimDashboard" / "dashboard.log",
    ]
    for path in candidates:
        try:
            if path.is_file():
                text = path.read_text(encoding="utf-8", errors="replace")
                return " | ".join(text.splitlines()[-lines:])
        except OSError:
            continue
    return ""


def resolve_executable(artifact: Path) -> Path:
    if artifact.is_dir() and artifact.suffix == ".app":
        executable = artifact / "Contents" / "MacOS" / artifact.stem
        if executable.is_file():
            return executable
    if artifact.is_file():
        return artifact
    raise SystemExit(f"artifact not found: {artifact}")


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def probe(url: str, limit: int = 400_000) -> tuple[int, bytes]:
    """Status and body of any HTTP answer, including the gate's 403/503."""
    request = urllib.request.Request(url)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read(limit)
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read(limit)


def fetch(url: str, limit: int = 400_000) -> bytes:
    status, body = probe(url, limit)
    if status != 200:
        raise RuntimeError(f"{url} returned HTTP {status}")
    return body


def check_assets(base: str) -> None:
    page = fetch(base + "/").decode("utf-8", errors="replace")
    if "<!doctype html" not in page.lower() or "app.js" not in page:
        raise SystemExit("bundled web/index.html is missing or incomplete")
    if 'data-tab="analyzer"' not in page:
        raise SystemExit("bundled page is missing the Analyzer tab (2.2.0)")
    fetch(base + "/styles.css")
    fetch(base + "/app.js")
    fetch(base + "/logo/app_icon.png")
    # The analyzer endpoint must exist and answer JSON: 200 entitled, 403 the
    # purchase card / licence notice, 503 engine unavailable. An HTML error or
    # a 404 would mean the package did not survive PyInstaller.
    status, body = probe(base + "/api/analyzer/status")
    if status not in (200, 403, 503):
        raise SystemExit(f"/api/analyzer/status returned HTTP {status}")
    json.loads(body.decode("utf-8"))


def check_notice(base: str, code: int) -> None:
    """The gate is closed: the customer must still get the branded bilingual page."""
    status, body = probe(base + "/")
    if status != code or b"MAPSIM" not in body or b"notice.css" not in body:
        raise SystemExit(f"expected the branded notice page (HTTP {code}) at /")
    css_status, _ = probe(base + "/notice.css")
    if css_status != 200:
        raise SystemExit("notice.css must stay public so the notice page is styled")


def port_is_closed(port: int, attempts: int = 20) -> bool:
    for _ in range(attempts):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.settimeout(0.5)
            if sock.connect_ex(("127.0.0.1", port)) != 0:
                return True
        time.sleep(0.25)
    return False


def stop_tree(process: subprocess.Popen) -> None:
    if process.poll() is not None:
        return
    if os.name == "nt":
        subprocess.run(
            ["taskkill", "/T", "/F", "/PID", str(process.pid)],
            capture_output=True,
            check=False,
        )
    else:
        try:
            os.killpg(os.getpgid(process.pid), signal.SIGTERM)
        except ProcessLookupError:
            pass
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        if os.name == "nt":
            process.kill()
        else:
            try:
                os.killpg(os.getpgid(process.pid), signal.SIGKILL)
            except ProcessLookupError:
                pass
        process.wait(timeout=5)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--artifact", required=True, help="built .app, .exe or executable")
    parser.add_argument("--timeout", type=float, default=90.0, help="seconds to wait for the API")
    parser.add_argument("--license-free", action="store_true", help="test a license-free build (always serves data)")
    args = parser.parse_args()

    executable = resolve_executable(Path(args.artifact).expanduser().resolve())

    port = free_port()
    env = os.environ.copy()
    env.pop("MAPSIM_SNAPSHOT", None)
    env["PYTHONUNBUFFERED"] = "1"

    command = [
        str(executable),
        "--demo",
        "--no-browser",
        "--port",
        str(port),
    ]
    print("starting:", " ".join(command))
    process = subprocess.Popen(
        command,
        cwd=str(executable.parent),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        env=env,
        text=True,
        start_new_session=(os.name != "nt"),
    )

    base = f"http://127.0.0.1:{port}"
    url = base + "/api/snapshot"
    deadline = time.time() + args.timeout
    last_error = ""
    try:
        while time.time() < deadline:
            if process.poll() is not None:
                output = (process.stdout.read() if process.stdout else "") or ""
                print(output[-4000:])
                log = app_log_tail()
                if log:
                    print("dashboard.log:", log)
                _DETAIL.append(f"app output: {output[-600:] or '(empty)'}")
                _DETAIL.append(f"dashboard.log: {log or '(not written)'}")
                raise SystemExit(f"dashboard exited early with code {process.returncode}")
            try:
                status, body = probe(url)
                if status == 200:
                    payload = json.loads(body.decode("utf-8"))
                    snapshot = payload.get("payload")
                    if isinstance(snapshot, dict) and isinstance(snapshot.get("account"), dict):
                        check_assets(base)
                        print(f"smoke test ok: {url} -> account payload ready")
                        return 0
                    last_error = "snapshot payload is not ready yet"
                elif status in (403, 503) and not args.license_free:
                    doc = json.loads(body.decode("utf-8"))
                    notice = doc.get("licence")
                    if isinstance(notice, dict) and notice.get("kind") in ("self", "support"):
                        check_notice(base, status)
                        print(
                            "smoke test ok: licence gate answered "
                            f"({notice.get('code') or notice.get('kind')}), branded notice served"
                        )
                        return 0
                    last_error = f"HTTP {status} without a licence notice"
                else:
                    last_error = f"HTTP {status}"
            except Exception as exc:  # noqa: BLE001 - startup races are expected
                last_error = f"{type(exc).__name__}: {exc}"
            time.sleep(0.5)
        log = app_log_tail()
        _DETAIL.append(f"last error: {last_error}")
        _DETAIL.append(f"dashboard.log: {log or '(not written)'}")
        raise SystemExit(f"timed out waiting for {url} ({last_error})")
    finally:
        stop_tree(process)
        if not port_is_closed(port):
            _DETAIL.append(f"port {port} was left open")
            raise SystemExit(f"the dashboard left port {port} open after shutdown")


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except SystemExit as exc:
        if exc.code not in (0, None):
            annotate(" | ".join([str(exc.code), *_DETAIL]))
        raise