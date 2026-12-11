"""Account-gate regression tests for the MAPSIM licence Agent 2.4.0.

B-122..B-129 are one defect seen from several sides: the Agent bound a licence to
a trading account it had never proved. ``_newest_snapshot`` answered "which
account?" with "whichever ``snapshot.json`` changed last", the lease's own account
was fed back as the answer, an ``ACCOUNT_REQUIRED`` refusal arrived at the menu as a
device problem, and a serial the server had not accepted yet was never kept, so the
customer had to read it out of his purchase mail again.

These tests are the other half of that fix. Each one is written against the rule in
the implementation brief, not against the code:

* §7.1  - one terminal's account is proved, or the Agent says it cannot; freshness is
  configured, justified, and stale evidence is never used silently;
* §7.2  - identify, read, validate, display, confirm, manual entry on failure, send;
* §7.3  - a refused activation keeps its serial, and ``refresh`` retries it;
* §7.5  - licence state is never silently overwritten, and a removal takes all of it;
* §6.5  - the six answers of the account family stay six separate exit codes;
* §6.1  - the Agent blocks what it can prove wrong locally and lets the server decide
  the rest, which is why some of these tests assert that a call WAS made.

Everything runs offline through ``tests/support.py``; no socket, no real keyring.
"""

from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path
from unittest import mock

from support import AgentTestCase, FakeStdin, LicenseServer, agent

CODE = "MAPSIM-3Q7F-HJKM-NPQR-STVW"
CODE2 = "MAPSIM-4Q7F-HJKM-NPQR-STVW"
PLAIN = "3Q7FHJKMNPQRSTVW"
PLAIN2 = "4Q7FHJKMNPQRSTVW"
ACCOUNT = "8000123"
OTHER = "9000456"
BROKER = "ICMarkets-Live"


class FakeTTY(FakeStdin):
    """A console rather than a pipe: this is the one case §7.2 asks about."""

    def isatty(self) -> bool:
        return True


class GateTestCase(AgentTestCase):
    """Terminals that report an account, and a licence host that answers."""

    def snapshot(self, folder: Path, login: str, *, broker: str = "", kind: str = "", age: int = 0) -> Path:
        """Write ``snapshot.json`` the way the Expert exports it, at a chosen age."""
        path = folder / "Files" / "MapsimLive" / "snapshot.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        account: dict = {"login": login}
        if broker:
            account["server"] = broker
        if kind:
            account["account_type"] = kind
        path.write_text(json.dumps({"account": account}), encoding="utf-8")
        if age:
            moment = time.time() - age
            os.utime(path, (moment, moment))
        return path

    def terminal(self, name: str, login: str, **over) -> Path:
        """A recorded terminal whose Expert is reporting ``login``."""
        folder = self.make_mql5(name, live=True)
        self.snapshot(folder, login, **over)
        agent.record_terminals(self.state, [folder])
        return folder

    def ask(self, text: str) -> None:
        """Put a real console in front of the Agent, holding ``text`` as the answer.

        ``run_cli`` is left without ``stdin_text`` on purpose: the serial then has to
        come from ``--serial``, which is the only shape where a person is typing.
        """
        patcher = mock.patch.object(sys, "stdin", FakeTTY(text))
        patcher.start()
        self.addCleanup(patcher.stop)

    def rebind(self, login: str) -> dict:
        """Rewrite the stored lease with this machine's own ``K_local``, the way a
        licence that was bound on another account arrives after an upgrade."""
        return self.write_lease(key=agent.KeyStore(self.state).load(), acct=login)

    def lines(self, out: str) -> list[str]:
        return out.splitlines()


