"""Command-level tests for the MAPSIM licence Agent 2.3.2.

These drive ``main()`` the way ``mapsim-menu.ps1`` / ``mapsim-menu.sh`` do, with
a scripted stand-in for the licence host and no socket at all. They exist for
the rules that are easy to break from the installer side and invisible until a
customer's licence runs out:

* the serial may arrive on stdin, must never be echoed, logged or left in a file;
* a failed call must not damage a lease that is still valid;
* an exit code of zero is not proof of an active licence, so the state each
  command leaves behind is asserted as well as its code.
"""

from __future__ import annotations

import json
import os
import unittest
from pathlib import Path
from unittest import mock

from support import (
    KEYS,
    KID,
    OTHER_KID,
    SECONDARY,
    AgentTestCase,
    LicenseServer,
    agent,
    lease_payload,
)

CODE = "MAPSIM-3Q7F-HJKM-NPQR-STVW"
PLAIN = "3Q7FHJKMNPQRSTVW"
ACCOUNT = "8000123"


class CommandTestCase(AgentTestCase):
    """An activatable machine, with one terminal recorded by default."""

    def activated(self, *, server: LicenseServer | None = None, terminal="default",
                  argv: list[str] | None = None) -> tuple[int, str, LicenseServer]:
        http = server or LicenseServer(account=ACCOUNT)
        folder = self.make_mql5() if terminal == "default" else terminal
        if folder is not None:
            agent.record_terminals(self.state, [folder])
        code, out = self.run_cli(argv or ["activate"], stdin_text=CODE + "\n", server=http)
        return code, out, http

    def machine_key(self) -> bytes:
        return agent.KeyStore(self.state).load()

    def rebind_lease(self, **payload_over) -> dict:
        """Replace the stored lease using the ``K_local`` this machine holds."""
        return self.write_lease(key=self.machine_key(), **payload_over)

    def artefacts(self) -> dict[str, str]:
        found = {}
        for path in self.root.rglob("*"):
            if path.is_file():
                found[path.relative_to(self.root).as_posix()] = path.read_text(
                    encoding="utf-8", errors="replace"
                )
        return found

    def assert_serial_is_not_written_anywhere(self, stdout: str) -> dict[str, str]:
        """Section 7: no log, no lease, no cache, no printed line."""
        files = self.artefacts()
        for name, body in files.items():
            self.assertNotIn(CODE, body, f"{name} carries the serial in the clear")
            self.assertNotIn(PLAIN, body, f"{name} carries the serial in the clear")
        self.assertNotIn(CODE, stdout)
        self.assertNotIn(PLAIN, stdout)
        return files


