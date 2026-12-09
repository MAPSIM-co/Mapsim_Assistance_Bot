"""Where the Agent's secrets live, on each platform (task P3).

The rule these tests exist to enforce is the owner's: a licence serial must never
be readable by something that is not this program. Concretely that means four
things, and each one is checked here rather than assumed:

  * a provider is asked for first, and only a provider that can read its own write
    back is believed - macOS Keychain, then the freedesktop Secret Service;
  * the secret reaches a helper on stdin and never in its argument vector, because
    /proc/<pid>/cmdline and `ps` and the Windows audit logs all show argv;
  * a machine with no keyring at all - a VPS reached over ssh, which is most of
    them - still gets a seal rather than base64, under the device key;
  * an installation written by an older Agent migrates on the next read and is
    never left worse off than it was.
"""

import argparse
import base64
import os
import unittest
from pathlib import Path
from unittest import mock

from support import AGENT_PATH, AgentTestCase, agent, xor_dpapi

CODE = "MAPSIM-3Q7F-HJKM-NPQR-STVW"


class FakeKeyring:
    """``/usr/bin/security`` and ``secret-tool``, reduced to what the Agent can see.

    Both helpers take the secret on stdin and only that way here: a value that
    arrives in argv is stored nowhere and the call fails, so a regression in the
    Agent that starts passing the serial as an argument cannot quietly succeed.
    """

    def __init__(self) -> None:
        self.items: dict[str, str] = {}
        self.calls: list[tuple[list[str], str | None]] = []

    def __call__(self, command, stdin_text=None):
        self.calls.append((list(command), stdin_text))
        head = command[0]
        if head == "whoami":
            return 0, "desk-1\\operator"
        if head.endswith("icacls.exe"):
            return 0, "Successfully processed 1 files."
        if head.endswith("security"):
            verb, name = command[1], command[command.index("-a") + 1]
            if verb == "add-generic-password":
                if "-w" not in command or command[-1] != "-w" or stdin_text is None:
                    return 1, ""
                self.items[name] = stdin_text.rstrip("\n")
                return 0, ""
            if verb == "find-generic-password":
                return (0, self.items[name]) if name in self.items else (44, "")
            if verb == "delete-generic-password":
                self.items.pop(name, None)
                return 0, ""
        if head == "secret-tool":
            verb = command[1]
            name = command[command.index("account") + 1] if "account" in command else ""
            if verb == "store":
                if stdin_text is None:
                    return 1, ""
                self.items[name] = stdin_text
                return 0, ""
            if verb == "lookup":
                return (0, self.items[name]) if name in self.items else (1, "")
            if verb == "clear":
                self.items.pop(name, None)
                return 0, ""
        return 127, ""

    # -- assertions -----------------------------------------------------
    def argv(self) -> str:
        return "\n".join(" ".join(call[0]) for call in self.calls)

    def stdin_with(self, value: str) -> list:
        return [call for call in self.calls if call[1] == value]