# =====================================================================
# §7.1 - which terminal is this licence for
# =====================================================================
class EvidenceSelectionTests(GateTestCase):
    def test_a_machine_with_nothing_recorded_reports_missing(self):
        evidence = agent.account_evidence(self.state)
        self.assertEqual("missing", evidence["state"])
        self.assertEqual("", evidence["login"])
        self.assertEqual([], evidence["candidates"])
        self.assertIn("no snapshot yet", evidence["note"])

    def test_a_single_fresh_snapshot_is_detected(self):
        folder = self.terminal("MetaTrader 5", ACCOUNT, broker=BROKER, kind="real")
        evidence = agent.account_evidence(self.state)
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(ACCOUNT, evidence["login"])
        self.assertEqual(BROKER, evidence["broker"])
        self.assertEqual("real", evidence["account_type"])
        self.assertEqual(str(folder), evidence["folder"])
        self.assertLessEqual(evidence["age"], 5)
        self.assertEqual("snapshot", evidence["source"])

    def test_the_newest_file_no_longer_answers_when_two_terminals_disagree(self):
        """B-123, stated as the test the old code could not pass.

        The second folder is the newest one, so the previous implementation would
        have bound this licence to ``OTHER`` on mtime alone. Nothing here prefers a
        folder: two fresh, different answers are a question for the customer.
        """
        self.terminal("First", ACCOUNT, age=10)
        self.terminal("Second", OTHER, age=1)
        evidence = agent.account_evidence(self.state)
        self.assertEqual("ambiguous", evidence["state"])
        self.assertEqual("", evidence["login"])
        self.assertEqual("", evidence["folder"])
        self.assertEqual(2, len(evidence["candidates"]))
        self.assertIn("--terminal", evidence["note"])
        self.assertIn(f"={ACCOUNT}", evidence["note"])

    def test_the_account_the_lease_carries_only_disambiguates(self):
        self.terminal("First", ACCOUNT, age=10)
        self.terminal("Second", OTHER, age=1)
        evidence = agent.account_evidence(self.state, bound_login=OTHER)
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(OTHER, evidence["login"])
        self.assertIn("matched the account this licence is already registered for", evidence["note"])

    def test_a_bound_account_matching_neither_candidate_leaves_the_choice_open(self):
        """B-129: the lease is evidence, not an answer.

        Honouring a bound account that no terminal reports would let a moved Expert
        re-sign itself onto the number it moved away from, forever.
        """
        self.terminal("First", ACCOUNT)
        self.terminal("Second", OTHER)
        evidence = agent.account_evidence(self.state, bound_login="7777777")
        self.assertEqual("ambiguous", evidence["state"])
        self.assertEqual("", evidence["login"])
        self.assertIn("none is the account the lease carries", evidence["note"])

    def test_terminals_that_agree_are_one_answer_and_not_an_ambiguity(self):
        """Agreement is not guessing: refusing to bind here would fail the common case."""
        self.terminal("First", ACCOUNT, age=120)
        self.terminal("Second", ACCOUNT, age=5)
        evidence = agent.account_evidence(self.state)
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(ACCOUNT, evidence["login"])
        self.assertEqual("Second", Path(evidence["folder"]).parent.name)
        self.assertIn("every reporting terminal names the same account", evidence["note"])

    def test_a_dead_terminal_cannot_contradict_a_live_one(self):
        """Only folders inside the window get a vote, so a weekend is not an ambiguity."""
        self.terminal("Live", ACCOUNT, age=60)
        self.terminal("Abandoned", OTHER, age=4 * 86400)
        evidence = agent.account_evidence(self.state)
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(ACCOUNT, evidence["login"])
        self.assertEqual(2, len(evidence["candidates"]))

    def test_two_stale_and_different_answers_are_still_an_ambiguity(self):
        self.terminal("Old", ACCOUNT, age=4 * 86400)
        self.terminal("Older", OTHER, age=9 * 86400)
        evidence = agent.account_evidence(self.state)
        self.assertEqual("ambiguous", evidence["state"])

    def test_a_terminal_this_machine_never_heard_of_is_unknown(self):
        self.terminal("First", ACCOUNT)
        ghost = self.root / "terminals" / "Ghost" / "MQL5"
        evidence = agent.account_evidence(self.state, terminal=str(ghost))
        self.assertEqual("unknown", evidence["state"])
        self.assertEqual("", evidence["login"])
        self.assertIn("not a registered terminal", evidence["note"])
        self.assertIn("First", evidence["note"], "the answer has to list what IS known")

    def test_a_folder_that_names_no_account_is_not_an_answer(self):
        folder = self.terminal("First", ACCOUNT)
        self.snapshot(folder, "")
        evidence = agent.account_evidence(self.state)
        self.assertEqual("missing", evidence["state"])
        self.assertIn("none naming an account", evidence["note"])

    def test_a_snapshot_that_cannot_be_read_is_counted_as_unreadable(self):
        folder = self.terminal("First", ACCOUNT)
        (folder / "Files" / "MapsimLive" / "snapshot.json").write_text("{not json", encoding="utf-8")
        evidence = agent.account_evidence(self.state)
        self.assertEqual("missing", evidence["state"])
        self.assertEqual(1, evidence["unreadable"])
        self.assertIn("1 unreadable", evidence["note"])

    def test_the_licence_panel_of_the_report_is_preferred_over_the_plain_field(self):
        folder = self.terminal("First", OTHER)
        path = folder / "Files" / "MapsimLive" / "snapshot.json"
        body = json.loads(path.read_text(encoding="utf-8"))
        body["report"] = {"license": {"account_login_terminal": ACCOUNT}}
        path.write_text(json.dumps(body), encoding="utf-8")
        self.assertEqual(ACCOUNT, agent.account_evidence(self.state)["login"])

    def test_the_flag_selects_the_folder_and_is_never_replaced_by_another_answer(self):
        self.terminal("First", ACCOUNT, age=1)
        second = self.terminal("Second", OTHER, age=1)
        evidence = agent.account_evidence(self.state, terminal=str(second))
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(OTHER, evidence["login"])
        self.assertEqual(1, len(evidence["candidates"]))


