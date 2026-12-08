# Licence Agent tests

These tests belong to `Agent/mapsim_license_agent.py` and to that file only.
They were rewritten for **Agent 2.3.2**; the older suite that was written for
Agent 2.2.5 tested a decision order, a key store and a lease format that no
longer exist, so it is not reused here and must not be brought back.

## Running them

```powershell
cd Agent
python -m unittest discover -s tests -t tests
```

From the repository root the same suite runs as
`python -m unittest discover -s Agent/tests -t Agent/tests`; that is the form a
CI job running from the repository root would use.

Nothing outside the standard library is required, and no test opens a socket,
touches a real `~/.mapsim`, writes to a MetaTrader folder or contacts
`shop.mapsim.shop`. The suite finishes in a few seconds. Running it needs Python
3.10 or newer, because one test reads `sys.stdlib_module_names`; the Agent
itself is written to a lower bar because it is frozen into an executable.

Expected output today: **195 tests, OK, 1 skipped**. The skip is
`LeaseLockTests.test_a_fresh_lock_held_by_a_dead_process_is_reclaimed`, which
proves lock recovery by asking the operating system whether a pid is alive - a
POSIX capability that has no Windows equivalent, so it is skipped rather than
faked.

## Layout

| File | Covers |
|---|---|
| `support.py` | How the Agent is imported by path, an RFC 8032 signer, lease fixtures, a scripted licence server, the per-test isolated state directory |
| `test_agent.py` | Unit layer: serial form, Ed25519 verification, canonical JSON and the HMAC stamp, atomic writes and log rotation, the key store, device identity, the key ring, the lease store, the full 5.7 decision order, verdict semantics, the refusal table, locking, terminal folder resolution, terminal discovery, EA distribution, the shape of every outbound API request |
| `test_agent_commands.py` | Command layer: `main()` driven end to end for `activate`, `refresh`, `verify`, `status`, `terminals`, `link-terminal`, `device-info`, `dashboard-login`, `uninstall`, plus the CLI plumbing |

## Two design decisions worth knowing before you edit anything

**The signatures are real.** The Agent deliberately ships verification only, so
the harness rebuilds the signing half from the Agent's own curve primitives and
checks it against the RFC 8032 §7.1 test vector. A fixture full of made-up
signatures would only prove that the code accepts made-up signatures; with a
real signer the tests can assert `ACTIVE`, can assert `GRACE`, and can assert
that flipping one field inside a payload turns the verdict into
`LEASE_TAMPERED`.

**The serial is searched for, not trusted.** `test_agent_commands.py` walks every
file the Agent leaves behind after an activation - lease, guard copy, device
record, log, key, anything in the terminal folder - and fails if the serial
appears in any of them or in the captured stdout. That is the mechanical version
of the rule the installer has to obey: the credential travels on stdin and is
sealed at rest, so an artefact must never carry it in the clear.

## What these tests do not do

They do not build a standalone executable, they do not install a background
task, and they do not deploy to a real MT5 terminal. They do not exercise
Windows DPAPI, the macOS Keychain or the Linux Secret Service for real - each
platform hook is stubbed, and the one Windows test that calls the real DPAPI is
skipped on other operating systems. Those gaps are covered by the platform jobs
in CI and by the installer tests in `Mapsim_License_Platform`, not here.

## Findings the suite records on purpose

Two tests assert behaviour that is currently wrong in the product but that no
test may quietly hide:

* `test_zero_is_not_proof_of_a_licence_a_lease_signed_off_key_reports_tampering` -
  `cmd_activate` returns `0` even when the lease it has just written fails local
  verification. Section 7 of the installer brief forbids treating an exit code as
  proof of an active licence, so the caller has to verify.
* `test_status_is_not_read_only_it_creates_the_device_record_it_prints` -
  `status` mints `device.json` on first run instead of only reading state.

Both are pinned so that fixing them shows up as a deliberate change instead of a
silent one.