class ProviderSelectionTests(AgentTestCase):
    def install(self, which_map):
        """Put a fake helper on PATH and route ``_run_secret`` into the keyring."""
        ring = FakeKeyring()
        real_which = agent.shutil.which

        def which(name):
            return which_map.get(name) or real_which(name)

        patcher = mock.patch.object(agent.shutil, "which", side_effect=which)
        patcher.start()
        self.addCleanup(patcher.stop)
        patcher = mock.patch.object(agent, "_run_secret", side_effect=ring)
        patcher.start()
        self.addCleanup(patcher.stop)
        return ring

    def test_the_macos_keychain_is_the_first_choice_on_darwin(self):
        ring = self.install({"/usr/bin/security": "/usr/bin/security", "security": "/usr/bin/security"})
        mock.patch.object(agent.platform, "system", return_value="Darwin").start()
        self.addCleanup(mock.patch.stopall)
        store = agent.SecretStore(self.state)
        token = store.seal("serial", CODE)
        self.assertEqual("keychain:serial", token)
        self.assertEqual(CODE, store.open(token))
        self.assertIn("add-generic-password", ring.argv())
        self.assertNotIn(CODE, ring.argv(), "the serial reached the Keychain through argv")
        self.assertTrue(ring.stdin_with(CODE + "\n"), "security was handed the secret on stdin")
        self.assertTrue(list(ring.items.values()), "the fake keychain holds nothing")

    def test_the_secret_service_is_used_when_a_session_bus_exists(self):
        ring = self.install({"secret-tool": "/usr/bin/secret-tool"})
        mock.patch.object(agent.platform, "system", return_value="Linux").start()
        mock.patch.dict(os.environ, {"DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus"}).start()
        self.addCleanup(mock.patch.stopall)
        store = agent.SecretStore(self.state)
        token = store.seal("serial", CODE)
        self.assertEqual("sse:serial", token)
        self.assertEqual(CODE, store.open(token))
        self.assertNotIn(CODE, ring.argv(), "the serial reached the keyring through argv")
        self.assertTrue(ring.stdin_with(CODE))

    def test_a_headless_box_with_no_keyring_falls_back_to_the_seal(self):
        self.install({})
        mock.patch.object(agent.platform, "system", return_value="Linux").start()
        mock.patch.dict(os.environ, {}, clear=False).start()
        os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
        self.addCleanup(mock.patch.stopall)
        store = agent.SecretStore(self.state)
        token = store.seal("serial", CODE)
        self.assertTrue(token.startswith("hmac1:"), token)
        self.assertEqual(CODE, store.open(token))
        # The seal is keyed by the device key, so the fallback leaves one behind.
        self.assertTrue((self.state / agent.KEY_NAME).is_file())

    def test_a_locked_or_absent_helper_is_believed_only_after_a_read_back(self):
        """A provider that accepts the write and then cannot return it must lose."""
        ring = FakeKeyring()

        def deaf(command, stdin_text=None):
            ring.calls.append((list(command), stdin_text))
            return 0, ""  # every call "succeeds", but lookups return nothing

        mock.patch.object(agent, "_run_secret", side_effect=deaf).start()
        mock.patch.object(agent.shutil, "which", return_value="/usr/bin/secret-tool").start()
        mock.patch.object(agent.platform, "system", return_value="Linux").start()
        mock.patch.dict(os.environ, {"DBUS_SESSION_BUS_ADDRESS": "unix:path=/x"}).start()
        self.addCleanup(mock.patch.stopall)
        token = agent.SecretStore(self.state).seal("serial", CODE)
        self.assertTrue(token.startswith("hmac1:"), "a vault that lost the secret was trusted")


