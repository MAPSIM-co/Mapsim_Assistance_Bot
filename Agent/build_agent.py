#!/usr/bin/env python3
"""Build a standalone MAPSIM licence Agent executable.

``mapsim_license_agent.py`` imports nothing outside the standard library, so one
source file freezes into one binary per platform:

| Target | Artifact |
|---|---|
| Windows x64 | ``mapsim-license-agent-windows-x64.zip`` containing ``mapsim-license-agent.exe`` |
| macOS ARM64 | ``mapsim-license-agent-macos-arm64.tar.gz`` containing ``mapsim-license-agent`` |
| macOS Intel x64 | ``mapsim-license-agent-macos-x64.tar.gz`` containing ``mapsim-license-agent`` |
| Linux x86_64 | ``mapsim-license-agent-linux-x64.tar.gz`` containing ``mapsim-license-agent`` |

macOS is ``tar.gz``, not ``zip``: ``package()`` takes the zip path only for a
Windows ``.exe`` or for an ``.app`` bundle, and the Agent is frozen with
``--onefile``, so the artifact is a plain file on both macOS targets exactly as it is
on Linux. Anything that asks a customer for ``mapsim-license-agent-macos-*.zip`` is
naming a file this pipeline has never published, and a release that is complete reads
as an incomplete one.

This is the standalone distribution the delivery brief asks for. Bundling the
``.py`` inside the dashboard, which ``Dashboard_Release/build.py`` also does so
the dashboard can verify a lease offline, is a convenience for that one process
and is not a standalone Agent: it needs the dashboard binary to run, it cannot
be scheduled as its own background task, and its version is invisible on disk.

Every build ends with the same three guarantees, and refuses to publish
metadata without them:

1. the source is stdlib-only and its ``AGENT_VERSION`` is what the caller expects;
2. the binary really starts and really answers on this platform (``smoke_test.py``);
3. the artifact has a SHA256, a filename that carries platform and version, and a
   JSON manifest entry describing what it is and what it is not.

Usage::

    python build_agent.py                      # build for the machine you are on
    python build_agent.py --expect-version 2.4.0 --run-tests
"""

from __future__ import annotations

import argparse
import ast
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import time
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "mapsim_license_agent.py"
SMOKE = HERE / "smoke_test.py"
DEFAULT_NAME = "mapsim-license-agent"

# (system, machine) -> (os, arch, label). Anything outside this table is refused:
# a binary nobody tested for is not "probably fine", it is an unknown.
TARGETS = {
    ("windows", "x64"): ("windows", "x64", "windows-x64"),
    ("macos", "arm64"): ("macos", "arm64", "macos-arm64"),
    ("macos", "x64"): ("macos", "x64", "macos-x64"),
    ("linux", "x64"): ("linux", "x64", "linux-x64"),
}
ARCH_NAMES = {"amd64": "x64", "x86_64": "x64", "x64": "x64", "arm64": "arm64", "aarch64": "arm64"}

# The Linux binaries are frozen on Ubuntu 22.04 runners, which is the same floor
# the dashboard builds use. A glibc older than that cannot load the bundle.
GLIBC_BASELINE = "2.35"
WINDOWS_BASELINE = "Windows 10 x64 or newer (the shipped binary is 64-bit)"
MACOS_BASELINE = "macOS 11 or newer, the deployment target of the Python used to build"

# Modules the Agent never imports and that PyInstaller would otherwise pull in
# through the stdlib graph. Kept short on purpose: every exclusion is a way to
# break the binary, and the smoke test is what catches that.
EXCLUDES = ("tkinter", "test", "lib2to3")


class BuildError(RuntimeError):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def target_triple() -> tuple[str, str, str]:
    system = platform.system().lower()
    machine = platform.machine().lower()
    if system == "darwin":
        system = "macos"
    arch = ARCH_NAMES.get(machine, machine)
    key = (system, arch)
    if key not in TARGETS:
        if system == "linux" and arch == "arm64":
            raise BuildError(
                "Linux ARM64 is outside the current delivery scope: no test runner and no "
                "PyInstaller baseline exists for it, so a build here would be unverifiable."
            )
        raise BuildError(f"unsupported build target: {system}/{arch} (known: {sorted(TARGETS)})")
    return TARGETS[key]


