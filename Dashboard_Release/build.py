#!/usr/bin/env python3
"""Build a standalone Mapsim dashboard binary from a whitelist copy.

The dashboard project is never modified: files are copied into a staging
folder, packaged with PyInstaller, then verified. Secrets and live exports
(sftp.evd, runtime/snapshot.json, backups) are deliberately excluded.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent

SOURCE_FILES = ("live_dashboard.py", "market_engine.py", "mock_feed.py", "news_feed.py")
LICENSE_FILE = "lease_gate.py"
# The licence Agent is imported by lease_gate as a module. It lives in the
# product repo beside Dashboard_Release and is staged next to the gate so the
# packaged build verifies leases with the Agent's own verifier, offline.
AGENT_FILE = "mapsim_license_agent.py"
AGENT_SOURCE = HERE.parent / "Agent" / AGENT_FILE
# The oldest Agent copy a dashboard release may carry. 2.3.3 is the first that
# opens both shapes of the device key: the plain DPAPI seal older builds wrote and
# the entropy-bound seal newer ones write. Bundle anything older and the packaged
# verifier reads a healthy machine's key as missing, answers LEASE_TAMPERED and
# locks a paying customer out of a licence the server reports as ACTIVE - which is
# exactly what happened on a laptop running dashboard 2.4.0 beside Agent 2.3.5. It
# is a packaging mistake, not a licence state, so the build refuses to make it.
AGENT_FORMAT_FLOOR = "2.3.3"
DEFAULT_REPO = "MAPSIM-co/Mapsim_Assistance_Bot"
SOURCE_DIRS = ("web", "Logo")
SOURCE_EXTRA = ("runtime/candles_sampled.json",)
# The detective analyzer is a stdlib-only package imported by live_dashboard;
# every module is staged and collected so the one-file binary carries the tab.
ANALYZER_DIR = "analyzer"
ENTRY_FILE = HERE / "entry.py"

WEB_EXTENSIONS = {".html", ".js", ".mjs", ".css", ".svg", ".png", ".jpg", ".jpeg", ".ico", ".webp", ".woff", ".woff2"}
LOGO_EXTENSIONS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".ico", ".icns"}

# Anything matching this must never reach the staging folder or the binary.
BANNED_PATTERN = re.compile(
    r"(^sftp\.evd$|\.evd$|^snapshot\.json$|^\.env(\.|$)|\.p12$|\.pfx$|\.key$|\.pem$|^backup_|\.DS_Store$)",
    re.IGNORECASE,
)

SECRET_KEYS = ("sftp_password", "password", "mapsim_sftp_password", "pass")


class BuildError(RuntimeError):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def source_manifest(source: Path, license_free: bool = False) -> list[Path]:
    files: list[Path] = []
    for name in SOURCE_FILES:
        files.append(source / name)
    if not license_free:
        files.append(source / LICENSE_FILE)
    for name in SOURCE_DIRS:
        folder = source / name
        if folder.is_dir():
            files.extend(sorted(p for p in folder.rglob("*") if p.is_file()))
    for name in SOURCE_EXTRA:
        files.append(source / name)
    files.extend(sorted(p for p in (source / ANALYZER_DIR).rglob("*.py") if "__pycache__" not in p.parts))
    return files


def validate_source(source: Path, license_free: bool = False) -> None:
    if not source.is_dir():
        raise BuildError(f"source folder not found: {source}")
    missing = [str(path.relative_to(source)) for path in source_manifest(source, license_free) if not path.is_file()]
    if missing:
        raise BuildError(
            "source is missing required files:\n  " + "\n  ".join(sorted(missing))
        )
    if not license_free and not AGENT_SOURCE.is_file():
        raise BuildError(f"licence Agent module not found: {AGENT_SOURCE}")


def agent_version_of(path: Path) -> str:
    """The AGENT_VERSION constant in a source file, read as text (no interpreter)."""
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ""
    match = re.search(r'^\s*AGENT_VERSION\s*=\s*"([0-9][0-9.]*)"', text, re.MULTILINE)
    return match.group(1) if match else ""


def as_version(text: str) -> tuple[int, ...]:
    return tuple(int(part) for part in re.findall(r"\d+", text or "")) or (0,)


def published_agent_version() -> str:
    """Newest published Agent release, or '' when GitHub cannot be answered.

    A runner that is offline or rate limited must not lose the build over this
    lookup; the format floor below is enforced either way.
    """
    repo = os.environ.get("GITHUB_REPOSITORY", "").strip() or DEFAULT_REPO
    url = f"https://api.github.com/repos/{repo}/releases?per_page=100"
    request = urllib.request.Request(url, headers={"User-Agent": "mapsim-dashboard-build"})
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            releases = json.loads(response.read().decode("utf-8", errors="replace"))
    except Exception as exc:  # noqa: BLE001 - network is not a build failure
        print(f"note: published Agent releases could not be read ({exc}); the format floor still applies")
        return ""
    best = ""
    for item in releases if isinstance(releases, list) else []:
        if item.get("draft") or item.get("prerelease"):
            continue
        match = re.fullmatch(r"agent-v([0-9]+\.[0-9]+\.[0-9]+)", str(item.get("tag_name") or ""))
        if match and as_version(match.group(1)) > as_version(best):
            best = match.group(1)
    return best


def validate_bundled_agent(allow_skew: bool = False) -> None:
    """Refuse to ship a verifier older than the Agent customers are installing."""
    version = agent_version_of(AGENT_SOURCE)
    if not version:
        raise BuildError(
            f"{AGENT_SOURCE.name} carries no readable AGENT_VERSION; the dashboard bundles this file as "
            "its licence verifier and cannot ship unchecked"
        )
    if as_version(version) < as_version(AGENT_FORMAT_FLOOR):
        raise BuildError(
            f"the bundled licence verifier is Agent {version}, older than the {AGENT_FORMAT_FLOOR} key-format "
            "floor. It cannot open the device key a newer Agent seals, so it would report LEASE_TAMPERED and "
            "lock machines whose licence is active. Update Agent/mapsim_license_agent.py first."
        )
    latest = published_agent_version()
    if latest and as_version(version) < as_version(latest):
        detail = (
            f"Agent {latest} is published while this build bundles Agent {version}: a machine that already "
            "installed the newer Agent holds a key this verifier may not read."
        )
        if not allow_skew:
            raise BuildError("bundled licence verifier is behind the published Agent. " + detail + " Rebuild from the current Agent, or pass --allow-agent-skew to ship it deliberately.")
        print(f"warning: bundled licence verifier is behind the published Agent. {detail}")
    print(f"licence verifier: Agent {version} bundled (key-format floor {AGENT_FORMAT_FLOOR}, newest published Agent {latest or 'unknown'})")


def snapshot_hashes(source: Path, license_free: bool = False) -> dict[str, str]:
    hashes = {
        str(path.relative_to(source)): sha256_file(path)
        for path in source_manifest(source, license_free)
    }
    if not license_free:
        hashes["Agent/" + AGENT_FILE] = sha256_file(AGENT_SOURCE)
    return hashes


def is_allowed_asset(path: Path, allowed: set[str]) -> bool:
    if path.name.startswith("."):
        return False
    if BANNED_PATTERN.search(path.name):
        return False
    return path.suffix.lower() in allowed


def copy_whitelist(source: Path, stage: Path, license_free: bool = False) -> None:
    stage.mkdir(parents=True, exist_ok=True)

    for name in SOURCE_FILES:
        shutil.copy2(source / name, stage / name)
    if not license_free:
        shutil.copy2(source / LICENSE_FILE, stage / LICENSE_FILE)
        shutil.copy2(AGENT_SOURCE, stage / AGENT_FILE)
    shutil.copy2(ENTRY_FILE, stage / "entry.py")

    for name, allowed in (("web", WEB_EXTENSIONS), ("Logo", LOGO_EXTENSIONS)):
        folder = source / name
        for path in sorted(folder.rglob("*")):
            if not path.is_file() or not is_allowed_asset(path, allowed):
                continue
            target = stage / name / path.relative_to(folder)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)

    runtime = stage / "runtime"
    runtime.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source / "runtime" / "candles_sampled.json", runtime / "candles_sampled.json")

    analyzer_src = source / ANALYZER_DIR
    for path in sorted(analyzer_src.rglob("*.py")):
        if "__pycache__" in path.parts:
            continue
        target = stage / ANALYZER_DIR / path.relative_to(analyzer_src)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)


def assert_clean(folder: Path) -> None:
    leaked = [
        str(path.relative_to(folder))
        for path in folder.rglob("*")
        if path.is_file() and BANNED_PATTERN.search(path.name)
    ]
    if leaked:
        raise BuildError("refusing to continue, excluded files reached the build folder: " + ", ".join(sorted(leaked)))


def secret_values(source: Path) -> list[bytes]:
    values: list[str] = []
    secrets_file = source / "sftp.evd"
    if secrets_file.is_file():
        for raw in secrets_file.read_text(encoding="utf-8-sig", errors="ignore").splitlines():
            line = raw.strip()
            if not line or line.startswith(("#", ";", "//")):
                continue
            if line.lower().startswith("export "):
                line = line[7:].strip()
            if "=" not in line:
                continue
            key, value = line.split("=", 1)
            value = value.strip().strip("\"'")
            if key.strip().lower() in SECRET_KEYS and len(value) >= 6:
                values.append(value)
    for key in ("MAPSIM_SFTP_PASSWORD", "SFTP_PASSWORD"):
        value = os.environ.get(key)
        if value and len(value) >= 6:
            values.append(value)
    encoded: list[bytes] = []
    for value in values:
        encoded.append(value.encode("utf-8"))
        encoded.append(value.encode("utf-16-le"))
    return encoded


def scan_artifact(artifact: Path, needles: list[bytes]) -> None:
    if not needles:
        return
    targets = [artifact] if artifact.is_file() else [p for p in artifact.rglob("*") if p.is_file()]
    for path in targets:
        payload = path.read_bytes()
        for needle in needles:
            if needle in payload:
                raise BuildError(
                    "the built artifact contains a secret value; refusing to keep it "
                    f"({path.name}, value redacted). Delete the output and call the maintainer."
                )


def resolve_artifact(dist: Path, name: str) -> tuple[Path, Path]:
    if sys.platform == "darwin":
        bundle = dist / f"{name}.app"
        executable = bundle / "Contents" / "MacOS" / name
        if bundle.is_dir() and executable.is_file():
            return bundle, executable
    if os.name == "nt":
        executable = dist / f"{name}.exe"
        if executable.is_file():
            return executable, executable
    executable = dist / name
    if executable.is_file():
        return executable, executable
    raise BuildError(f"build finished but no artifact was found in {dist}")


def run_pyinstaller(source: Path, stage: Path, dist: Path, work: Path, name: str, console: bool, icon: Path | None, license_free: bool = False) -> None:
    separator = os.pathsep
    command = [
        sys.executable,
        "-m",
        "PyInstaller",
        "--noconfirm",
        "--clean",
        "--onefile",
        "--name",
        name,
        "--distpath",
        str(dist),
        "--workpath",
        str(work),
        "--specpath",
        str(work),
        "--paths",
        str(stage),
        "--hidden-import",
        "paramiko",
        "--hidden-import",
        "certifi",
        "--hidden-import",
        "tzdata",
        "--hidden-import",
        "cryptography",
        "--collect-submodules",
        "cryptography",
        "--collect-data",
        "cryptography",
        "--collect-binaries",
        "cryptography",
        "--collect-submodules",
        "paramiko",
        "--collect-submodules",
        "analyzer",
        "--collect-data",
        "certifi",
        "--collect-data",
        "tzdata",
        "--add-data",
        f"{stage / 'web'}{separator}web",
        "--add-data",
        f"{stage / 'Logo'}{separator}Logo",
        "--add-data",
        f"{stage / 'runtime' / 'candles_sampled.json'}{separator}runtime",
    ]
    if not license_free:
        # lease_gate loads the Agent from a file beside itself at runtime;
        # bundling it as data keeps that lookup working inside the one-file build.
        command.extend(["--add-data", f"{stage / AGENT_FILE}{separator}."])
    if not console:
        command.append("--windowed")
    if icon is not None:
        command.extend(["--icon", str(icon)])
    identity = os.environ.get("MAPSIM_CODESIGN_IDENTITY", "").strip()
    if identity:
        command.extend(["--codesign-identity", identity])
    command.append(str(stage / "entry.py"))

    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    print("running:", " ".join(command))
    subprocess.run(command, check=True, env=env)


def main() -> int:
    parser = argparse.ArgumentParser(description="Package the read-only Mapsim dashboard as a standalone app.")
    parser.add_argument("--source", required=True, help="path to the private dashboard source folder")
    parser.add_argument("--out", default=str(HERE / "dist"), help="output folder (default: ./dist)")
    parser.add_argument("--name", default="MapsimDashboard", help="artifact name")
    parser.add_argument("--license-free", action="store_true", help="build the license-free variant (no lease_gate.py, no licence Agent)")
    parser.add_argument("--console", action="store_true", help="keep the console window (debugging only)")
    parser.add_argument("--icon", default=None, help="optional .ico/.icns/.png icon")
    parser.add_argument("--keep-stage", action="store_true", help="keep the staging folder for inspection")
    parser.add_argument("--skip-secret-scan", action="store_true", help="skip scanning the binary for sftp.evd values")
    parser.add_argument(
        "--allow-agent-skew",
        action="store_true",
        help="ship even if a newer License Agent is published (the key-format floor is still enforced)",
    )
    args = parser.parse_args()

    if shutil.which("pyinstaller") is None:
        try:
            import PyInstaller  # noqa: F401
        except ImportError as exc:
            raise BuildError("PyInstaller is not installed; run: python -m pip install -r requirements-build.txt") from exc

    source = Path(args.source).expanduser().resolve()
    dist = Path(args.out).expanduser().resolve()
    build_root = HERE / ".build"
    stage = build_root / "stage"
    work = build_root / "work"

    license_free = args.license_free
    validate_source(source, license_free)
    if not license_free:
        validate_bundled_agent(allow_skew=args.allow_agent_skew)
    before = snapshot_hashes(source, license_free)

    if (source / "sftp.evd").exists():
        print("note: sftp.evd is present in the source and will NOT be bundled")
    if (source / "runtime" / "snapshot.json").exists():
        print("note: runtime/snapshot.json is live data and will NOT be bundled")

    shutil.rmtree(build_root, ignore_errors=True)
    dist.mkdir(parents=True, exist_ok=True)

    try:
        copy_whitelist(source, stage, license_free)
        assert_clean(stage)
        print(f"staged {sum(1 for _ in stage.rglob('*') if _.is_file())} files in {stage}")

        icon = Path(args.icon).expanduser().resolve() if args.icon else source / "Logo" / "app_icon.png"
        if not icon.is_file():
            print(f"note: icon not found at {icon}; building with the default icon")
            icon = None

        run_pyinstaller(source, stage, dist, work, args.name, args.console, icon, license_free)

        artifact, executable = resolve_artifact(dist, args.name)
        assert_clean(artifact if artifact.is_dir() else dist)
        if not args.skip_secret_scan:
            scan_artifact(artifact, secret_values(source))
            print("secret scan: no credential values found in the artifact")

        digest = sha256_file(executable)
        (dist / "SHA256SUMS").write_text(f"{digest}  {executable.name}\n", encoding="utf-8")

        after = snapshot_hashes(source, license_free)
        if before != after:
            changed = sorted(name for name in before if before[name] != after.get(name))
            raise BuildError("source files changed during the build: " + ", ".join(changed))
        print("source check: all whitelisted source files are byte-identical")

        print(f"built: {artifact}")
        print(f"sha256: {digest}")
        return 0
    finally:
        if not args.keep_stage:
            shutil.rmtree(build_root, ignore_errors=True)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BuildError as error:
        print(f"build failed: {error}", file=sys.stderr)
        raise SystemExit(1)
    except subprocess.CalledProcessError as error:
        print(f"PyInstaller failed with exit code {error.returncode}", file=sys.stderr)
        raise SystemExit(error.returncode or 1)