class HeadlessSealTests(AgentTestCase):
    def seal(self, value=CODE):
        key = agent.KeyStore(self.state).get()
        return agent.hmac_seal(key, value)

    def test_the_sealed_text_holds_no_trace_of_the_serial(self):
        token = self.seal()
        self.assertNotIn(CODE, token)
        self.assertNotIn(base64.b64encode(CODE.encode()).decode(), token)

    def test_tampering_with_a_seal_opens_as_nothing(self):
        token = self.seal()
        blob = bytearray(base64.b64decode(token.partition(":")[2]))
        blob[len(blob) // 2] ^= 0x01
        moved = "hmac1:" + base64.b64encode(bytes(blob)).decode("ascii")
        self.assertEqual("", agent.SecretStore(self.state).open(moved))

    def test_a_rotated_device_key_does_not_open_the_old_seal(self):
        token = self.seal()
        store = agent.KeyStore(self.state)
        original = store.load()
        store.clear()
        (self.state / agent.KEY_NAME).write_bytes(base64.b64encode(os.urandom(32)) + b"\n")
        self.assertNotEqual(original, store.load())
        self.assertEqual("", agent.SecretStore(self.state).open(token))

    def test_rubbish_never_raises(self):
        agent.KeyStore(self.state).get()
        for token in ("hmac1:", "hmac1:!!not b64!!", "hmac1:aGVsbG8=", "hmac1:" + base64.b64encode(b"x" * 40).decode()):
            self.assertEqual("", agent.SecretStore(self.state).open(token), token)


class MigrationTests(AgentTestCase):
    def write_token(self, token: str) -> None:
        (self.state / agent.DEVICE_NAME).write_text(
            __import__("json").dumps({"serial": token}, indent=2, sort_keys=True), encoding="utf-8"
        )

    def test_an_older_b64_serial_is_moved_on_the_next_read(self):
        legacy = "b64:" + base64.b64encode(CODE.encode("utf-8")).decode("ascii")
        self.write_token(legacy)
        self.assertEqual(CODE, agent.stored_serial(self.state))
        kept = __import__("json").loads((self.state / agent.DEVICE_NAME).read_text(encoding="utf-8"))
        self.assertTrue(kept["serial"].startswith("hmac1:"), kept["serial"])
        self.assertEqual(CODE, agent.stored_serial(self.state))
        self.assertIn("SECRET_MIGRATED", (self.state / agent.LOG_NAME).read_text(encoding="utf-8"))
        self.assertNotIn(CODE, (self.state / agent.DEVICE_NAME).read_text(encoding="utf-8"))

    def test_a_migration_is_only_kept_when_it_verifies(self):
        """A seal that cannot be read back must not replace a serial that can."""
        legacy = "b64:" + base64.b64encode(CODE.encode("utf-8")).decode("ascii")
        self.write_token(legacy)
        store = agent.SecretStore(self.state)
        with mock.patch.object(agent.SecretStore, "seal", return_value="hmac1:aW52YWxpZA=="):
            self.assertEqual(legacy, store.migrated("serial", legacy, CODE))
        # The old token still opens, which is the point: a migration that cannot
        # be read back has to leave a licence that works exactly where it was.
        self.assertEqual(CODE, store.open(legacy))

    def test_a_dpapi_token_from_2_3_2_still_opens(self):
        self.stub_dpapi(xor_dpapi)
        plain = _windows_dpapi_seal(CODE)
        self.assertEqual(CODE, agent.SecretStore(self.state).open("dpapi:" + plain))

    def test_a_dpapi_serial_is_bound_to_this_program_by_entropy(self):
        """The stand-in is the API, so this checks the same thing on every OS."""
        self.stub_dpapi(xor_dpapi)
        store = agent.SecretStore(self.state)
        token = store.seal("serial", CODE)
        self.assertTrue(token.startswith("dpapi1:"), token)
        self.assertEqual(CODE, store.open(token))
        blob = base64.b64decode(token.partition(":")[2])
        # Another program running as the same user knows the format and not the
        # string, and DPAPI answers it the way this stand-in does: nothing.
        self.assertIsNone(agent._windows_dpapi(blob, protect=False))
        self.assertEqual(CODE.encode("utf-8"), agent._windows_dpapi(blob, protect=False, entropy=agent.DPAPI_ENTROPY))

    def test_the_serial_is_never_written_to_the_environment(self):
        agent.remember(self.state, serial=CODE)
        for name in list(os.environ):
            self.assertNotEqual(CODE, os.environ[name], name)
            self.assertNotIn(CODE, os.environ[name], name)


def _windows_dpapi_seal(text: str) -> str:
    """A 2.3.2-shaped token: DPAPI without entropy, base64 of the blob."""
    sealed = agent._windows_dpapi(text.encode("utf-8"), protect=True)
    return base64.b64encode(sealed).decode("ascii")


class HardenTests(AgentTestCase):
    """``_harden`` is the claim the Windows log line makes, so it is tested.

    The file has to be handed to ``icacls`` twice in a fixed order: ``/grant:r``
    for the current user first and ``/inheritance:r`` second, because in the other
    order a failed grant leaves the file unreadable to its own owner. A POSIX box
    needs nothing beyond the mode bits ``write_atomic`` already set.

    ``AgentTestCase`` keeps ``_harden`` itself out of the way - an ordinary test
    has no business editing real permissions - so this class reaches for the
    original through ``self.real_harden``.

    The Windows branch is selected by patching ``agent._is_windows`` and never
    ``os.name``, which is what lets these tests run unchanged on the Linux and
    macOS jobs as well as on Windows.
    """

    def install(self, helper):
        ring = FakeKeyring()
        mock.patch.object(agent, "_run_secret", side_effect=ring).start()
        mock.patch.object(agent.shutil, "which", return_value=helper).start()
        # A seam, not ``os.name``: pathlib asks ``os.name`` to pick the class of
        # every ``Path`` it builds, so patching it rewrites the interpreter for the
        # whole process. That is invisible on Windows, where it already says "nt",
        # and on the POSIX jobs it raised
        # ``NotImplementedError: cannot instantiate 'WindowsPath' on your system``
        # in whatever test happened to build a path next.
        mock.patch.object(agent, "_is_windows", return_value=True).start()
        self.addCleanup(mock.patch.stopall)
        return ring

    def test_the_owner_grant_precedes_the_inheritance_reset(self):
        ring = self.install("C:\\Windows\\System32\\icacls.exe")
        path = self.state / agent.DEVICE_NAME
        path.write_text("{}", encoding="utf-8")
        self.real_harden(path)
        names = [call[0][0] for call in ring.calls]
        self.assertEqual(["whoami", "C:\\Windows\\System32\\icacls.exe", "C:\\Windows\\System32\\icacls.exe"], names,
                         "the account is looked up before anything is written")
        self.assertEqual("/grant:r", ring.calls[1][0][-2])
        self.assertIn("desk-1\\operator:F", ring.calls[1][0][-1])
        self.assertIn(str(path), ring.calls[1][0])
        self.assertEqual(["/inheritance:r"], ring.calls[2][0][-1:])

    def test_a_box_without_icacls_is_left_alone_rather_than_locked(self):
        ring = self.install(None)
        self.real_harden(self.state / agent.DEVICE_NAME)
        self.assertEqual([], ring.calls)

    def test_the_folder_is_set_once_per_run_and_not_once_per_write(self):
        """``_secure_dir`` is on the hot path; icacls must not follow it there."""
        self.install(None)
        agent._HARDENED_DIRS.discard(str(self.state).lower())
        self.addCleanup(agent._HARDENED_DIRS.clear)
        agent._secure_dir(self.state)
        agent._secure_dir(self.state)
        self.assertEqual([self.state], self.folders, "the folder was handed to icacls more than once")

    def test_the_folder_grant_reaches_the_files_inside(self):
        ring = self.install("C:\\Windows\\System32\\icacls.exe")
        self.real_harden_folder(self.state)
        calls = [call[0] for call in ring.calls]
        self.assertEqual(1, len([c for c in calls if c[0] == "whoami"]), "the account was looked up twice")
        verbs = [" ".join(c[2:]) for c in calls if c[0].endswith("icacls.exe")]
        self.assertEqual(2, len(verbs), "the grant, then the inheritance reset")
        self.assertIn("(OI)(CI)F", verbs[0], "a folder rule that stops at the folder protects nothing")
        self.assertEqual("/inheritance:r", verbs[1])
        self.assertIn("STATE_ACL=owner only", (self.state / agent.LOG_NAME).read_text(encoding="utf-8"))

    def test_a_folder_that_refuses_the_grant_keeps_working(self):
        """A licence that cannot be written is worse than an unchanged ACL."""
        ring = self.install("C:\\Windows\\System32\\icacls.exe")

        def refused(command, stdin_text=None):
            ring.calls.append((list(command), stdin_text))
            if command[0] == "whoami":
                return 0, "desk-1\\operator"
            if command[-1].startswith("desk-1"):
                return 5, "Access is denied."
            return 0, ""

        mock.patch.object(agent, "_run_secret", side_effect=refused).start()
        self.real_harden_folder(self.state)
        self.assertEqual([], [c for c in ring.calls if "/inheritance:r" in c[0]],
                         "inherited entries were dropped after a grant that failed")
        self.assertIn("STATE_ACL=granted=no", (self.state / agent.LOG_NAME).read_text(encoding="utf-8"))
        probe = self.state / "probe.txt"
        probe.write_text("still writable", encoding="utf-8")
        self.assertEqual("still writable", probe.read_text(encoding="utf-8"))

    def test_faking_windows_leaves_the_path_class_alone(self):
        """The guard on the seam above, so the mistake cannot come back.

        ``install`` has to be able to say "this is Windows" without the rest of the
        suite starting to disagree with the interpreter about what a path is.
        """
        self.install("C:\\Windows\\System32\\icacls.exe")
        self.assertEqual(True, agent._is_windows(), "the seam is not what selects the branch")
        self.assertIs(type(Path(self.state)), type(self.root),
                      "claiming Windows changed the Path class of the whole process")

    def test_no_test_fakes_the_platform_by_rewriting_os(self):
        """The rule, rather than the symptom, so it cannot come back quietly.

        On Windows ``mock.patch`` of that attribute changes nothing at all, which is
        how a broken harness passed the suite for a whole release. A source-level
        rule holds on every operating system. This file is left out of the scan - it
        is the file that writes the pattern down - and is covered instead by the
        path-class canary above.
        """
        here = Path(__file__).resolve()
        offenders = sorted(
            module.name
            for module in here.parent.glob("test_*.py")
            if module != here and 'os, "name"' in module.read_text(encoding="utf-8")
        )
        self.assertEqual([], offenders, "a test rewrites the os module the whole process shares")

    def test_posix_needs_no_helper_at_all(self):
        if os.name == "nt":
            self.skipTest("what is asserted here is the mode bit a POSIX file has")
        ring = FakeKeyring()
        mock.patch.object(agent, "_run_secret", side_effect=ring).start()
        self.addCleanup(mock.patch.stopall)
        path = self.state / agent.DEVICE_NAME
        path.write_text("{}", encoding="utf-8")
        self.real_harden(path)
        self.assertEqual([], ring.calls)
        self.assertEqual(0o600, path.stat().st_mode & 0o777)


class DeviceKeyProviderTests(AgentTestCase):
    def install(self):
        ring = FakeKeyring()
        mock.patch.object(agent, "_run_secret", side_effect=ring).start()
        mock.patch.object(agent.shutil, "which", return_value="/usr/bin/secret-tool").start()
        mock.patch.object(agent.platform, "system", return_value="Linux").start()
        mock.patch.dict(os.environ, {"DBUS_SESSION_BUS_ADDRESS": "unix:path=/x"}).start()
        self.addCleanup(mock.patch.stopall)
        return ring

    def test_the_key_lives_in_the_keyring_and_not_on_disk(self):
        ring = self.install()
        store = agent.KeyStore(self.state)
        key = store.create()
        self.assertEqual(32, len(key))
        self.assertTrue(store.provider_file.is_file())
        self.assertFalse(store.file.exists(), "the key was written to disk as well as the keyring")
        self.assertEqual(key, store.load())
        self.assertEqual(1, len(ring.items), "the keyring holds one secret: the device key")
        self.assertNotIn(key, (store.provider_file.read_bytes()))

    def test_clear_empties_the_keyring_as_well_as_the_folder(self):
        ring = self.install()
        store = agent.KeyStore(self.state)
        store.create()
        store.clear()
        self.assertEqual({}, ring.items)
        self.assertFalse(store.provider_file.exists())
        self.assertIsNone(store.load())

    def test_uninstall_empties_the_keyring_as_well_as_the_folder(self):
        """A licence left in the user's keyring is an uninstall that did not happen."""
        ring = self.install()
        agent.remember(self.state, serial=CODE)
        self.assertEqual(CODE, agent.stored_serial(self.state))
        self.assertEqual(1, len(ring.items), "the serial is the one thing the keyring holds")
        self.assertIn("store", ring.argv())
        _, out = self.run_cli(["uninstall"])
        self.assertIn("status=UNINSTALLED", out)
        self.assertEqual({}, ring.items, "uninstall left the licence in the keyring")
        self.assertFalse((self.state / agent.DEVICE_NAME).exists())
        self.assertNotIn(CODE, ring.argv(), "the keyring was handed the serial through argv")

    def test_a_keyring_that_vanishes_does_not_resurrect_a_key(self):
        """The consequence is stated rather than hidden: the next ``get()`` mints a
        fresh key, exactly as a rotated Windows profile would, and the lease that
        was stamped with the old one stops validating."""
        self.install()
        store = agent.KeyStore(self.state)
        key = store.create()
        mock.patch.object(agent, "_run_secret", return_value=(1, "")).start()
        self.addCleanup(mock.patch.stopall)
        self.assertIsNone(store.load(), "a read may not invent a key")
        self.assertNotEqual(key, store.get())


class ArgvSerialTests(AgentTestCase):
    """The escape hatch stays, and it is no longer silent."""

    def test_an_argument_serial_is_recorded_as_exposed(self):
        agent._note_argv_serial(argparse.Namespace(serial=CODE))
        text = (self.state / agent.LOG_NAME).read_text(encoding="utf-8")
        self.assertIn("SERIAL_VIA_ARGV", text)
        self.assertNotIn(CODE, text, "the warning quoted the licence it was warning about")

    def test_a_serial_read_from_stdin_writes_no_such_line(self):
        agent._note_argv_serial(argparse.Namespace(serial=""))
        log = self.state / agent.LOG_NAME
        text = log.read_text(encoding="utf-8") if log.exists() else ""
        self.assertNotIn("SERIAL_VIA_ARGV", text)

    def test_activate_and_refresh_both_go_through_the_note(self):
        source = AGENT_PATH.read_text(encoding="utf-8")
        self.assertEqual(2, source.count("_note_argv_serial(args)"),
                         "one of the two commands can take a serial without leaving a trace")


class StateFileTests(AgentTestCase):
    """The mode a file carries, and the mode it was *created* with.

    The mode bits a file ends with can only be seen on a machine that has them,
    so these tests are skipped on Windows and run on the three POSIX CI jobs.
    What they found in 2.3.3 is provable from the code alone: ``write_atomic``
    created its temporary file at the process umask, ``os.replace`` carried that
    mode to the final name, and the ``chmod`` landed afterwards - an interval in
    which any other account could read the licence. The spies below check the
    creation call itself, so a later ``chmod`` can no longer hide a permissive
    ``open``.
    """

    def test_the_temporary_file_is_private_before_it_is_renamed(self):
        if os.name == "nt":
            self.skipTest("mode bits are a POSIX idea")
        seen: dict = {}
        real_replace = os.replace

        def spy(src, dst):
            seen["tmp"] = Path(src).stat().st_mode & 0o777
            return real_replace(src, dst)

        path = self.state / agent.DEVICE_NAME
        with mock.patch.object(agent.os, "replace", side_effect=spy):
            agent.write_atomic(path, b"{}")
        self.assertEqual(0o600, seen["tmp"], "the record was world-readable while it was being written")
        self.assertEqual(0o600, path.stat().st_mode & 0o777)

    def test_the_log_is_created_owner_only(self):
        if os.name == "nt":
            self.skipTest("mode bits are a POSIX idea")
        modes: list = []
        real_open = os.open

        def spy(file, flags, mode=0o777, *args):
            modes.append((str(file), mode))
            return real_open(file, flags, mode, *args)

        with mock.patch.object(agent.os, "open", side_effect=spy):
            agent.log_line("PROBE=first line")
        log = self.state / agent.LOG_NAME
        asked = [mode for name, mode in modes if name.endswith(agent.LOG_NAME)]
        self.assertEqual([0o600], asked, "the log was opened without an owner-only creation mode")
        self.assertEqual(0o600, log.stat().st_mode & 0o777)

    def test_an_older_world_readable_log_is_tightened(self):
        """An installation keeps its log across versions; the mode should not."""
        if os.name == "nt":
            self.skipTest("mode bits are a POSIX idea")
        log = self.state / agent.LOG_NAME
        log.write_text("written by an older agent\n", encoding="utf-8")
        os.chmod(log, 0o644)
        agent.log_line("PROBE=next line")
        self.assertEqual(0o600, log.stat().st_mode & 0o777)
        self.assertIn("PROBE=next line", log.read_text(encoding="utf-8"))

    def test_device_json_holds_a_token_and_never_the_serial(self):
        agent.remember(self.state, serial=CODE)
        text = (self.state / agent.DEVICE_NAME).read_text(encoding="utf-8")
        self.assertNotIn(CODE, text)
        self.assertNotIn(base64.b64encode(CODE.encode()).decode(), text)
        # The default fixture is a Linux box with no session bus: the seal.
        self.assertIn("hmac1:", text)

    def test_a_posix_state_file_is_owner_only(self):
        if os.name == "nt":
            self.skipTest("mode bits are a POSIX idea")
        agent.remember(self.state, serial=CODE)
        agent.KeyStore(self.state).get()
        for name in (agent.DEVICE_NAME, agent.KEY_NAME, agent.LOG_NAME):
            path = self.state / name
            if not path.exists():
                continue
            mode = path.stat().st_mode & 0o777
            self.assertEqual(0o600, mode, f"{name} is readable beyond its owner ({oct(mode)})")
        self.assertEqual(0o700, self.state.stat().st_mode & 0o777)
        lock = self.state / agent.LOCK_NAME
        with agent.LeaseLock(self.state):
            self.assertEqual(0o600, lock.stat().st_mode & 0o777, "the lock is created at the umask default")


if __name__ == "__main__":  # pragma: no cover
    unittest.main()