# =====================================================================
# §7.1 - the freshness ceiling, and what a stale answer may be used for
# =====================================================================
class FreshnessTests(GateTestCase):
    def test_the_default_window_covers_a_weekend_and_nothing_longer(self):
        self.assertEqual(3 * 86400, agent.SNAPSHOT_FRESH_SECONDS)
        self.assertEqual(agent.SNAPSHOT_FRESH_SECONDS, agent.max_snapshot_age())

    def test_two_days_without_a_tick_is_still_current(self):
        """Friday close to Sunday is the routine case; refusing it would refuse real users."""
        self.terminal("First", ACCOUNT, age=2 * 86400)
        self.assertEqual("detected", agent.account_evidence(self.state)["state"])

    def test_a_week_old_snapshot_is_named_as_stale_rather_than_used_quietly(self):
        self.terminal("First", ACCOUNT, age=7 * 86400)
        evidence = agent.account_evidence(self.state)
        self.assertEqual("stale", evidence["state"])
        self.assertEqual(ACCOUNT, evidence["login"], "reported, not invented - the label is the point")
        self.assertIn("past the", evidence["note"])
        self.assertIn(str(agent.SNAPSHOT_FRESH_SECONDS), evidence["note"])

    def test_the_window_can_be_widened_by_the_caller_in_both_directions(self):
        self.terminal("First", ACCOUNT, age=7 * 86400)
        self.assertEqual("detected", agent.account_evidence(self.state, max_age=30 * 86400)["state"])
        self.terminal("Second", OTHER, age=60)
        # Tightening it also tightens the ambiguity vote: only ``Second`` still counts.
        evidence = agent.account_evidence(self.state, max_age=120)
        self.assertEqual("detected", evidence["state"])
        self.assertEqual(OTHER, evidence["login"])

    def test_the_environment_variable_moves_the_window_for_a_technician(self):
        with mock.patch.dict(os.environ, {agent.SNAPSHOT_AGE_ENV: "604800"}):
            self.assertEqual(604800, agent.max_snapshot_age())
            self.assertEqual(30, agent.max_snapshot_age(30), "an explicit flag outranks the environment")

    def test_an_impossible_window_is_refused_instead_of_switching_the_check_off(self):
        for raw in ("soon", "-5", "1.5"):
            with self.subTest(raw=raw):
                with mock.patch.dict(os.environ, {agent.SNAPSHOT_AGE_ENV: raw}):
                    with self.assertRaises(agent.AgentError) as caught:
                        agent.max_snapshot_age()
                    self.assertEqual("BAD_CONFIG", caught.exception.code)