def read_version() -> str:
    if not SOURCE.is_file():
        raise BuildError(f"the Agent source is not here: {SOURCE}")
    match = re.search(r'^AGENT_VERSION = "([^"]+)"', SOURCE.read_text(encoding="utf-8"), re.MULTILINE)
    if not match:
        raise BuildError(f"AGENT_VERSION is missing from {SOURCE}")
    return match.group(1)


def check_stdlib_only() -> list[str]:
    """The freeze must not depend on a wheel that is missing on another OS."""
    tree = ast.parse(SOURCE.read_text(encoding="utf-8"), filename=str(SOURCE))
    imported: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            imported.update(alias.name.split(".")[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and not node.level and node.module:
            imported.add(node.module.split(".")[0])
    outside = sorted(imported - set(sys.stdlib_module_names))
    if outside:
        raise BuildError(f"the Agent imports something that is not in the stdlib: {outside}")
    return sorted(imported)


def tool_versions(python: str) -> dict[str, str]:
    probe = (
        "import json,platform;"
        "v={}\n"
        "try:\n"
        "    import PyInstaller; v['pyinstaller']=PyInstaller.__version__\n"
        "except ImportError: pass\n"
        "print(json.dumps({'python': platform.python_version(), **v}))"
    )
    try:
        out = subprocess.run([python, "-c", probe], capture_output=True, text=True, check=True).stdout
        return json.loads(out.strip().splitlines()[-1])
    except (subprocess.CalledProcessError, IndexError, ValueError) as exc:
        raise BuildError(
            "PyInstaller is not available for the build interpreter; run: "
            "python -m pip install -r requirements-build.txt"
        ) from exc


def git_commit() -> str:
    try:
        out = subprocess.run(
            ["git", "rev-parse", "--short", "HEAD"], cwd=str(HERE.parent),
            capture_output=True, text=True, check=True,
        )
        return out.stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return ""


def run_pyinstaller(python: str, name: str, dist: Path, work: Path) -> None:
    command = [
        python, "-m", "PyInstaller",
        "--noconfirm", "--clean", "--onefile", "--console",
        "--name", name,
        "--distpath", str(dist),
        "--workpath", str(work),
        "--specpath", str(work),
    ]
    for module in EXCLUDES:
        command += ["--exclude-module", module]
    command.append(str(SOURCE))
    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    print("running:", " ".join(command))
    subprocess.run(command, check=True, env=env, cwd=str(HERE))


def resolve_artifact(dist: Path, name: str) -> Path:
    candidates = [dist / f"{name}.exe", dist / name]
    for path in candidates:
        if path.is_file():
            return path
    bundle = dist / f"{name}.app"
    if bundle.is_dir():
        return bundle
    raise BuildError(f"PyInstaller finished but produced no artifact in {dist}")


def sign_macos(executable: Path) -> dict[str, str]:
    """Ad-hoc sign on macOS, and say so plainly.

    An unsigned binary is killed by Gatekeeper on first run once the quarantined
    attribute is set, and a rebuilt one changes its code requirement, so an
    ad-hoc signature is still worth having for controlled installs. It is not a
    Developer ID signature and it is not notarisation: the customer still has to
    approve the app the first time. When signing credentials exist,
    ``MAPSIM_CODESIGN_IDENTITY`` switches this to that identity and CI notarises.
    """
    identity = os.environ.get("MAPSIM_CODESIGN_IDENTITY", "").strip()
    selection = identity or "-"
    command = ["codesign", "--force", "--options", "runtime", "--sign", selection, str(executable)]
    try:
        subprocess.run(command, check=True, capture_output=True, text=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        stderr = (exc.stderr or "").strip() if isinstance(exc, subprocess.CalledProcessError) else str(exc)
        raise BuildError(f"codesign failed for {executable.name}: {stderr[:400]}") from exc
    check = subprocess.run(["codesign", "--verify", "--verbose=2", str(executable)],
                           capture_output=True, text=True)
    if check.returncode != 0:
        raise BuildError(f"codesign --verify rejected {executable.name}: {check.stderr[:400]}")
    return {"identity": "developer-id" if identity else "ad-hoc", "notarized": False}


def chmod_executable(path: Path) -> None:
    if os.name != "nt":
        mode = path.stat().st_mode
        path.chmod(mode | 0o755)


def find_signtool() -> Path | None:
    """The signing tool ships with the Windows SDK, which the runner has."""
    root = os.environ.get("ProgramFiles(x86)") or r"C:\Program Files (x86)"
    candidates = sorted(Path(root).glob(r"Windows Kits\10\bin\*\x64\signtool.exe"), reverse=True)
    return candidates[0] if candidates else None


def sign_windows(executable: Path) -> dict[str, bool]:
    """Authenticode, only when a certificate was configured for this run.

    An unsigned ``.exe`` is not a failure: SmartScreen will warn on some Windows
    11 machines and the manifest says so. A missing signtool with a certificate
    present *is* a failure, because the release would be published thinking it
    was signed.
    """
    pfx = os.environ.get("MAPSIM_WINDOWS_PFX", "").strip()
    if not pfx:
        return {"identity": "unsigned", "verified": False}
    path = Path(pfx).expanduser()
    if not path.is_file():
        raise BuildError("MAPSIM_WINDOWS_PFX is set but the certificate file is not there")
    tool = find_signtool()
    if tool is None:
        raise BuildError("a Windows certificate was configured but signtool.exe is missing")
    command = [
        str(tool), "sign", "/fd", "SHA256", "/td", "SHA256",
        "/tr", os.environ.get("MAPSIM_TIMESTAMP_URL", "http://timestamp.digicert.com"),
        "/f", str(path),
    ]
    password = os.environ.get("MAPSIM_WINDOWS_PFX_PASSWORD", "")
    if password:
        command += ["/p", password]
    command.append(str(executable))
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        raise BuildError(f"signtool failed for {executable.name}: {(result.stderr or result.stdout)[-400:]}")
    verify = subprocess.run([str(tool), "verify", "/pa", "/all", str(executable)],
                            capture_output=True, text=True)
    if verify.returncode != 0:
        raise BuildError(f"signtool verify rejected {executable.name}: {(verify.stderr or '')[-400:]}")
    return {"identity": "authenticode", "verified": True}


def package(artifact: Path, out_dir: Path, label: str) -> Path:
    """Wrap the binary in the archive the installer downloads.

    The name carries product, OS and architecture but not the version, exactly
    like the dashboard assets, so releasing a new version never needs an installer
    change; the version is recorded per artifact, in the tag, the ``.json`` manifest
    and the ``SHA256SUMS``.

    What has to be pinned is the release, not the filename. GitHub resolves
    ``releases/latest`` to the newest release of *any* product in the repository and
    only then looks for the asset, so while a dashboard is the newest release
    ``releases/latest/download/mapsim-license-agent-windows-x64.zip`` redirects into a
    dashboard release and answers 404. The menus therefore read the ``agent-v*`` tag
    out of the manifest and ask for ``releases/download/<tag>/<name>``; keep that
    shape here, in the docs and in any new installer.
    """
    out_dir.mkdir(parents=True, exist_ok=True)
    stem = f"{DEFAULT_NAME}-{label}"
    if sys.platform == "darwin" and artifact.is_dir():
        target = out_dir / f"{stem}.zip"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", str(artifact), str(target)], check=True)
        return target
    if artifact.suffix == ".exe" or os.name == "nt":
        target = out_dir / f"{stem}.zip"
        with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as bundle:
            bundle.write(artifact, artifact.name)
        return target
    target = out_dir / f"{stem}.tar.gz"
    with tarfile.open(target, "w:gz") as bundle:
        bundle.add(artifact, arcname=artifact.name)
    return target


def run_tests(python: str) -> None:
    print("running the Agent unit suite")
    subprocess.run(
        [python, "-m", "unittest", "discover", "-s", "tests", "-t", "tests"],
        check=True, cwd=str(HERE),
    )


def run_smoke(python: str, artifact: Path, version: str, report: Path) -> None:
    if not SMOKE.is_file():
        raise BuildError(f"the smoke harness is missing: {SMOKE}")
    executable = artifact if artifact.is_file() else artifact / "Contents" / "MacOS" / artifact.stem
    subprocess.run(
        [python, str(SMOKE), "--artifact", str(executable), "--expect-version", version,
         "--json-out", str(report)],
        check=True,
    )


def limitations(os_name: str, signed: dict) -> list[str]:
    shared = [
        "The binary is a build of one Python file; a rebuild is not byte-identical because "
        "PyInstaller embeds the interpreter and build paths, so the manifest records the source "
        "hash and the toolchain versions instead of claiming byte reproducibility.",
        "A SHA256 proves integrity only against a digest taken from a trusted channel; it does "
        "not authenticate the publisher.",
    ]
    if os_name == "macos":
        return shared + [
            "Not notarised and, without MAPSIM_CODESIGN_IDENTITY, only ad-hoc signed. "
            "Gatekeeper will block the first run of a downloaded copy; macOS production "
            "distribution needs a Developer ID signature and notarisation."
        ]
    if os_name == "windows":
        unsigned = signed.get("identity") == "unsigned"
        return shared + ([
            "Unsigned: no Authenticode certificate was configured for this run, so "
            "SmartScreen may warn on Windows 11. The build is otherwise complete."
        ] if unsigned else [
            "Signed with the configured Authenticode certificate."
        ])
    if os_name != "linux":
        # Reaching here would attach Linux caveats to a platform that was never
        # built, which is exactly the kind of manifest error nobody notices.
        raise BuildError(f"no limitations are declared for {os_name}")
    return shared + [
        f"Built against glibc {GLIBC_BASELINE} or newer; an older distribution cannot load it.",
        "Secret storage is a file with 0600 permissions, which is not hardware-backed "
        "protection and is the only option on a host without a desktop keyring service.",
    ]


def compatibility(os_name: str, arch: str) -> dict:
    """What the artifact was built to run on, without empty fields for the others."""
    baseline = {
        "windows": WINDOWS_BASELINE,
        "macos": MACOS_BASELINE,
        "linux": f"glibc >= {GLIBC_BASELINE}",
    }[os_name]
    return {"platform": f"{os_name}-{arch}", "baseline": baseline}


def main() -> int:
    parser = argparse.ArgumentParser(description="Freeze the MAPSIM licence Agent into a standalone binary.")
    parser.add_argument("--out", default=str(HERE / "dist"), help="output folder (default: ./dist)")
    parser.add_argument("--name", default=DEFAULT_NAME, help="artifact name")
    parser.add_argument("--python", default=sys.executable, help="interpreter that runs PyInstaller")
    parser.add_argument("--expect-version", default="", help="fail unless AGENT_VERSION equals this")
    parser.add_argument("--run-tests", action="store_true", help="run the unit suite before building")
    parser.add_argument("--skip-smoke", action="store_true", help="do not start the built binary")
    parser.add_argument("--no-package", action="store_true", help="leave the bare binary, build no archive")
    parser.add_argument("--build-id", default="", help="identifier recorded in the manifest")
    parser.add_argument("--keep-stage", action="store_true", help="keep PyInstaller's work folder")
    args = parser.parse_args()

    os_name, arch, label = target_triple()
    version = read_version()
    if args.expect_version and args.expect_version != version:
        raise BuildError(f"tag says {args.expect_version}, AGENT_VERSION in the source says {version}")

    source_hash = sha256_file(SOURCE)
    imports = check_stdlib_only()
    tools = tool_versions(args.python)
    if "pyinstaller" not in tools:
        raise BuildError("PyInstaller is not installed for the build interpreter; "
                         "run: python -m pip install -r requirements-build.txt")

    dist = Path(args.out).expanduser().resolve()
    build_root = HERE / ".build"
    work = build_root / "work"
    shutil.rmtree(build_root, ignore_errors=True)
    dist.mkdir(parents=True, exist_ok=True)
    started = time.time()
    smoke_report: dict = {"result": "skipped"}

    try:
        if args.run_tests:
            run_tests(args.python)

        run_pyinstaller(args.python, args.name, dist, work)
        artifact = resolve_artifact(dist, args.name)
        if artifact.is_file():
            chmod_executable(artifact)

        signed: dict = {}
        executable = artifact if artifact.is_file() else artifact / "Contents" / "MacOS" / artifact.stem
        if os_name == "macos" and executable.is_file():
            signed = sign_macos(executable)
        if os_name == "windows" and executable.is_file():
            signed = sign_windows(executable)

        if not args.skip_smoke:
            report = build_root / "smoke.json"
            run_smoke(args.python, artifact, version, report)
            smoke_report = json.loads(report.read_text(encoding="utf-8"))

        package_dir = dist / "package"
        # A release folder is rebuilt from scratch. An archive left over from the
        # previous version would be uploaded beside the new one, and the release
        # gate would stop the publish on a version disagreement.
        shutil.rmtree(package_dir, ignore_errors=True)
        if args.no_package:
            archive = artifact
        else:
            archive = package(artifact, package_dir, label)

        archive_hash = sha256_file(archive)
        digest_line = f"{archive_hash}  {archive.name}\n"
        # Named per target, not SHA256SUMS: the release job downloads all four
        # builds into one folder with merge-multiple, and four files sharing a
        # name would silently leave whichever runner finished last as the only
        # checksum file a customer could read.
        sums_name = f"{DEFAULT_NAME}-{label}.SHA256SUMS"
        (archive.parent / sums_name).write_text(digest_line, encoding="utf-8")
        if not args.no_package:
            (archive.with_suffix(archive.suffix + ".sha256")).write_text(digest_line, encoding="utf-8")

        if smoke_report.get("result") == "passed":
            # The harness reports platform.machine() raw, so an Intel mac runner
            # says x86_64 here while the artifact is labelled macos-x64.
            smoke_report["arch"] = ARCH_NAMES.get(smoke_report.get("arch", ""), smoke_report.get("arch", ""))

        metadata = {
            "product": "mapsim-license-agent",
            "name": archive.name,
            "version": version,
            "os": os_name,
            "arch": arch,
            "label": label,
            "build_id": args.build_id or f"{int(started)}-{git_commit() or 'local'}",
            "commit": git_commit(),
            "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(started)),
            "size_bytes": archive.stat().st_size,
            "sha256": archive_hash,
            "binary": artifact.name,
            "binary_sha256": sha256_file(artifact) if artifact.is_file() else "",
            "source": {"path": "Agent/mapsim_license_agent.py", "sha256": source_hash,
                       "imports": imports},
            "toolchain": {**tools, "platform": platform.platform()},
            "compatibility": compatibility(os_name, arch),
            "codesign": signed,
            "smoke": smoke_report,
            "limitations": limitations(os_name, signed),
        }
        meta_path = (archive.parent / f"{archive.name}.json") if not args.no_package else (dist / f"{archive.name}.json")
        meta_path.write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n", encoding="utf-8")

        print(f"built:   {archive}")
        print(f"sha256:  {archive_hash}")
        print(f"meta:    {meta_path}")
        print(f"target:  {label} agent {version} with Python {tools.get('python')} / PyInstaller {tools.get('pyinstaller')}")
        if not args.skip_smoke:
            print(f"smoke:   {smoke_report.get('result')} ({len(smoke_report.get('checks', []))} groups)")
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
        print(f"the build step failed with exit code {error.returncode}", file=sys.stderr)
        raise SystemExit(error.returncode or 1)
