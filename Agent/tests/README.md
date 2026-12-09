# Licence Agent tests

These tests belong to `Agent/mapsim_license_agent.py` and to that file only.
They were rewritten for **Agent 2.3.2**, extended for **Agent 2.3.3** (whose
secret providers are covered by ``test_secret_providers.py``), hardened for
**Agent 2.3.4**, which added the file-mode and command-line checks that CI runs on
Linux and macOS, and corrected for **Agent 2.3.5**, the release where the
harness turned out to be the thing those jobs were complaining about.

The older suite that was written for Agent 2.2.5 tested a decision order, a key
store and a lease format that no longer exist, so it is not reused here and must
not be brought back.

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

Expected output today, measured on Windows: `Ran 231 tests`, `OK (skipped=6)`,
about seven seconds. The same suite under `pytest tests -q` last reported 222 passed,
6 skipped and 50 subtests when it last ran at 228 tests; Agent 2.3.7 put the unreadable-key
assertions into the stamp test and added two of its own - a key that opens but disagrees is
still `LEASE_TAMPERED`, and an empty folder reports no key material - counted here through
`unittest`, which now runs 231.
All six skips are the same kind of thing - a capability the
operating system running the suite does not have: `os.kill(pid, 0)` for lock
liveness, and five times the `0600` and `0700` mode bits a POSIX file carries. They
are skipped on Windows rather than faked, and the Linux and macOS CI jobs are where
they actually run.

That distinction has already paid for itself. Agent 2.3.3 was green on Windows and
red on all three POSIX jobs, and the tests that run only there are the mode-bit
ones. They were right: the Agent created its files at the process umask (0644 on a
default Linux install), chmodded them afterwards, and left `agent.log` at 0644
permanently. A skipped test is a question the machine you are sitting on cannot
answer, which is why the suite runs on four operating systems instead of one.

The same four jobs then caught a second thing, in the harness rather than in the
Agent. `HardenTests` selected the Windows branch by rewriting `os.name`, which is
silent here - on Windows it changes nothing at all - and destructive there, because
`pathlib` reads that very attribute to decide the class of every `Path` in the
process: the suite started building Windows paths on machines that have none, and
died in whichever test made a path next. Agent 2.3.5 asks the question through
`_is_windows()` instead, a function one module owns and one test can replace. Two
tests keep the rule: the path-class canary in `HardenTests`, and a scan that fails
if any other test file patches `os.name`.

Reading a failure is the other half of running on four systems. A job log needs a
signed-in GitHub session, so the `agent-tests` step republishes the failing test
names and the assertion lines as run-page annotations, which anyone can read.

## Layout

| File | Covers |
|---|---|
| `support.py` | How the Agent is imported by path, an RFC 8032 signer, lease fixtures, a scripted licence server, the per-test isolated state directory |
| `test_agent.py` | Unit layer: serial form, Ed25519 verification, canonical JSON and the HMAC stamp, atomic writes and log rotation, the key store, device identity, the key ring, the lease store, the full 5.7 decision order, verdict semantics, the refusal table, locking, terminal folder resolution, terminal discovery, EA distribution, the shape of every outbound API request |
| `test_secret_providers.py` | Where a secret lives on each platform: the macOS Keychain, the freedesktop Secret Service, entropy-bound DPAPI, the headless seal, the ACL ordering, the mode a state file is created with, what the Agent logs when a serial is typed as an argument, and the migration of anything an older Agent wrote |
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
task, and they do not deploy to a real MT5 terminal.

They also do not call a real keyring. What they do check is the Agent's side of
every one of those conversations: `test_secret_providers.py` stands in for
`/usr/bin/security`, `secret-tool` and `icacls`, and fails a call that puts the
secret in the argument vector instead of on stdin - which is the part that can
break a licence silently, and the part no log would ever show. Whether the real
Keychain accepts the item, whether DPAPI binds the blob, and whether the ACL
takes effect are checked against the operating system itself, on Windows by
`KeyStoreTests.test_the_real_dpapi_round_trip_on_windows` (the one test that is
skipped elsewhere) and otherwise by the platform jobs in CI and the installer
tests in `Mapsim_License_Platform`.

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