# =====================================================================
# §6.5 and §7.2 - what the Agent refuses to send, and what it lets the server answer
# =====================================================================
class ActivationGateTests(GateTestCase):
    def test_an_ambiguous_machine_stops_before_the_server_is_asked(self):
        """Refusing to guess is the fix; 19 is a different screen from 17 (§6.5)."""
        self.terminal("First", ACCOUNT)
        self.terminal("Second", OTHER)
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_ACCOUNT_AMBIGUOUS, code)
        self.assertEqual([], server.calls, "a licence must not be bound to a guessed account")
        self.assertFalse((self.state / agent.LEASE_NAME).exists())
        self.assertIn("error=ACCOUNT_AMBIGUOUS", self.lines(out))
        self.assertFalse(agent.refusal_record(self.state), "the machine never asked, so nothing was refused")

    def test_an_unregistered_account_is_still_taken_to_the_server(self):
        """§6.1: the server is the enforcement point, and "no evidence yet" is evidence.

        A customer who registered his account on the portal and has not started
        MetaTrader once must reach the host and get ``ACCOUNT_REQUIRED`` from it, which
        is the answer the menu can turn into a step. Blocking locally would only make
        the legitimate order of operations impossible.
        """
        server = LicenseServer(gate=1, gate_block={"policy": "account-required", "applies": True})
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        call = server.call_for("/v1/activate")
        self.assertEqual("", call.body["login"])
        self.assertIn("account_state=missing", self.lines(out))
        self.assertIn("account_source=none", self.lines(out))

    def test_the_account_answers_keep_their_own_exit_codes(self):
        """One 409 was three different problems; only ``DEVICE_MISMATCH`` is a device."""
        self.terminal("First", ACCOUNT, broker=BROKER)
        table = (
            ("ACCOUNT_REQUIRED", 409, agent.EXIT_ACCOUNT_REQUIRED),
            ("ACCOUNT_MISMATCH", 409, agent.EXIT_ACCOUNT_MISMATCH),
            ("DEVICE_MISMATCH", 409, agent.EXIT_MISMATCH),
            ("LICENSE_EXPIRED", 403, agent.EXIT_REVOKED),
            ("REVOKED", 403, agent.EXIT_REVOKED),
        )
        for name, status, expected in table:
            with self.subTest(code=name):
                server = LicenseServer(refusals=[("", status, {"error": {"code": name, "message": "for the test"}})])
                code, out = self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)
                self.assertEqual(expected, code)
                self.assertIn(f"error={name}", self.lines(out))
                self.assertEqual(1, len(server.calls), "the server was the one that answered")

    def test_the_exit_codes_of_the_account_family_do_not_collide(self):
        values = (
            agent.EXIT_ACCOUNT_REQUIRED,
            agent.EXIT_ACCOUNT_MISMATCH,
            agent.EXIT_ACCOUNT_AMBIGUOUS,
            agent.EXIT_MISMATCH,
            agent.EXIT_REJECT,
        )
        self.assertEqual(len(values), len(set(values)))
        # The account answers are remembered but must never reach ``locked_verdict``.
        for name in agent.ACCOUNT_CODES:
            self.assertNotIn(name, agent.LOCK_CODES)

    def test_an_account_refusal_is_remembered_without_becoming_a_lock(self):
        """The menu has to keep saying "register your account" after it closes - without
        inventing a lock the server never signed (I-3: management rights stand)."""
        self.terminal("First", ACCOUNT, broker=BROKER)
        first = LicenseServer(account=ACCOUNT, echo_account=True)
        code, _ = self.run_cli(["activate", "--serial", CODE, "--yes"], server=first)
        self.assertEqual(agent.EXIT_OK, code)
        lease = (self.state / agent.LEASE_NAME).read_bytes()

        second = LicenseServer(refusals=[("/v1/refresh", 409, {"error": {"code": "ACCOUNT_REQUIRED", "message": "register it"}})])
        code, out = self.run_cli(["refresh", "--force", "--serial", CODE], server=second)
        self.assertEqual(agent.EXIT_ACCOUNT_REQUIRED, code)
        self.assertIn("error=ACCOUNT_REQUIRED", self.lines(out))
        self.assertEqual(lease, (self.state / agent.LEASE_NAME).read_bytes())

        code, out = self.run_cli(["status"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("refusal=ACCOUNT_REQUIRED", self.lines(out))
        self.assertIn("refusal_message=register it", self.lines(out))
        self.assertIn("status=ACTIVE", self.lines(out), "a remembered account answer must not downgrade the lease")
        code, out = self.run_cli(["verify", "--json"])
        self.assertEqual(agent.EXIT_OK, code)
        body = json.loads(out)
        self.assertTrue(body["entries"])
        self.assertTrue(body["management"])

    def test_the_gate_answer_from_the_server_is_carried_out_to_the_menu(self):
        block = {
            "policy": "account-required",
            "applies": True,
            "enforced": False,
            "bound": True,
            "registered": False,
            "legacy_enforce_at": 0,
            "reason": "the legacy deadline has not been set",
        }
        server = LicenseServer(account=ACCOUNT, echo_account=True, gate=0, gate_block=block)
        self.terminal("First", ACCOUNT, broker=BROKER)
        code, out = self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        lines = self.lines(out)
        self.assertIn("gate_policy=account-required", lines)
        self.assertIn("gate_applies=1", lines)
        self.assertIn("gate_enforced=0", lines)
        self.assertIn("gate_bound=1", lines)
        self.assertIn("gate_registered=0", lines)
        self.assertIn("gate_legacy_enforce_at=0", lines)
        self.assertIn("gate_legacy_enforce_at_utc=-", lines)
        self.assertIn("gate_reason=the legacy deadline has not been set", lines)

    def test_an_older_host_that_says_nothing_about_the_gate_prints_nothing(self):
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        self.terminal("First", ACCOUNT, broker=BROKER)
        code, out = self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertNotIn("gate_policy", out)
        self.assertNotIn("gate_reason", out)
        self.assertIn("gate_signed=-", self.lines(out), "no decision, not a decision to exempt")

    def test_a_lease_signed_without_the_gate_bit_is_not_read_as_exempt(self):
        """``None`` and ``0`` are different facts, and flattening them is how an unbound
        licence survives an upgrade (D-120)."""
        self.install_key()
        self.install_ring()
        self.write_lease(acct=ACCOUNT)
        self.assertIsNone(agent.current_verdict(self.state).gate_signed)
        self.assertIn("gate_signed=-", self.lines(self.run_cli(["status"])[1]))
        self.write_lease(acct=ACCOUNT, gate=0)
        self.assertEqual(0, agent.current_verdict(self.state).gate_signed)
        self.assertIn("gate_signed=0", self.lines(self.run_cli(["status"])[1]))
        self.write_lease(acct=ACCOUNT, gate=1)
        self.assertIn("gate_signed=1", self.lines(self.run_cli(["status"])[1]))

    def test_the_log_names_the_evidence_a_binding_rests_on(self):
        self.terminal("First", ACCOUNT, broker=BROKER, kind="real")
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)[0])
        log = self.read(agent.LOG_NAME)
        self.assertIn("ACTIVATE ok", log)
        self.assertIn(f"account={ACCOUNT}", log)
        self.assertIn("source=snapshot", log)
        self.assertIn("state=detected", log)
        self.assertNotIn(PLAIN, log)


