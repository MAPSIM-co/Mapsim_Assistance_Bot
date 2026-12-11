# Building the standalone licence Agent

`mapsim-license-agent` is shipped as **one executable per platform**. It is not
the `.py` file, and it is not the copy of the `.py` file that the Dashboard
bundles so it can re-check a lease offline. A customer machine has no Python:
macOS stopped shipping one, Windows never had one, and Linux distributions
disagree about which one is there. If the Agent cannot be started on its own,
the installation is not finished, whatever the installer reported.

Everything below runs from this folder.

```powershell
python -m pip install -r requirements-build.txt
python build_agent.py --expect-version 2.4.0
```

A dashboard release bundles a copy of this file as its offline licence verifier and
freezes it, so `Dashboard_Release/build.py` refuses to ship a build whose bundled Agent
sits below the key-format floor (**2.3.3**, the first Agent that opens both device-key
seals) or behind the newest published `agent-vX.Y.Z`. Publishing an Agent without
publishing a matching dashboard build leaves exactly that gap open on a customer machine
until the next build; releasing the two together closes it.

## What the build script refuses to do

`build_agent.py` fails rather than produce something questionable:

| Check | Failure means |
|---|---|
| `AGENT_VERSION` equals `--expect-version` | the tag and the source disagree, so `--version` on a customer machine would contradict the release page |
| every import is in `sys.stdlib_module_names` | a third-party dependency crept in, which makes the freeze non-stdlib and the bundle bigger and platform-sensitive |
| PyInstaller is importable | the build machine was never prepared |
| the smoke test exits zero | the binary exists but does not behave (see below) |
| the platform is one of the four targets | Linux ARM64 is not in scope for this product |

## The four targets

| Target | Built on | Archive |
|---|---|---|
| `windows-x64` | Windows 10/11 x64 | `mapsim-license-agent-windows-x64.zip` |
| `macos-arm64` | Apple silicon | `mapsim-license-agent-macos-arm64.tar.gz` |
| `macos-x64` | Intel | `mapsim-license-agent-macos-x64.tar.gz` |
| `linux-x64` | Ubuntu 22.04 | `mapsim-license-agent-linux-x64.tar.gz` |

Each archive holds the single executable, nothing else: no Python, no source,
no folder of DLLs. On macOS and Linux it is stored with mode `0755`, so
extracting it is enough to run it. `package()` also knows how to zip a
`mapsim-license-agent.app` bundle, which only appears if the build ever moves
to `--windowed`; the shipped Agent is a console program.

A binary is only valid for the OS that produced it. Cross-compiling with
PyInstaller is not supported, so `macos-arm64` cannot be built on Windows and
`linux-x64` cannot be built on macOS. Locally you get the one row that matches
your machine; the four-row matrix is what CI runs.

The archive name has no version in it, on purpose, exactly like the Dashboard
assets: a version baked into the filename would need an installer change at every
release. The version is recorded in the release tag, in the per-artifact `.json`,
and in the manifest.

The thing that must be pinned is the **release**, not the name.
`releases/latest` is the newest release of *any* product in this repository, and
GitHub redirects `releases/latest/download/<name>` there before it checks that the
asset exists, so an Agent link through `latest` answers 404 for as long as a
dashboard is the newer release. The menus read the tag out of the manifest and
request `releases/download/agent-vX.Y.Z/<name>`; keep that shape in every installer,
document and shop link.

## What the smoke test proves

`smoke_test.py` starts the **frozen binary**, never the source, with an empty
state folder and an unreachable API (`http://127.0.0.1:9`). Nine groups:

1. `--version` answers with the version it was built from
2. `--help` registers all nine commands
3. `device-info` produces a fingerprint and a `dev-<16 hex>` id, and names the OS and CPU of the machine it runs on
4. `verify --json` on an empty machine answers `NO_LEASE`, refuses entries, **keeps management rights** (invariant I-3)
5. `status` prints the fields the menus parse, and reports no terminals
6. `activate` refuses a blank and a malformed serial without writing a lease
7. `activate` against an unreachable server exits 13 with `error=NETWORK` and no traceback
8. the serial probe appears in no file the Agent wrote — log, `device.json`, sealed key
9. `uninstall` removes the lease, the keyring, the device key in every shape and the log, **keeps** `device.json` with the same `device_id` — because a machine that forgot its id cannot re-activate its own licence — and still answers `NO_LEASE` while holding management rights

What it does **not** prove: a real lease against the real API, a background
scheduler, or hardware-backed secret storage. Those need the licence server and
the platform keychains, and are covered by the Agent's own unit suite and by the
owner's live test.

## Outputs

Into `dist/package/`:

| File | Purpose |
|---|---|
| `mapsim-license-agent-<label>.<ext>` | the artifact a customer downloads |
| `…<ext>.sha256` | digest of that one file |
| `…<ext>.json` | build record: product, version, OS, arch, build id, commit, toolchain, source hash, imports, signing state, smoke result, limitations |
| `mapsim-license-agent-<label>.SHA256SUMS` | same digest, named per target so four downloads cannot overwrite each other |

`dist/` and `.build/` are git-ignored. The binaries reach a machine only as
release assets.

## Signing

| Variable | Effect |
|---|---|
| `MAPSIM_CODESIGN_IDENTITY` | `codesign` identity for macOS; without it the build is **ad-hoc** signed (`-`) |
| `MAPSIM_WINDOWS_PFX` + `MAPSIM_WINDOWS_PFX_PASSWORD` | Authenticode via `signtool`; without them the Windows build is published unsigned |

An unsigned or ad-hoc build is still recorded truthfully: `codesign.identity`
says `unsigned` or `ad-hoc`, `notarized` is `false`, and `limitations` says that
SmartScreen and Gatekeeper will intervene on first run. Do not soften that
wording in a release note. No macOS artifact here is notarised until a
Developer ID certificate and `notarytool` credentials exist for this project.

## CI

`.github/workflows/dashboard-build.yml`, three jobs on an `agent-v*` tag:

- `agent-tests` — the unit suite on all four runners, with **no** `pip install`, so a dependency appearing in the Agent breaks the build instead of hiding
- `agent-build` — matrix across the four runners; builds, signs if it can, runs the smoke test, uploads artifacts, attaches build provenance
- `agent-release` — publishes only if all four labels are present, every manifest agrees with the tag, every smoke test passed, and the downloaded bytes still hash to what the build recorded

A tag named `agent-vX.Y.Z` must match `AGENT_VERSION` in the source, or the
build job stops on every runner before anything is published.
