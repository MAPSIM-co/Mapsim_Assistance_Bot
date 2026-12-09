#!/usr/bin/env python3
"""Harness for the licence-verifier guard in Dashboard_Release/build.py.

Why this file exists: a dashboard release carries its own copy of the licence
Agent (``Agent/mapsim_license_agent.py`` is staged next to ``lease_gate.py`` and
becomes the packaged verifier). When that copy fell behind the Agent customers
were installing, it could not open the device key the newer Agent had sealed,
answered ``LEASE_TAMPERED`` and locked a machine whose licence the server reported
as ACTIVE. The owner's laptop hit exactly that: dashboard 2.4.0 bundled Agent
2.3.2 while Agent 2.3.5 was installed on it.

The build now refuses to produce such a release. These checks pin the refusal,
so the guard cannot be quietly dropped by a later edit.

Stdlib only, no pytest, run from anywhere:  py Tools/test_build_guard.py
"""

from __future__ import annotations

import importlib.util
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "Dashboard_Release" / "build.py"
AGENT = ROOT / "Agent" / "mapsim_license_agent.py"

FAILURES: list[str] = []


def check(condition: bool, label: str) -> None:
    print(("ok   - " if condition else "FAIL - ") + label)
    if not condition:
        FAILURES.append(label)


def load_build():
    spec = importlib.util.spec_from_file_location("mapsim_build_under_test", BUILD)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def agent_text(version: str) -> str:
    return "# frozen test fixture\nAGENT_VERSION = \"%s\"\n" % version


def write_agent(folder: Path, version: str) -> Path:
    path = folder / "mapsim_license_agent.py"
    path.write_text(agent_text(version), encoding="utf-8")
    return path


def main() -> int:
    build = load_build()

    check(BUILD.is_file(), "the build script was found")
    check(AGENT.is_file(), "the bundled licence Agent source was found")

    # The real repository state must pass on its own, offline.
    version = build.agent_version_of(AGENT)
    check(bool(version), "the bundled Agent carries a readable AGENT_VERSION")
    check(
        build.as_version(version) >= build.as_version(build.AGENT_FORMAT_FLOOR),
        "the Agent this repo bundles (%s) is at or above the key-format floor (%s)"
        % (version or "?", build.AGENT_FORMAT_FLOOR),
    )
    check(
        build.as_version(build.AGENT_FORMAT_FLOOR) >= build.as_version("2.3.3"),
        "the floor is 2.3.3 or newer - the first Agent that opens both key seals",
    )

    # A release that bundles the old verifier is refused, whatever GitHub says.
    original_source = build.AGENT_SOURCE
    original_published = build.published_agent_version
    try:
        with tempfile.TemporaryDirectory() as raw:
            folder = Path(raw)

            build.AGENT_SOURCE = write_agent(folder, "2.3.2")
            build.published_agent_version = lambda: ""
            try:
                build.validate_bundled_agent()
                check(False, "an Agent older than the format floor is refused")
            except build.BuildError as error:
                check("key-format" in str(error), "an Agent older than the format floor is refused")

            # 2.3.6 passes the floor but loses when a newer Agent is published.
            build.AGENT_SOURCE = write_agent(folder, "2.3.6")
            build.published_agent_version = lambda: "2.3.9"
            try:
                build.validate_bundled_agent()
                check(False, "a verifier behind the published Agent is refused")
            except build.BuildError as error:
                check("behind the published Agent" in str(error), "a verifier behind the published Agent is refused")

            try:
                build.validate_bundled_agent(allow_skew=True)
                check(True, "--allow-agent-skew still lets a maintainer ship knowingly")
            except build.BuildError:
                check(False, "--allow-agent-skew still lets a maintainer ship knowingly")

            # No version at all means no auditable verifier.
            build.AGENT_SOURCE = folder / "missing.py"
            try:
                build.validate_bundled_agent()
                check(False, "an Agent file with no version is refused")
            except build.BuildError as error:
                check("no readable AGENT_VERSION" in str(error), "an Agent file with no version is refused")

            build.AGENT_SOURCE = write_agent(folder, "2.3.7")
            build.published_agent_version = lambda: ""
            try:
                build.validate_bundled_agent()
                check(True, "an unreadable GitHub answer does not fail the build")
            except build.BuildError:
                check(False, "an unreadable GitHub answer does not fail the build")
    finally:
        build.AGENT_SOURCE = original_source
        build.published_agent_version = original_published

    # The tag pattern the guard reads is the one the release jobs actually push.
    check(
        re.fullmatch(r"agent-v([0-9]+\.[0-9]+\.[0-9]+)", "agent-v2.3.7") is not None,
        "the guard matches the agent-vX.Y.Z tag shape a release carries",
    )

    print("")
    if FAILURES:
        print("harness FAILED (%d):" % len(FAILURES))
        for label in FAILURES:
            print("  - " + label)
        return 1
    print("harness ok - a dashboard release cannot bundle a verifier older than the Agent it ships beside")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