# =====================================================================
# §7.3 - a refused activation must be retryable without the customer
# =====================================================================
class RetryTests(GateTestCase):
    def test_a_refused_activation_keeps_the_serial(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        server = LicenseServer(refusals=[("/v1/activate", 409, {"error": {"code": "ACCOUNT_REQUIRED", "message": "register"}})])
        code, _ = self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)
        self.assertEqual(agent.EXIT_ACCOUNT_REQUIRED, code)
        self.assertFalse((self.state / agent.LEASE_NAME).exists())
        self.assertEqual(CODE, agent.stored_serial(self.state), "the retry material survives the refusal")

    def test_refresh_retries_the_activation_once_the_account_exists(self):
        """No reinstall, and no second reading of the purchase mail (§7.3).

        The empty stdin is the assertion: nothing else can supply a serial here.
        """
        self.terminal("First", ACCOUNT, broker=BROKER)
        refused = LicenseServer(refusals=[("/v1/activate", 409, {"error": {"code": "ACCOUNT_REQUIRED", "message": "register"}})])
        self.assertEqual(agent.EXIT_ACCOUNT_REQUIRED, self.run_cli(["activate"], stdin_text=CODE + "\n", server=refused)[0])

        after = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["refresh"], stdin_text="", server=after)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("retry=activating with the serial this machine already holds", self.lines(out))
        self.assertTrue((self.state / agent.LEASE_NAME).exists())
        self.assertEqual(ACCOUNT, after.call_for("/v1/activate").body["login"])
        self.assertNotIn("SERIAL_VIA_ARGV", self.read(agent.LOG_NAME), "the serial came from this machine, not a command line")

    def test_a_second_refusal_leaves_the_machine_exactly_as_it_was(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        first = LicenseServer(refusals=[("/v1/activate", 409, {"error": {"code": "ACCOUNT_REQUIRED", "message": "register"}})])
        self.run_cli(["activate"], stdin_text=CODE + "\n", server=first)
        state = sorted(str(item.relative_to(self.root)) for item in self.root.rglob("*") if item.is_file())
        second = LicenseServer(refusals=[("/v1/activate", 409, {"error": {"code": "ACCOUNT_REQUIRED", "message": "still"}})])
        code, _ = self.run_cli(["refresh"], stdin_text="", server=second)
        self.assertEqual(agent.EXIT_ACCOUNT_REQUIRED, code)
        self.assertEqual(CODE, agent.stored_serial(self.state))
        self.assertFalse((self.state / agent.LEASE_NAME).exists())
        self.assertEqual(state, sorted(str(item.relative_to(self.root)) for item in self.root.rglob("*") if item.is_file()),
                         "a retry must not scatter files")

    def test_a_scheduled_refresh_still_reports_a_missing_serial_as_not_activated(self):
        """The retry only exists for a machine that holds a serial; the old advice stands
        for one that has never been given anything."""
        code, out = self.run_cli(["refresh"], stdin_text="", server=LicenseServer())
        self.assertEqual(agent.EXIT_SERIAL_INVALID, code)
        self.assertIn("error=not_activated", self.lines(out))


# =====================================================================
# §7.2 steps 4-6 - display, confirmation, manual entry
# =====================================================================
class ManualEntryTests(GateTestCase):
    def test_a_typed_account_outranks_the_snapshot_and_says_so(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        server = LicenseServer(account="9999999", echo_account=True)
        code, out = self.run_cli(["activate", "--login", "9999999", "--broker", "Another Ltd"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        call = server.call_for("/v1/activate")
        self.assertEqual("9999999", call.body["login"])
        self.assertEqual("Another Ltd", call.body["broker"])
        self.assertIn("account_source=manual", self.lines(out))
        self.assertIn(f"the Expert reports {ACCOUNT} but 9999999 was given", out)

    def test_a_typo_never_reaches_the_server(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        for raw in ("x", "!oops", "12345678901234567890123456789012345"):
            with self.subTest(raw=raw):
                server = LicenseServer()
                code, out = self.run_cli(["activate", "--login", raw], stdin_text=CODE + "\n", server=server)
                self.assertEqual(agent.EXIT_REJECT, code)
                self.assertIn("error=ACCOUNT_INVALID", self.lines(out))
                self.assertEqual([], server.calls)

    def test_an_impossible_snapshot_is_not_forwarded_as_an_account(self):
        """Detection that cannot be stored is reported as no evidence, not as a server error."""
        self.terminal("First", "!oops")
        server = LicenseServer(echo_account=True)
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual("", server.call_for("/v1/activate").body["login"])
        self.assertIn("not a valid MT5 login", out)
        self.assertIn("account_source=none", self.lines(out))

    def test_manual_entry_is_still_possible_when_the_only_snapshot_is_stale(self):
        """§7.2 step 6: the stale label is exactly the case manual entry exists for."""
        self.terminal("First", ACCOUNT, broker=BROKER, age=9 * 86400)
        server = LicenseServer(echo_account=True)
        code, out = self.run_cli(["activate", "--login", ACCOUNT], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("account_source=manual", self.lines(out))
        self.assertIn(ACCOUNT, server.call_for("/v1/activate").body["login"])


class ConfirmationTests(GateTestCase):
    def test_a_person_at_the_console_is_shown_the_account_and_asked(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.ask("n\n")
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["activate", "--serial", CODE], server=server)
        self.assertEqual(agent.EXIT_REJECT, code)
        self.assertIn(f"detected account={ACCOUNT} broker={BROKER}", out)
        self.assertIn("is this the account the licence will trade on?", out)
        self.assertIn("error=ACCOUNT_DECLINED", self.lines(out))
        self.assertIn("account_confirmed=no", self.lines(out))
        self.assertIn("ACCOUNT_CONFIRM=no", self.read(agent.LOG_NAME))
        self.assertEqual([], server.calls)
        self.assertFalse((self.state / agent.LEASE_NAME).exists())

    def test_an_agreement_completes_the_activation(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.ask("y\n")
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["activate", "--serial", CODE], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("account_confirmed=yes", self.lines(out))
        self.assertTrue((self.state / agent.LEASE_NAME).exists())

    def test_yes_skips_a_question_nobody_is_there_to_answer(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.ask("")
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["activate", "--serial", CODE, "--yes"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertNotIn("is this the account", out)

    def test_a_piped_activation_is_never_blocked_by_an_unanswerable_question(self):
        """The installer and the scheduled task pipe the serial; hanging there would be
        a new way to fail an activation that was about to work."""
        self.terminal("First", ACCOUNT, broker=BROKER)
        server = LicenseServer(account=ACCOUNT, echo_account=True)
        code, out = self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertNotIn("is this the account", out)

    def test_no_confirmation_is_asked_when_there_is_nothing_to_confirm(self):
        self.ask("n\n")
        server = LicenseServer(account=ACCOUNT)
        code, _ = self.run_cli(["activate", "--serial", CODE], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual(1, sum(1 for call in server.calls if call.path == "/v1/activate"))


# =====================================================================
# §7.5 - licence state is never silently overwritten
# =====================================================================
class LicenceStateTests(GateTestCase):
    def test_a_second_licence_does_not_erase_the_first(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer(echo_account=True))[0])
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE2 + "\n", server=LicenseServer(echo_account=True))[0])
        self.assertEqual(2, len(agent.licence_records(self.state)))
        self.assertEqual([CODE2, CODE], agent.stored_serials(self.state), "the active licence comes first")
        device = self.read(agent.DEVICE_NAME)
        self.assertNotIn(PLAIN, device)
        self.assertNotIn(PLAIN2, device)
        self.assertIn("licences=2", self.lines(self.run_cli(["status"])[1]))

    def test_a_refused_second_licence_does_not_take_over_a_trading_machine(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer(echo_account=True))[0])
        lease = (self.state / agent.LEASE_NAME).read_bytes()
        slot = self.json(agent.DEVICE_NAME)[agent.ACTIVE_SLOT_FIELD]

        refused = LicenseServer(refusals=[("/v1/activate", 409, {"error": {"code": "ACCOUNT_MISMATCH", "message": "not yours"}})])
        code, _ = self.run_cli(["activate"], stdin_text=CODE2 + "\n", server=refused)
        self.assertEqual(agent.EXIT_ACCOUNT_MISMATCH, code)
        self.assertEqual(lease, (self.state / agent.LEASE_NAME).read_bytes())
        self.assertEqual(CODE, agent.stored_serial(self.state))
        self.assertEqual(slot, self.json(agent.DEVICE_NAME)[agent.ACTIVE_SLOT_FIELD])
        self.assertEqual(2, len(agent.licence_records(self.state)), "known, not promoted")

    def test_uninstall_destroys_every_licence_the_machine_held(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer(echo_account=True))
        self.run_cli(["activate"], stdin_text=CODE2 + "\n", server=LicenseServer(echo_account=True))
        self.assertEqual(2, len(agent.forget_licences(self.state)))
        device_id = self.json(agent.DEVICE_NAME)["device_id"]
        code, out = self.run_cli(["uninstall"])
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn("status=UNINSTALLED", self.lines(out))
        self.assertEqual([], agent.licence_records(self.state))
        self.assertEqual([], agent.stored_serials(self.state))
        self.assertEqual(device_id, self.json(agent.DEVICE_NAME)["device_id"], "the machine identity is not a credential")
        for path in self.root.rglob("*"):
            if path.is_file():
                body = path.read_text(encoding="utf-8", errors="replace")
                self.assertNotIn(PLAIN, body, f"{path.name} still carries a serial")
                self.assertNotIn(PLAIN2, body, f"{path.name} still carries a serial")


# =====================================================================
# §7.2 reporting - the menu must be able to say all of this without an activation
# =====================================================================
class ReportingTests(GateTestCase):
    def test_the_evidence_command_answers_without_the_network(self):
        self.terminal("First", ACCOUNT, broker=BROKER, kind="demo")
        server = LicenseServer()
        code, out = self.run_cli(["account-evidence"], server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual([], server.calls, "a technician may run this mid-incident")
        lines = self.lines(out)
        self.assertIn("account_state=detected", lines)
        self.assertIn(f"account_login={ACCOUNT}", lines)
        self.assertIn(f"account_broker={BROKER}", lines)
        self.assertIn("account_type=demo", lines)
        self.assertIn("account_source=snapshot", lines)
        self.assertIn("lease_account=-", lines)
        self.assertIn("bound=no", lines)
        self.assertIn("gate_signed=-", lines)
        self.assertIn("terminals=1", lines)
        self.assertIn("status=OK", lines)
        self.assertIn(f"account_max_age={agent.SNAPSHOT_FRESH_SECONDS}", lines)

    def test_the_evidence_command_lists_the_candidates_when_it_cannot_choose(self):
        first = self.terminal("First", ACCOUNT, age=30)
        second = self.terminal("Second", OTHER, age=1)
        code, out = self.run_cli(["account-evidence"], server=LicenseServer())
        self.assertEqual(agent.EXIT_ACCOUNT_AMBIGUOUS, code)
        lines = self.lines(out)
        self.assertIn("account_state=ambiguous", lines)
        self.assertIn("status=NO_ACCOUNT", lines)
        candidates = [line for line in lines if line.startswith("account_candidate=")]
        self.assertEqual(2, len(candidates))
        for line, folder, login in zip(candidates, (first, second), (ACCOUNT, OTHER)):
            index, path, name, age, fresh = line.split("=", 1)[1].split("|")
            self.assertEqual(str(folder), path)
            self.assertEqual(login, name)
            self.assertEqual("fresh", fresh)
            self.assertLess(int(age), 120)

    def test_the_evidence_command_reports_a_bad_window_instead_of_choosing_a_folder(self):
        self.terminal("First", ACCOUNT)
        with mock.patch.dict(os.environ, {agent.SNAPSHOT_AGE_ENV: "soon"}):
            code, out = self.run_cli(["account-evidence"], server=LicenseServer())
        self.assertEqual(agent.EXIT_REJECT, code)
        self.assertIn("error=BAD_CONFIG", self.lines(out))
        self.assertIn("whole number of seconds", out)

    def test_status_keeps_the_licence_account_and_the_terminal_account_apart(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        server = LicenseServer(echo_account=True)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)[0])
        self.rebind(OTHER)
        code, out = self.run_cli(["status"])
        self.assertEqual(agent.EXIT_OK, code)
        lines = self.lines(out)
        self.assertIn(f"lease_account={OTHER}", lines, "what the licence is registered for")
        self.assertIn(f"account_login={ACCOUNT}", lines, "what this terminal reports now")
        self.assertIn("account_state=detected", lines)
        self.assertIn("licences=1", lines)
        self.assertIn(f"agent={agent.AGENT_VERSION}", lines)

    def test_verify_carries_the_same_two_facts_in_json(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        server = LicenseServer(echo_account=True)
        self.run_cli(["activate"], stdin_text=CODE + "\n", server=server)
        code, out = self.run_cli(["verify", "--json"])
        self.assertEqual(agent.EXIT_OK, code)
        body = json.loads(out)
        self.assertEqual(ACCOUNT, body["lease_account"])
        self.assertEqual(ACCOUNT, body["account"])
        self.assertEqual("detected", body["account_state"])
        self.assertIsNone(body["gate_signed"])

    def test_the_dashboard_refuses_to_guess_between_two_terminals(self):
        """The dashboard cross-checks this value against the Expert, so a guessed account
        is worse than no account: it looks like a broken licence."""
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer())[0])
        self.terminal("Second", OTHER, broker=BROKER)
        code, out = self.run_cli(["dashboard-login"], server=LicenseServer())
        self.assertEqual(agent.EXIT_DENIED, code)
        lines = self.lines(out)
        self.assertIn("status=NO_ACCOUNT", lines)
        self.assertIn("account_state=ambiguous", lines)
        self.assertIn("account-evidence --terminal", out)

    def test_the_dashboard_reads_the_account_of_the_terminal_the_licence_was_bound_to(self):
        self.terminal("First", ACCOUNT, broker=BROKER)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer(account=ACCOUNT))[0])
        self.terminal("Second", OTHER, broker=BROKER)
        code, out = self.run_cli(["dashboard-login"], server=LicenseServer())
        self.assertEqual(agent.EXIT_OK, code)
        self.assertIn(f"account={ACCOUNT}", self.lines(out), "the lease resolves the disagreement, it is never the answer")

    def test_the_refresh_reports_the_terminal_truth_rather_than_the_lease(self):
        """B-129: a moved Expert has to be able to re-bind itself, so the account the
        lease carries is never echoed back onto the wire."""
        folder = self.terminal("First", ACCOUNT, broker=BROKER)
        self.assertEqual(agent.EXIT_OK, self.run_cli(["activate"], stdin_text=CODE + "\n", server=LicenseServer(account=ACCOUNT))[0])
        self.rebind(OTHER)
        server = LicenseServer(account=OTHER, echo_account=True)
        code, out = self.run_cli(["refresh", "--force"], stdin_text="", server=server)
        self.assertEqual(agent.EXIT_OK, code)
        self.assertEqual(ACCOUNT, server.call_for("/v1/refresh").body["login"])
        self.assertIn(f"account_terminal={folder}", self.lines(out))
        self.assertEqual(ACCOUNT, agent.current_verdict(self.state).lease_account)