class ActivateCommandTests(CommandTestCase):
    def test_the_serial_is_read_from_stdin_when_no_flag_is_given(self):
        code, out, server = self.activated()
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("status=ACTIVE", out)
        self.assertEqual(1, server.issued)
        self.assertTrue((self.state / agent.LEASE_NAME).exists())

    def test_the_flag_still_works_for_an_older_menu(self):
        code, out, _ = self.activated(argv=["activate", "--serial", CODE])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("status=ACTIVE", out)

    def test_a_blank_stdin_is_refused_before_the_network_is_touched(self):
        server = LicenseServer()
        code, out = self.run_cli(["activate"], stdin_text="\n", server=server)
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertIn("error=serial_invalid", out)
        self.assertIn("MAPSIM-XXXX", out, "the hint must show the shape of a serial")
        self.assertEqual([], server.calls, "a malformed serial must not be sent to the server")
        self.assertFalse((self.state / agent.LEASE_NAME).exists())

    def test_a_malformed_serial_never_reaches_the_server(self):
        server = LicenseServer()
        code, out = self.run_cli(["activate"], stdin_text="MAPSIM-1234\n", server=server)
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertEqual([], server.calls)

    def test_no_artefact_of_an_activation_carries_the_serial(self):
        code, out, _ = self.activated()
        self.assertEqual(agent.EXIT_OK, code)
        files = self.assert_serial_is_not_written_anywhere(out)
        self.assertIn("state/" + agent.LEASE_NAME, files)
        self.assertIn("state/" + agent.DEVICE_NAME, files)
        self.assertIn("state/" + agent.LOG_NAME, files)
        self.assertEqual(CODE, agent.stored_serial(self.state), "sealed at rest, not lost")

    def test_the_log_records_the_outcome_and_not_the_credential(self):
        self.activated()
        log = self.read(agent.LOG_NAME)
        self.assertIn("ACTIVATE ok", log)
        self.assertIn("exp=", log)
        self.assertNotIn(PLAIN, log)

    def test_activation_delivers_the_lease_into_the_recorded_terminal(self):
        folder = self.make_mql5("Second")
        code, out, _ = self.activated(terminal=folder)
        self.assertEqual(agent.EXIT_OK, code)
        target = folder / "Files" / "MapsimLive"
        self.assertIn("terminals=1", out)
        self.assertTrue((target / agent.LEASE_COPY_NAME).exists())
        self.assertTrue((target / agent.GUARD_COPY_NAME).exists())
        self.assertEqual(
            (self.state / agent.LEASE_NAME).read_bytes(),
            (target / agent.LEASE_COPY_NAME).read_bytes(),
        )

    def test_activation_without_a_terminal_succeeds_and_says_terminals_zero(self):
        code, out, _ = self.activated(terminal=None)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("terminals=0", out)
        self.assertIn("NO_TERMINAL", self.read(agent.LOG_NAME))

    def test_the_device_identity_is_unchanged_by_a_second_activation(self):
        """Re-activating must not burn a second seat or rotate ``K_local``."""
        code, _, _ = self.activated()
        self.assertEqual(agent.EXIT_OK, code)
        device = agent.device_id(self.state)
        key = self.machine_key()
        second = LicenseServer(account=ACCOUNT)
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=second)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual(device, agent.device_id(self.state))
        self.assertEqual(key, self.machine_key())
        call = second.call_for("/v1/activate")
        self.assertEqual(device, call.body["device_id"])
        self.assertEqual(PLAIN, call.header("X-License-Key"), "the wire carries the normalised serial")

    def test_activation_reports_the_account_read_from_the_expert_snapshot(self):
        folder = self.make_mql5(live=True)
        (folder / "Files" / "MapsimLive" / "snapshot.json").write_text(
            json.dumps({"account": {"login": ACCOUNT, "server": "ICMarkets-Demo", "account_type": "demo"}}),
            encoding="utf-8",
        )
        server = LicenseServer(account=ACCOUNT)
        code, out, _ = self.activated(server=server, terminal=folder)
        self.assertEqual(agent.EXIT_OK, code)
        body = server.call_for("/v1/activate").body
        self.assertEqual(ACCOUNT, body["login"])
        self.assertEqual("ICMarkets-Demo", body["broker"])
        self.assertEqual("demo", body["account_type"])
        self.assertEqual(agent.AGENT_VERSION, body["agent_version"])
        self.assertEqual("live", body["mode"])

    def test_an_explicit_login_flag_wins_over_the_snapshot(self):
        folder = self.make_mql5(live=True)
        (folder / "Files" / "MapsimLive" / "snapshot.json").write_text(
            json.dumps({"account": {"login": ACCOUNT}}), encoding="utf-8"
        )
        server = LicenseServer(account=ACCOUNT)
        agent.record_terminals(self.state, [folder])
        code, out = self.run_cli(["activate", "--login", "99999", "--account-type", "real"],
                                 stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("99999", server.call_for("/v1/activate").body["login"])
        self.assertEqual("real", server.call_for("/v1/activate").body["account_type"])

    def test_a_network_failure_keeps_the_existing_lease(self):
        self.activated()
        before = (self.state / agent.LEASE_NAME).read_bytes()
        with mock.patch.object(agent.urllib.request, "urlopen", side_effect=os.error("unreachable")):
            code, out = self.run_cli(["activate"], stdin_text=CODE + "\n")
        self.assertEqual(agent.EXIT_NETWORK, code)
        self.assertIn("error=NETWORK", out)
        self.assertEqual(before, (self.state / agent.LEASE_NAME).read_bytes())

    def test_a_server_refusal_is_carried_through_as_the_documented_exit_code(self):
        for code_text, status, expected in (
            ("LICENSE_NOT_FOUND", 404, agent.EXIT_SERIAL_INVALID),
            ("REVOKED", 403, agent.EXIT_REVOKED),
            ("DEVICE_MISMATCH", 409, agent.EXIT_MISMATCH),
            ("RATE_LIMITED", 429, agent.EXIT_NETWORK),
            ("SERVER_SAD", 500, agent.EXIT_NETWORK),
        ):
            with self.subTest(code_text):
                server = LicenseServer(reject=(status, {"error": {"code": code_text, "message": "no"}}))
                code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
                self.assertEqual(expected, code)
                self.assertIn(f"error={code_text}", out)
                self.assertFalse((self.state / agent.LEASE_NAME).exists())

    def test_a_refusal_that_locks_the_licence_is_recorded_for_every_reader(self):
        """2.3.0: a block must outlive the process that learned about it."""
        self.activated()
        server = LicenseServer(reject=(403, {"error": {"code": "REVOKED", "message": "banned"}}),
                               reject_path="/v1/refresh")
        code, out = self.run_cli(["refresh", "--force"], server=server)
        self.assertEqual(agent.EXIT_REVOKED, code)
        self.assertEqual("REVOKED", agent.refusal_record(self.state)["code"])
        code, out = self.run_cli(["verify"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertIn("status=REVOKED", out)
        self.assertIn("contact support", out)
        self.assertTrue((self.state / agent.LEASE_NAME).exists(), "the lease file is left for inspection")

    def test_a_successful_activation_clears_an_older_block(self):
        agent.remember_refusal(self.state, "REVOKED", "banned")
        self.activated()
        self.assertEqual({}, agent.refusal_record(self.state))
        self.assertEqual("ACTIVE", agent.current_verdict(self.state).code)

    def test_the_public_key_lookup_never_carries_the_credential(self):
        _, _, server = self.activated()
        call = server.call_for("/v1/keys")
        self.assertEqual("", call.header("X-License-Key"))
        self.assertEqual("", call.header("X-Signature"))

    def test_activation_leaves_a_state_the_local_verifier_accepts(self):
        self.activated()
        verdict = agent.current_verdict(self.state)
        self.assertEqual("ACTIVE", verdict.code)
        self.assertTrue(verdict.entries)
        self.assertTrue(verdict.management)

    def test_zero_is_not_proof_of_a_licence_a_lease_signed_off_key_reports_tampering(self):
        """The reason the menu must read the state, not only the exit code."""
        server = LicenseServer(signer=SECONDARY, kid=OTHER_KID, keys={KID: KEYS[KID]})
        code, out, _ = self.activated(server=server)
        self.assertEqual(agent.EXIT_OK, code, "today activate reports success whatever the lease says")
        self.assertIn("status=LEASE_TAMPERED", out)
        self.assertEqual("LEASE_TAMPERED", agent.current_verdict(self.state).code)

    def test_the_environment_is_never_a_serial_channel(self):
        """A persistent MAPSIM_SERIAL must not be able to activate anything."""
        server = LicenseServer()
        with mock.patch.dict(os.environ, {"MAPSIM_SERIAL": CODE}):
            with mock.patch.object(agent.sys, "stdin", mock.Mock(isatty=lambda: True)):
                code, out = self.run_cli(["activate"], server=server)
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertEqual([], server.calls)


class RefreshCommandTests(CommandTestCase):
    def test_refresh_without_a_stored_serial_says_the_machine_is_not_activated(self):
        server = LicenseServer()
        code, out = self.run_cli(["refresh"], server=server)
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertIn("error=not_activated", out)
        self.assertEqual([], server.calls)

    def test_a_lease_without_a_stored_serial_is_still_refused(self):
        self.install_key()
        self.write_lease()
        server = LicenseServer()
        code, out = self.run_cli(["refresh"], server=server)
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertEqual([], server.calls)

    def test_a_fresh_bound_lease_is_not_renewed_early(self):
        self.activated()
        server = LicenseServer(account=ACCOUNT)
        code, out = self.run_cli(["refresh"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("refreshed=no", out)
        self.assertIn("status=ACTIVE", out)
        self.assertEqual([], server.calls, "a valid lease must not reach the server")

    def test_forcing_a_refresh_replaces_the_lease_and_redelivers(self):
        folder = self.make_mql5("Renew")
        self.activated(terminal=folder)
        old = self.json(agent.LEASE_NAME)["payload"]["lease_id"]
        code, out = self.run_cli(["refresh", "--force"], server=LicenseServer(account=ACCOUNT))
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("refreshed=yes", out)
        self.assertNotEqual(old, self.json(agent.LEASE_NAME)["payload"]["lease_id"])
        self.assertEqual(
            (self.state / agent.LEASE_NAME).read_bytes(),
            (folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).read_bytes(),
        )
        self.assertIn("REFRESH ACTIVE", self.read(agent.LOG_NAME))

    def test_a_failed_refresh_leaves_the_working_lease_in_place(self):
        self.activated()
        before = self.read(agent.LEASE_NAME)
        server = LicenseServer(reject=(500, {"error": {"message": "upstream"}}), reject_path="/v1/refresh")
        code, out = self.run_cli(["refresh", "--force"], server=server)
        self.assertEqual(agent.EXIT_NETWORK, code)
        self.assertEqual(before, self.read(agent.LEASE_NAME))
        self.assertEqual(CODE, agent.stored_serial(self.state))

    def test_refresh_writes_the_serial_into_nothing_it_prints(self):
        self.activated()
        code, out = self.run_cli(["refresh", "--force"], server=LicenseServer(account=ACCOUNT))
        self.assertEqual(agent.EXIT_OK, code)
        self.assert_serial_is_not_written_anywhere(out)

    def test_an_unbound_lease_is_always_rechecked(self):
        """A lease with no account must not be skipped as fresh (D-70)."""
        now = agent.now_ts()
        payload = lease_payload(acct="", exp=now + 3 * 86400)
        verdict = agent.Verdict("ACTIVE", entries=True, management=True, payload=payload)
        self.assertTrue(agent.refresh_due(payload, verdict, force=False, now=now))

    def test_refresh_due_covers_every_branch(self):
        now = agent.now_ts()
        bound = lease_payload(acct=ACCOUNT, exp=now + 3 * 86400)
        active = agent.Verdict("ACTIVE", entries=True, management=True, payload=bound)
        self.assertTrue(agent.refresh_due(bound, active, force=True, now=now))
        self.assertFalse(agent.refresh_due(bound, active, force=False, now=now))
        self.assertTrue(agent.refresh_due(dict(bound, acct=""), active, force=False, now=now))
        dying = lease_payload(acct=ACCOUNT, exp=now + agent.REFRESH_INTERVAL - 60)
        dying_verdict = agent.Verdict("ACTIVE", entries=True, management=True, payload=dying)
        self.assertTrue(agent.refresh_due(dying, dying_verdict, force=False, now=now))
        for code in ("EXPIRED", "NO_LEASE", "LEASE_TAMPERED", "DEVICE_MISMATCH"):
            verdict = agent.Verdict(code, entries=False, management=True, payload=bound)
            self.assertTrue(agent.refresh_due(bound, verdict, force=False, now=now), code)

    def test_grace_is_judged_on_the_clock_and_not_on_the_label(self):
        """A GRACE verdict whose lease is over must refresh; a fresh one must not."""
        now = agent.now_ts()
        over = lease_payload(acct=ACCOUNT, exp=now - 60, grace_until=now + 3600)
        self.assertTrue(agent.refresh_due(
            over, agent.Verdict("GRACE", entries=False, management=True, payload=over), force=False, now=now
        ))
        fresh = lease_payload(acct=ACCOUNT, exp=now + 3 * 86400, grace_until=now + 4 * 86400)
        self.assertFalse(agent.refresh_due(
            fresh, agent.Verdict("GRACE", entries=False, management=True, payload=fresh), force=False, now=now
        ))

    def test_a_refresh_reaches_every_recorded_terminal(self):
        first = self.make_mql5("One")
        second = self.make_mql5("Two")
        agent.record_terminals(self.state, [first, second])
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n",
                                 server=LicenseServer(account=ACCOUNT))
        self.assertEqual(agent.EXIT_OK, code)
        code, out = self.run_cli(["refresh", "--force"], server=LicenseServer(account=ACCOUNT))
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("terminals=2", out)
        for folder in (first, second):
            self.assertTrue((folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).exists())

    def test_the_refresh_reports_the_lease_it_stored(self):
        self.activated()
        server = LicenseServer(account=ACCOUNT)
        code, out = self.run_cli(["refresh", "--force"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        body = server.call_for("/v1/refresh").body
        self.assertEqual(agent.device_id(self.state), body["device_id"])
        self.assertIn("lease_id", body)
        self.assertIn("fingerprint", body)


class VerifyAndStatusCommandTests(CommandTestCase):
    def test_verify_reports_the_state_as_json_for_the_control_center(self):
        self.activated()
        code, out = self.run_cli(["verify", "--json"])
        self.assertEqual(agent.EXIT_OK, code)
        body = json.loads(out.strip())
        self.assertEqual("ACTIVE", body["status"])
        self.assertTrue(body["entries"])
        self.assertTrue(body["management"])
        self.assertEqual(list(agent.ENTITLEMENTS), body["entitlements"])
        for field in ("code", "expiry", "days_left", "license_expiry", "lease_expiry", "lease_days",
                      "warning", "product"):
            self.assertIn(field, body)
        self.assertNotIn("serial", body, "the JSON is read by the menu and may be pasted into a ticket")

    def test_verify_exits_twenty_when_the_machine_is_not_activated(self):
        code, out = self.run_cli(["verify", "--json"])
        self.assertEqual(agent.EXIT_DENIED, code)
        body = json.loads(out.strip())
        self.assertEqual("NO_LEASE", body["status"])
        self.assertFalse(body["entries"])
        self.assertTrue(body["management"], "invariant I-3 survives the CLI")

    def test_verify_in_text_mode_prints_the_menu_contract(self):
        self.activated()
        code, out = self.run_cli(["verify"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertEqual(agent.AGENT_VERSION, lines["agent"])
        self.assertEqual("ACTIVE", lines["status"])
        self.assertIn("VERIFY ACTIVE", self.read(agent.LOG_NAME))

    def test_a_grace_lease_is_usable_for_management_but_not_for_trading(self):
        now = agent.now_ts()
        self.install_key()
        self.install_ring()
        self.write_lease(now=now - 86400, iat=now - 86400, exp=now - 60, grace_until=now + 3600,
                         dev=agent.device_id(self.state))
        code, out = self.run_cli(["verify", "--json"])
        body = json.loads(out.strip())
        self.assertEqual(agent.EXIT_OK, code, "a grace lease must not look like a failure to the menu")
        self.assertEqual("GRACE", body["status"])
        self.assertFalse(body["entries"])
        self.assertTrue(body["management"])

    def test_an_expired_lease_denies_and_exits_twenty(self):
        now = agent.now_ts()
        self.install_key()
        self.install_ring()
        self.write_lease(now=now - 10 * 86400, iat=now - 10 * 86400, exp=now - 9 * 86400,
                         grace_until=now - 9 * 86400, dev=agent.device_id(self.state))
        code, out = self.run_cli(["verify", "--json"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertEqual("EXPIRED", json.loads(out.strip())["status"])

    def test_status_reports_the_key_hint_and_never_the_serial(self):
        self.activated()
        code, out = self.run_cli(["status"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assert_serial_is_not_written_anywhere(out)
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertEqual("LIC-TEST", lines["user"])
        self.assertEqual("1", lines["terminals"])
        self.assertRegex(lines["device"], r"^dev-[0-9a-f]{16}$")
        self.assertEqual("ACTIVE", lines["status"])

    def test_status_on_a_clean_machine_reports_no_licence(self):
        code, out = self.run_cli(["status"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertEqual("-", lines["user"])
        self.assertEqual("0", lines["terminals"])
        self.assertEqual("NO_LEASE", lines["status"])
        self.assertEqual(agent.EXIT_DENIED, self.run_cli(["verify"])[0])

    def test_status_is_not_read_only_it_creates_the_device_record_it_prints(self):
        """Worth knowing before a dashboard treats ``status`` as a free probe."""
        self.assertFalse((self.state / agent.DEVICE_NAME).exists())
        self.run_cli(["status"])
        self.assertTrue((self.state / agent.DEVICE_NAME).exists())
        self.assertFalse((self.state / agent.LEASE_NAME).exists(), "but it never invents a lease")

    def test_a_product_assertion_reaches_the_verdict(self):
        self.activated(server=LicenseServer(account=ACCOUNT, product="assist"))
        code, out = self.run_cli(["verify", "--json", "--product", "full"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertEqual("PRODUCT_MISMATCH", json.loads(out.strip())["status"])


class TerminalCommandTests(CommandTestCase):
    def test_link_terminal_records_and_delivers_an_existing_lease(self):
        folder = self.make_mql5("Manual")
        self.install_key()
        self.write_lease()
        code, out = self.run_cli(["link-terminal", "--path", str(folder)])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn(f"terminal={folder}", out)
        self.assertIn("terminals=1", out)
        self.assertIn("delivered=1", out)
        self.assertTrue((folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).exists())

    def test_link_terminal_corrects_a_parent_folder_and_says_so(self):
        inner = self.make_mql5("MetaTrader 5")
        code, out = self.run_cli(["link-terminal", "--path", str(inner.parent)])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("mapped=", out)
        self.assertIn(f"terminal={inner}", out)

    def test_link_terminal_refuses_a_folder_that_is_not_an_mql5_tree(self):
        (self.root / "notes").mkdir(parents=True, exist_ok=True)
        code, out = self.run_cli(["link-terminal", "--path", str(self.root / "notes")])
        self.assertEqual(agent.EXIT_REJECT, code)
        self.assertIn("error=TERMINAL_NOT_FOUND", out)
        self.assertIn("File > Open Data Folder", out)

    def test_link_terminal_without_a_lease_records_the_folder_only(self):
        folder = self.make_mql5("Early")
        code, out = self.run_cli(["link-terminal", "--path", str(folder)])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("delivered=0", out)
        self.assertIn("no lease yet", self.read(agent.LOG_NAME))

    def test_link_terminal_without_a_path_falls_back_to_discovery(self):
        self.use_os("Windows", ["win"])
        appdata = self.root / "appdata"
        found = appdata / "MetaQuotes" / "Terminal" / "AUTO" / "MQL5"
        (found / "Files" / "Experts").mkdir(parents=True)
        with mock.patch.dict(os.environ, {"APPDATA": str(appdata), "ProgramFiles": str(self.root / "none")}):
            code, out = self.run_cli(["link-terminal"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn(f"terminal={found}", out)

    def test_terminals_lists_candidates_and_recorded_folders_separately(self):
        self.use_os("Windows", ["win"])
        appdata = self.root / "appdata"
        found = appdata / "MetaQuotes" / "Terminal" / "ZZZZ" / "MQL5"
        (found / "Files" / "Experts").mkdir(parents=True)
        recorded = self.make_mql5("Recorded")
        agent.record_terminals(self.state, [recorded])
        with mock.patch.dict(os.environ, {"APPDATA": str(appdata), "ProgramFiles": str(self.root / "none")}):
            code, out = self.run_cli(["terminals"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = out.strip().splitlines()
        self.assertIn(f"candidate={found}", lines)
        self.assertIn(f"recorded={recorded}", lines)
        self.assertIn("terminals=1", lines)
        self.assertIn("known=1", lines)

    def test_terminals_reports_zero_rather_than_guessing(self):
        self.use_os("Linux", ["lin"])
        with mock.patch.object(os.path, "expanduser", lambda text: str(self.root / "empty") if text == "~" else text):
            code, out = self.run_cli(["terminals"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("terminals=0", out)
        self.assertIn("known=0", out)


class DeviceInfoTests(CommandTestCase):
    def test_device_info_describes_the_machine_without_naming_the_customer(self):
        code, out = self.run_cli(["device-info"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertRegex(lines["dev"], r"^sha256:[0-9a-f]{64}$")
        self.assertRegex(lines["device_id"], r"^dev-[0-9a-f]{16}$")
        self.assertIn(lines["os"], ("windows", "linux", "darwin"))
        self.assertTrue(lines["arch"])
        self.assertEqual(agent.AGENT_VERSION, lines["agent"])
        self.assert_serial_is_not_written_anywhere(out)

    def test_device_info_fails_loudly_when_the_machine_has_no_identifier(self):
        self.use_os("Linux", ["", "", ""])
        code, out = self.run_cli(["device-info"])
        self.assertEqual(agent.EXIT_DEVICE, code)
        self.assertIn("error=DEVICE_UNIDENTIFIABLE", out)
        self.assertFalse((self.state / agent.DEVICE_NAME).exists(), "a blind identity is never stored")


class DashboardLoginTests(CommandTestCase):
    def snapshot(self, folder: Path, **extra) -> None:
        live = folder / "Files" / "MapsimLive"
        live.mkdir(parents=True, exist_ok=True)
        body = {"account": {"login": ACCOUNT, "server": "ICMarkets-Demo"}}
        body.update(extra)
        (live / "snapshot.json").write_text(json.dumps(body), encoding="utf-8")

    def test_without_a_lease_the_dashboard_is_not_opened(self):
        code, out = self.run_cli(["dashboard-login"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertIn("status=NOT_ACTIVE", out)

    def test_the_dashboard_login_comes_from_the_lease_key(self):
        folder = self.make_mql5(live=True)
        self.snapshot(folder)
        code, out, _ = self.activated(terminal=folder)
        self.assertEqual(agent.EXIT_OK, code)
        code, out = self.run_cli(["dashboard-login"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertEqual("OK", lines["status"])
        self.assertEqual(lines["user"], lines["password"])
        self.assertEqual("LICTEST", lines["user"], "dashes are stripped: the dashboard splits licence text on them")
        self.assertEqual("key", lines["source"])
        self.assertEqual(ACCOUNT, lines["account"])
        self.assertRegex(lines["expiry"], r"^\d{4}\.\d{2}\.\d{2} \d{2}:\d{2}$")
        self.assert_serial_is_not_written_anywhere(out)

    def test_an_exported_expert_user_wins_over_the_key(self):
        folder = self.make_mql5(live=True)
        self.snapshot(folder, report={"license": {"license_user": "MAPSIMLIVE"}})
        self.activated(terminal=folder)
        code, out = self.run_cli(["dashboard-login"])
        lines = dict(line.split("=", 1) for line in out.strip().splitlines())
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("MAPSIMLIVE", lines["user"])
        self.assertEqual("expert", lines["source"])

    def test_a_licence_without_the_dashboard_entitlement_is_refused(self):
        folder = self.make_mql5(live=True)
        self.snapshot(folder)
        self.activated(terminal=folder)
        self.rebind_lease(ent=["ENTRY_NORMAL"], dev=agent.device_id(self.state))
        code, out = self.run_cli(["dashboard-login"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertIn("status=NO_DASHBOARD", out)
        self.assertIn("does not include the dashboard", out)

    def test_an_active_licence_on_a_machine_that_never_ran_the_expert_says_what_to_do(self):
        self.activated()
        code, out = self.run_cli(["dashboard-login"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertIn("status=NO_ACCOUNT", out)
        self.assertIn("start metatrader", out.lower())

    def test_a_blocked_licence_cannot_open_the_dashboard_but_keeps_management(self):
        self.activated()
        agent.remember_refusal(self.state, "SUSPENDED", "held by support")
        code, out = self.run_cli(["dashboard-login"])
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertIn("status=NOT_ACTIVE", out)
        verdict = agent.current_verdict(self.state)
        self.assertEqual("SUSPENDED", verdict.code)
        self.assertTrue(verdict.management)


class UninstallTests(CommandTestCase):
    def test_uninstall_clears_the_machine_without_touching_the_server(self):
        folder = self.make_mql5("Bye")
        self.activated(terminal=folder)
        server = LicenseServer()
        code, out = self.run_cli(["uninstall"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("status=UNINSTALLED", out)
        self.assertEqual([], server.calls, "uninstall is a local act")
        for name in (agent.LEASE_NAME, agent.KEY_NAME, agent.KEYRING_NAME, agent.LOG_NAME):
            self.assertFalse((self.state / name).exists(), name)
        self.assertFalse((folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).exists())
        self.assertFalse((folder / "Files" / "MapsimLive" / agent.GUARD_COPY_NAME).exists())

    def test_uninstall_keeps_the_device_id_so_reactivation_works_here(self):
        """Removing the licence must not turn this machine into a stranger.

        The server binds the licence to device_id, not to the hardware fingerprint
        (issuance._bind_device). If uninstall dropped device.json, re-activating the
        same serial on the same computer minted a fresh random id and the server
        answered DEVICE_MISMATCH - "belongs to another machine". The id is the stable
        installation identity, not a credential, so uninstall keeps it and clears
        only the licence material.
        """
        self.activated()
        bound = agent.device_id(self.state)
        self.run_cli(["uninstall"], server=LicenseServer())
        self.assertTrue((self.state / agent.DEVICE_NAME).exists(), "the machine keeps its identity")
        record = json.loads((self.state / agent.DEVICE_NAME).read_text(encoding="utf-8"))
        self.assertEqual(bound, record["device_id"], "same device_id, so a rebind is not spent")
        self.assertNotIn("serial", record, "the licence material is gone from the record")
        self.assertFalse((self.state / agent.LEASE_NAME).exists())

    def test_uninstall_on_a_clean_machine_is_not_an_error(self):
        code, out = self.run_cli(["uninstall"], server=LicenseServer())
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("status=UNINSTALLED", out)

    def test_after_uninstall_the_state_reads_as_not_activated(self):
        self.activated()
        self.run_cli(["uninstall"], server=LicenseServer())
        code, out = self.run_cli(["verify", "--json"], server=LicenseServer())
        self.assertEqual(agent.EXIT_DENIED, code)
        self.assertEqual("NO_LEASE", json.loads(out.strip())["status"])

    def test_uninstall_leaves_the_terminal_list_for_the_next_install(self):
        folder = self.make_mql5("Kept")
        self.activated(terminal=folder)
        self.run_cli(["uninstall"], server=LicenseServer())
        self.assertTrue((self.state / agent.TERMINAL_LIST_NAME).exists(),
                        "the recorded MQL5 path is not a credential")


class CliPlumbingTests(CommandTestCase):
    def test_the_agent_answers_with_its_version(self):
        written = []
        with mock.patch.object(agent.sys.stdout, "write", side_effect=written.append):
            with self.assertRaises(SystemExit) as caught:
                agent.main(["--version"])
        self.assertEqual(0, caught.exception.code)
        self.assertIn(agent.AGENT_VERSION, "".join(written))

    def test_an_unknown_command_is_a_usage_error_not_a_crash(self):
        with mock.patch.object(agent.sys.stderr, "write"):
            with self.assertRaises(SystemExit) as caught:
                agent.main(["teleport"])
        self.assertEqual(2, caught.exception.code)

    def test_a_command_without_a_subcommand_is_refused(self):
        with mock.patch.object(agent.sys.stderr, "write"):
            with self.assertRaises(SystemExit) as caught:
                agent.main([])
        self.assertEqual(2, caught.exception.code)

    def test_an_unknown_product_is_refused_by_the_parser(self):
        for argv in (["activate", "--product", "gold"], ["verify", "--product", "gold"]):
            with self.subTest(argv[0]):
                with mock.patch.object(agent.sys.stderr, "write"):
                    with self.assertRaises(SystemExit) as caught:
                        agent.main(argv)
                self.assertEqual(2, caught.exception.code)

    def test_the_default_host_is_the_shop_domain(self):
        code, out, server = self.activated()
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("shop.mapsim.shop", server.calls[0].host)
        self.assertTrue(all(call.host == "shop.mapsim.shop" for call in server.calls))

    def test_an_api_url_from_the_environment_is_honoured(self):
        server = LicenseServer(account=ACCOUNT)
        with mock.patch.dict(os.environ, {"MAPSIM_API_URL": "https://staging.example.invalid"}):
            code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("staging.example.invalid", server.calls[0].host)

    def test_an_api_flag_beats_the_environment(self):
        server = LicenseServer(account=ACCOUNT)
        with mock.patch.dict(os.environ, {"MAPSIM_API_URL": "https://staging.example.invalid"}):
            code, out = self.run_cli(["--api", "https://flag.example.invalid", "activate"],
                                     stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("flag.example.invalid", server.calls[0].host)

    def test_a_missing_state_directory_is_created_by_the_first_write(self):
        deep = self.root / "deep" / "state"
        with mock.patch.dict(os.environ, {"MAPSIM_STATE_DIR": str(deep)}):
            code, out = self.run_cli(["device-info"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertTrue((deep / agent.DEVICE_NAME).exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
