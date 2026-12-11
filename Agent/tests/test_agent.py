"""Unit-level tests for the MAPSIM licence Agent 2.3.2.

They cover the parts that must never regress silently: the serial form the
server hashes, the Ed25519 verifier, the secret storage, the device identity,
and the 5.7 decision order that turns a lease into a verdict.

See ``support.py`` for how the Agent is loaded in isolation.
"""

from __future__ import annotations

import argparse
import ast
import base64
import hashlib
import hmac
import json
import os
import sys
import time
import unittest
import urllib.error
import urllib.request
from unittest import mock

from support import (
    AGENT_PATH,
    KEYS,
    KID,
    OTHER_KID,
    PRIMARY,
    REAL_DPAPI,
    SECONDARY,
    AgentTestCase,
    LicenseServer,
    agent,
    envelope_for,
    lease_payload,
    ring_with,
    with_stamp,
    xor_dpapi,
)

AGENT_SOURCE = AGENT_PATH.read_text(encoding="utf-8")
CODE = "MAPSIM-3Q7F-HJKM-NPQR-STVW"
PLAIN = "3Q7FHJKMNPQRSTVW"  # 16 symbols, none of I L O U which the alphabet omits


class PackagingTests(AgentTestCase):
    def test_module_level_imports_are_stdlib_only(self):
        """PyInstaller must freeze this file with no extra wheels on three OSes."""
        imported = set()
        for node in ast.parse(AGENT_SOURCE).body:
            if isinstance(node, ast.Import):
                imported.update(alias.name.split(".")[0] for alias in node.names)
            elif isinstance(node, ast.ImportFrom) and not node.level:
                imported.add(node.module.split(".")[0])
        outside = sorted(imported - set(sys.stdlib_module_names))
        self.assertEqual([], outside, f"non-stdlib top level import: {outside}")

    def test_version_is_a_plain_triple(self):
        self.assertRegex(agent.AGENT_VERSION, r"^\d+\.\d+\.\d+$")

    def test_exit_codes_are_distinct(self):
        codes = [getattr(agent, name) for name in dir(agent) if name.startswith("EXIT_")]
        self.assertEqual(len(codes), len(set(codes)), "two exit codes share a number")

    def test_the_documented_commands_are_the_registered_ones(self):
        parser = agent.build_parser()
        action = next(a for a in parser._actions if isinstance(a, argparse._SubParsersAction))
        self.assertEqual(
            {"activate", "refresh", "verify", "status", "uninstall", "device-info", "link-terminal",
             "terminals", "dashboard-login", "account-evidence"},
            set(action.choices),
        )


class Ed25519Tests(AgentTestCase):
    RFC_SEED = bytes.fromhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
    RFC_PUBLIC = bytes.fromhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    RFC_SIGNATURE = bytes.fromhex(
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155"
        "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"
    )

    def test_agent_verifies_an_rfc_8032_signature(self):
        """Test vector 1 of RFC 8032 section 7.1."""
        self.assertTrue(agent.ed25519_verify(self.RFC_PUBLIC, b"", self.RFC_SIGNATURE))

    def test_the_test_signer_is_the_reference_algorithm(self):
        """The suite's own signer must be RFC-correct, or it proves nothing."""
        signer = type(PRIMARY)(self.RFC_SEED)
        self.assertEqual(self.RFC_PUBLIC, signer.public)
        self.assertEqual(self.RFC_SIGNATURE, signer.sign(b""))

    def test_a_signature_over_a_different_message_fails(self):
        self.assertFalse(agent.ed25519_verify(self.RFC_PUBLIC, b"x", self.RFC_SIGNATURE))

    def test_another_key_fails(self):
        self.assertFalse(agent.ed25519_verify(SECONDARY.public, b"", PRIMARY.sign(b"")))

    def test_wrong_length_material_fails(self):
        self.assertFalse(agent.ed25519_verify(b"short", b"", self.RFC_SIGNATURE))
        self.assertFalse(agent.ed25519_verify(self.RFC_PUBLIC, b"", self.RFC_SIGNATURE[:40]))

    def test_the_lease_signature_covers_the_canonical_bytes(self):
        payload = lease_payload()
        envelope = envelope_for(payload)
        self.assertTrue(
            agent.ed25519_verify(
                PRIMARY.public, agent.canonical_bytes(payload), base64.b64decode(envelope["sig"])
            )
        )


class SerialTests(AgentTestCase):
    def test_normalise_drops_prefix_separators_and_case(self):
        for form in (CODE, CODE.lower(), f"  MAPSIM {PLAIN[:4]} {PLAIN[4:8]} {PLAIN[8:12]} {PLAIN[12:]} ",
                     f"mapsim{PLAIN.lower()}"):
            self.assertEqual(PLAIN, agent.normalise_serial(form), form)

    def test_valid_forms(self):
        self.assertTrue(agent.serial_ok(CODE))
        self.assertTrue(agent.serial_ok(PLAIN.lower()))  # bare and unprefixed is still one serial

    def test_wrong_length_is_rejected(self):
        for short in ("MAPSIM-3Q7F-HJKM-NPQR-STV", "", f"{CODE}-X", "MAPSIM-3Q7F-HJKM-NPQR-STVW-9"):
            with self.subTest(short):
                self.assertFalse(agent.serial_ok(short))

    def test_ambiguous_characters_are_not_in_the_alphabet(self):
        for bad in ("I", "L", "O", "U"):
            self.assertFalse(agent.serial_ok(f"MAPSIM-3Q7F-HJKM-NPQR-S{bad}VW"), bad)

    def test_pretty_round_trip_is_idempotent(self):
        self.assertEqual(CODE, agent.pretty_serial(PLAIN))
        self.assertEqual(CODE, agent.pretty_serial(CODE.lower()))

    def test_device_key_ignores_the_written_form_of_the_serial(self):
        """The server hashes the normalised serial, so both spellings must agree."""
        left = agent.device_key(CODE, "dev-1")
        right = agent.device_key(PLAIN.lower(), "dev-1")
        self.assertEqual(left, right)
        self.assertEqual(32, len(left))

    def test_device_key_is_per_device_and_per_serial(self):
        base = agent.device_key(CODE, "dev-1")
        self.assertNotEqual(base, agent.device_key(CODE, "dev-2"))
        self.assertNotEqual(base, agent.device_key("MAPSIM-9999-9999-9999-999V", "dev-1"))


class CanonicalJsonTests(AgentTestCase):
    def test_keys_are_sorted_and_separators_removed(self):
        self.assertEqual('{"a":1,"b":"x"}', agent.canonical_json({"b": "x", "a": 1}))

    def test_non_ascii_is_not_escaped(self):
        """The EA re-reads these bytes; \\uXXXX escapes would break its stamp."""
        body = agent.canonical_json({"note": "Ù†Ù‚Ø´Ù‡"})
        self.assertIn("Ù†Ù‚Ø´Ù‡", body)
        self.assertNotIn("\\u", body)

    def test_the_stamp_follows_payload_and_signature(self):
        key = b"0123456789abcdef" * 2
        payload = lease_payload()
        signature = envelope_for(payload)["sig"]
        stamp = agent.sig_local(key, payload, signature)
        self.assertEqual(stamp, agent.sig_local(key, payload, signature))
        self.assertNotEqual(stamp, agent.sig_local(key, dict(payload, ent=[]), signature))
        self.assertNotEqual(stamp, agent.sig_local(key, payload, "other-signature"))
        self.assertNotEqual(stamp, agent.sig_local(b"ff" * 32, payload, signature))


class AtomicWriteTests(AgentTestCase):
    def test_payload_lands_and_the_temp_file_is_gone(self):
        target = self.state / "nested" / agent.LEASE_NAME
        agent.write_atomic(target, b'{"v":2}')
        self.assertEqual(b'{"v":2}', target.read_bytes())
        self.assertFalse((target.parent / (agent.LEASE_NAME + ".tmp")).exists())

    def test_overwrite_replaces_completely(self):
        target = self.state / "a.txt"
        agent.write_atomic(target, b"short")
        agent.write_atomic(target, b"much longer content")
        self.assertEqual(b"much longer content", target.read_bytes())

    def test_read_json_survives_garbage(self):
        self.assertIsNone(agent.read_json(self.state / "missing.json"))
        (self.state / "broken.json").write_text("{not json", encoding="utf-8")
        self.assertIsNone(agent.read_json(self.state / "broken.json"))
        (self.state / "array.json").write_text("[1,2]", encoding="utf-8")
        self.assertIsNone(agent.read_json(self.state / "array.json"))

    def test_the_log_rotates_to_the_last_two_hundred_lines(self):
        agent.log_line("first")
        path = self.state / agent.LOG_NAME
        path.write_text("".join(f"{index} {'x' * 700}\n" for index in range(400)), encoding="utf-8")
        self.assertGreater(path.stat().st_size, 256 * 1024)
        agent.log_line("after rotation")
        kept = path.read_text(encoding="utf-8").splitlines()
        self.assertLessEqual(len(kept), 200)
        self.assertTrue(kept[-1].endswith("after rotation"))
        self.assertTrue(kept[0].endswith("x" * 700))


class KeyStoreTests(AgentTestCase):
    def test_file_fallback_when_the_platform_store_is_unavailable(self):
        store = agent.KeyStore(self.state)
        key = store.create()
        self.assertEqual(32, len(key))
        self.assertTrue(store.file.exists())
        self.assertFalse(store.dpapi_file.exists())
        self.assertEqual(key, store.load())
        self.assertIn("KEYSTORE_FALLBACK", self.read(agent.LOG_NAME))

    def test_get_reuses_the_stored_key(self):
        store = agent.KeyStore(self.state)
        first = store.get()
        self.assertEqual(first, store.get())
        self.assertEqual([agent.KEY_NAME], sorted(p.name for p in self.state.glob(agent.KEY_NAME + "*")))

    def test_a_platform_sealed_blob_never_holds_the_key_as_plaintext(self):
        self.stub_dpapi(xor_dpapi)
        store = agent.KeyStore(self.state)
        key = store.create()
        self.assertTrue(store.dpapi_file.exists())
        self.assertFalse(store.file.exists())
        self.assertNotEqual(key, store.dpapi_file.read_bytes())
        self.assertNotIn(key, store.dpapi_file.read_bytes())
        self.assertEqual(key, store.load())

    def test_a_sealed_blob_that_will_not_open_does_not_resurrect_a_key(self):
        """Losing K_local must read as "no key", never as a guessed one.

        The consequence is worth stating: the next ``get()`` mints a fresh key,
        the stored ``sig_local`` no longer matches and the lease reads as
        LEASE_TAMPERED rather than silently passing. That is the safe direction,
        and it is what a rotated Windows user profile would look like.
        """
        self.stub_dpapi(xor_dpapi)
        store = agent.KeyStore(self.state)
        key = store.create()
        self.assertEqual(key, store.load())
        self.stub_dpapi(lambda data, protect, entropy=None: None)
        self.assertIsNone(store.load())
        self.assertNotEqual(key, store.get())
        envelope = with_stamp(envelope_for(lease_payload()), key)
        self.assertNotEqual(
            envelope["sig_local"],
            agent.stored_sig_local(envelope, store.load()),
            "a rebuilt key must not keep validating the old lease",
        )

    def test_clear_removes_every_copy(self):
        self.stub_dpapi(xor_dpapi)
        store = agent.KeyStore(self.state)
        store.create()
        store.clear()
        self.assertFalse(store.file.exists())
        self.assertFalse(store.dpapi_file.exists())

    @unittest.skipUnless(os.name == "nt", "DPAPI is a Windows service")
    def test_the_real_dpapi_round_trip_on_windows(self):
        secret = bytes(range(32))
        sealed = REAL_DPAPI(secret, protect=True)
        self.assertIsNotNone(sealed)
        self.assertNotEqual(secret, sealed)
        self.assertEqual(secret, REAL_DPAPI(sealed, protect=False))
        self.assertIsNone(REAL_DPAPI(b"this is not a dpapi blob", protect=False))


class SealTextTests(AgentTestCase):
    def test_a_sealed_serial_round_trips(self):
        self.stub_dpapi(lambda data, protect, entropy=None: b"SEALED" + data if protect else data[6:])
        token = agent.seal_text(agent.KeyStore(self.state), CODE)
        # dpapi1, not the 2.3.2 dpapi: the serial is now bound to this program by
        # the entropy, which is what stops another process running as the same
        # user simply asking CryptUnprotectData to open it.
        self.assertTrue(token.startswith("dpapi1:"))
        self.assertEqual(CODE, agent.unseal_text(token))

    def test_a_machine_with_no_store_at_all_still_gets_a_real_seal(self):
        """base64 was the old answer and is no longer this one.

        With no keyring and no DPAPI the serial is sealed under the device key
        rather than merely encoded, so a copied ``device.json`` is no longer a
        licence. The ``b64:`` shape is still read - see MigrationTests - it is
        just never written again.
        """
        token = agent.seal_text(agent.KeyStore(self.state), CODE)
        self.assertTrue(token.startswith("hmac1:"))
        self.assertEqual(CODE, agent.unseal_text(token))
        self.assertNotIn(base64.b64encode(CODE.encode("utf-8")).decode("ascii"), token)

    def test_rubbish_unseals_to_empty_instead_of_raising(self):
        self.assertEqual("", agent.unseal_text(""))
        self.assertEqual("", agent.unseal_text("dpapi:!!!not base64!!!"))
        self.assertEqual("", agent.unseal_text("text without a prefix"))


class FingerprintTests(AgentTestCase):
    def test_the_shape_is_a_hashed_label(self):
        self.assertRegex(agent.fingerprint(), r"^sha256:[0-9a-f]{64}$")

    def test_the_same_components_give_the_same_fingerprint(self):
        self.assertEqual(agent.fingerprint(), agent.fingerprint())

    def test_a_changed_component_changes_the_fingerprint(self):
        before = agent.fingerprint()
        self.use_os("Linux", ["machine-id-fixed", "board-OTHER", "uuid-fixed"])
        self.assertNotEqual(before, agent.fingerprint())

    def test_cosmetic_differences_are_ignored(self):
        self.use_os("Windows", [" {ABCD 1234} ", "SKU 001", ""])
        spaced = agent.fingerprint()
        self.use_os("Windows", ["abcd1234", "sku001", ""])
        self.assertEqual(spaced, agent.fingerprint())

    def test_a_duplicated_source_is_not_a_second_component(self):
        self.use_os("Linux", ["same", "same", "other"])
        doubled = agent.fingerprint()
        self.use_os("Linux", ["same", "other"])
        self.assertEqual(doubled, agent.fingerprint())

    def test_only_the_first_three_components_are_used(self):
        self.use_os("Linux", ["a", "b", "c"])
        three = agent.fingerprint()
        self.use_os("Linux", ["a", "b", "c", "d"])
        self.assertEqual(three, agent.fingerprint())

    def test_no_identifiers_is_a_refusal_not_a_default(self):
        self.use_os("Linux", ["", "   ", ""])
        with self.assertRaises(agent.AgentError) as caught:
            agent.fingerprint()
        self.assertEqual("DEVICE_UNIDENTIFIABLE", caught.exception.code)
        self.assertEqual(agent.EXIT_DEVICE, caught.exception.exit_code)

    def test_each_platform_hook_feeds_the_same_hash(self):
        self.use_os("Windows", ["one-identifier"])
        windows = agent.fingerprint()
        self.use_os("Darwin", ["one-identifier"])
        self.assertEqual(windows, agent.fingerprint())
        self.use_os("Linux", ["one-identifier"])
        self.assertEqual(windows, agent.fingerprint())


class DeviceRecordTests(AgentTestCase):
    def test_the_identifier_is_created_once_and_survives_hardware_changes(self):
        first = agent.device_record(self.state)
        self.assertRegex(first["device_id"], r"^dev-[0-9a-f]{16}$")
        self.use_os("Linux", ["machine-CHANGED", "board-fixed", "uuid-fixed"])
        second = agent.device_record(self.state)
        self.assertEqual(first["device_id"], second["device_id"])
        self.assertNotEqual(first["fingerprint"], second["fingerprint"])
        self.assertGreaterEqual(second["fingerprint_at"], first["fingerprint_at"])

    def test_the_record_is_json_and_carries_the_seat(self):
        agent.device_record(self.state)
        stored = self.json(agent.DEVICE_NAME)
        self.assertEqual(1, stored["seat"])
        self.assertIsInstance(stored["created_at"], int)

    def test_an_unusable_identifier_never_produces_a_record(self):
        self.use_os("Linux", ["", "", ""])
        with self.assertRaises(agent.AgentError):
            agent.device_record(self.state)


class KeyRingTests(AgentTestCase):
    def test_the_cache_is_loaded_from_disk(self):
        (self.state / agent.KEYRING_NAME).write_text(json.dumps({"keys": KEYS}), encoding="utf-8")
        ring = agent.KeyRing(self.state)
        self.assertEqual(PRIMARY.public, ring.public_key(KID))
        self.assertIsNone(ring.public_key("k-missing"))

    def test_refresh_replaces_the_cache_only_with_a_usable_answer(self):
        ring = agent.KeyRing(self.state, fetch=lambda: {"keys": {}})
        ring.refresh()
        self.assertEqual({}, ring.keys)
        ring.fetch = lambda: {"keys": KEYS, "current": KID}
        ring.refresh()
        self.assertEqual(PRIMARY.public, ring.public_key(KID))
        self.assertTrue((self.state / agent.KEYRING_NAME).exists())
        ring.fetch = lambda: (_ for _ in ()).throw(agent.AgentError("offline"))
        ring.refresh()
        self.assertEqual(PRIMARY.public, ring.public_key(KID))

    def test_non_string_entries_are_dropped(self):
        ring = agent.KeyRing(self.state, fetch=lambda: {"keys": {"ok": KEYS[KID], "bad": {"x": 1}}})
        ring.refresh()
        self.assertEqual(["ok"], list(ring.keys))

    def test_a_stale_disk_cache_still_verifies_offline(self):
        (self.state / agent.KEYRING_NAME).write_text(json.dumps({"keys": {KID: KEYS[KID]}}), encoding="utf-8")
        self.assertEqual(PRIMARY.public, agent.KeyRing(self.state).public_key(KID))


class StoreLeaseTests(AgentTestCase):
    def test_the_file_bytes_are_exactly_the_canonical_envelope(self):
        stored = self.write_lease()
        self.assertEqual(agent.lease_body(stored), (self.state / agent.LEASE_NAME).read_bytes())
        self.assertEqual({"payload", "sig", "sig_local"}, set(stored))

    def test_an_oversized_payload_is_refused_before_it_is_written(self):
        envelope = envelope_for(lease_payload(note="x" * 5000))
        with self.assertRaises(agent.AgentError) as caught:
            agent.store_lease(self.state, envelope, self.key)
        self.assertEqual("LEASE_TOO_LARGE", caught.exception.code)
        self.assertFalse((self.state / agent.LEASE_NAME).exists())

    def test_load_lease_refuses_shapes_the_verdict_cannot_read(self):
        self.write_lease()
        self.assertIsNotNone(agent.load_lease(self.state))
        (self.state / agent.LEASE_NAME).write_text('{"sig": "abc"}', encoding="utf-8")
        self.assertIsNone(agent.load_lease(self.state))


class EvaluateTests(AgentTestCase):
    DEVICE = "dev-abcdef0123456789"
    UNSET = object()

    def good(self, **over) -> dict:
        over.setdefault("dev", self.DEVICE)
        return with_stamp(envelope_for(lease_payload(**over)), self.key)

    def verdict_for(self, envelope, *, key=UNSET, device=None, product="", ring=None, last_seen=0, now=None):
        return agent.evaluate(
            envelope,
            ring=ring_with(self.state) if ring is None else ring,
            key=self.key if key is self.UNSET else key,
            device=self.DEVICE if device is None else device,
            product=product,
            last_seen=last_seen,
            now=agent.now_ts() if now is None else now,
        )

    def test_a_signed_lease_for_this_device_is_active(self):
        verdict = self.verdict_for(self.good())
        self.assertEqual("ACTIVE", verdict.code)
        self.assertTrue(verdict.entries)
        self.assertTrue(verdict.management)

    def test_a_missing_lease_denies_trading_but_keeps_management(self):
        verdict = self.verdict_for(None)
        self.assertEqual("NO_LEASE", verdict.code)
        self.assertFalse(verdict.entries)
        self.assertTrue(verdict.management, "invariant I-3: an open position stays protected")

    def test_malformed_and_foreign_protocol(self):
        self.assertEqual("LEASE_MALFORMED", self.verdict_for({"payload": "text", "sig": "a"}).code)
        self.assertEqual("LEASE_MALFORMED", self.verdict_for({"payload": {}, "sig": 12}).code)
        self.assertEqual("UNSUPPORTED_LEASE", self.verdict_for(self.good(v=1)).code)

    def test_a_clock_rollback_is_reported_as_skew(self):
        now = agent.now_ts()
        verdict = self.verdict_for(self.good(now=now), now=now, last_seen=now + 4000)
        self.assertEqual("CLOCK_SKEW", verdict.code)
        self.assertIn("clock rolled back", verdict.note)

    def test_a_lease_that_starts_in_the_future_is_not_valid_yet(self):
        now = agent.now_ts()
        verdict = self.verdict_for(
            self.good(now=now, iat=now, nbf=now + 600, exp=now + 86400, grace_until=now + 7 * 86400), now=now
        )
        self.assertEqual("NOT_YET_VALID", verdict.code)

    def test_grace_then_expiry_around_the_lease_end(self):
        now = agent.now_ts()
        in_grace = self.verdict_for(self.good(now=now, exp=now - 60, grace_until=now + 3600), now=now)
        self.assertEqual("GRACE", in_grace.code)
        self.assertTrue(in_grace.management)
        past = self.verdict_for(self.good(now=now, exp=now - 60, grace_until=now - 10), now=now)
        self.assertEqual("EXPIRED", past.code)
        self.assertIn("refresh", past.note)

    def test_a_lease_longer_than_the_protocol_span_is_refused(self):
        now = agent.now_ts()
        verdict = self.verdict_for(self.good(now=now, iat=now, exp=now + agent.MAX_LEASE_SPAN + 60), now=now)
        self.assertEqual("LEASE_SPAN_VIOLATION", verdict.code)

    def test_the_span_is_measured_from_now_not_from_issue(self):
        now = agent.now_ts()
        verdict = self.verdict_for(
            self.good(now=now - 5 * 86400, exp=now + 4 * 86400, grace_until=now + 5 * 86400), now=now
        )
        self.assertEqual("ACTIVE", verdict.code)

    def test_a_lease_for_another_product_is_refused(self):
        verdict = self.verdict_for(self.good(prod="full"), product="assist")
        self.assertEqual("PRODUCT_MISMATCH", verdict.code)
        self.assertFalse(verdict.entries)
        self.assertTrue(verdict.management)

    def test_an_empty_product_assertion_accepts_any_lease(self):
        self.assertEqual("ACTIVE", self.verdict_for(self.good(prod="full")).code)

    def test_an_unknown_signing_key_is_tampering(self):
        envelope = envelope_for(lease_payload(dev=self.DEVICE), kid="k-rotated")
        verdict = self.verdict_for(with_stamp(envelope, self.key))
        self.assertEqual("LEASE_TAMPERED", verdict.code)
        self.assertIn("unknown signing key", verdict.note)

    def test_a_payload_edited_after_signing_is_tampering(self):
        payload = lease_payload(dev=self.DEVICE)
        envelope = envelope_for(payload)
        forged = dict(envelope, payload=dict(payload, ent=["DASHBOARD"]))
        verdict = self.verdict_for(with_stamp(forged, self.key))
        self.assertEqual("LEASE_TAMPERED", verdict.code)
        self.assertEqual("signature", verdict.note)

    def test_a_recomputed_local_stamp_does_not_replace_the_signature(self):
        payload = lease_payload(dev=self.DEVICE)
        envelope = envelope_for(payload)
        forged = dict(envelope, payload=dict(payload, ent=[]))
        forged["sig_local"] = agent.sig_local(self.key, forged["payload"], forged["sig"])
        self.assertEqual("signature", self.verdict_for(forged).note)

    def test_a_stale_local_stamp_is_tampering_even_over_a_valid_signature(self):
        verdict = self.verdict_for(dict(self.good(), sig_local="0" * 64))
        self.assertEqual("LEASE_TAMPERED", verdict.code)
        self.assertIn("integrity stamp", verdict.note)

    def test_a_missing_local_key_denies_without_raising(self):
        """No key to compare with is not a forged lease (2.3.7).

        The case that produced it: a dashboard release bundled an Agent older
        than the one that sealed the customer's key, so its verifier read nothing
        and reported tampering on a healthy machine. The denial stays - entries
        closed, management open - but the word is the honest one.
        """
        verdict = self.verdict_for(self.good(), key=None)
        self.assertEqual("KEYSTORE_UNREADABLE", verdict.code)
        self.assertIn("device key unreadable", verdict.note)
        self.assertFalse(verdict.entries)
        self.assertTrue(verdict.management, "invariant I-3 still holds without a key")

    def test_a_wrong_key_is_still_tampering_and_says_so(self):
        # The other half of the split: a key that opens but disagrees is a file
        # that changed, and that word must not be softened.
        verdict = self.verdict_for(self.good(), key=b"\x11" * 32)
        self.assertEqual("LEASE_TAMPERED", verdict.code)
        self.assertIn("integrity stamp", verdict.note)

    def test_an_empty_folder_reports_no_key_material(self):
        self.assertFalse(agent.KeyStore(self.state).has_material())
        agent.KeyStore(self.state).get()
        self.assertTrue(agent.KeyStore(self.state).has_material())

    def test_a_lease_signed_for_another_device_is_refused(self):
        self.assertEqual("DEVICE_MISMATCH", self.verdict_for(self.good(), device="dev-0000000000000000").code)

    def test_expiry_outranks_a_broken_signature(self):
        """The 5.7 order is protocol: dates first, bytes second."""
        now = agent.now_ts()
        envelope = with_stamp(
            envelope_for(lease_payload(now=now, dev=self.DEVICE, iat=now - 9 * 86400, exp=now - 8 * 86400,
                                       grace_until=now - 8 * 86400), signer=SECONDARY),
            self.key,
        )
        self.assertEqual("EXPIRED", self.verdict_for(envelope, now=now).code)

    def test_a_server_time_ahead_of_the_clock_only_warns(self):
        now = agent.now_ts()
        verdict = self.verdict_for(self.good(now=now, srv_time=now + 3600), now=now)
        self.assertEqual("ACTIVE", verdict.code)
        self.assertIn("clock is behind", verdict.note)

    def test_every_denial_keeps_management_rights(self):
        """Invariant I-3 asserted over the whole matrix."""
        now = agent.now_ts()
        cases = {
            "NO_LEASE": None,
            # Every fixture below is built for this exact `now`, because
            # `verdict_for` is called with it: a payload stamped a second later
            # would read NOT_YET_VALID whenever the clock crossed a boundary.
            "UNSUPPORTED_LEASE": self.good(now=now, v=1),
            "CLOCK_SKEW": self.good(now=now),
            "GRACE": self.good(now=now, exp=now - 1, grace_until=now + 10),
            "EXPIRED": self.good(now=now, exp=now - 10, grace_until=now - 5),
            "LEASE_SPAN_VIOLATION": self.good(now=now, exp=now + agent.MAX_LEASE_SPAN + 1),
            "LEASE_MALFORMED": {"payload": [], "sig": "x"},
            "LEASE_TAMPERED": dict(self.good(now=now), sig_local="0" * 64),
            "DEVICE_MISMATCH": self.good(now=now, dev="dev-other"),
        }
        for expected, envelope in cases.items():
            with self.subTest(expected):
                verdict = self.verdict_for(
                    envelope,
                    now=now,
                    last_seen=now + 4000 if expected == "CLOCK_SKEW" else 0,
                )
                self.assertEqual(expected, verdict.code)
                self.assertFalse(verdict.entries)
                self.assertTrue(verdict.management)


class VerdictSemanticsTests(AgentTestCase):
    def build(self, code="ACTIVE", **payload_over) -> agent.Verdict:
        return agent.Verdict(
            code, entries=code == "ACTIVE", management=True, payload=lease_payload(**payload_over)
        )

    def test_management_rights_never_need_the_entries_flag(self):
        verdict = agent.Verdict("EXPIRED", entries=False, management=True, payload=lease_payload(ent=[]))
        for name in agent.MANAGEMENT_ALWAYS:
            self.assertTrue(verdict.allowed(name), name)
        self.assertFalse(verdict.allowed("ENTRY_NORMAL"))
        self.assertFalse(verdict.allowed("DASHBOARD"))

    def test_trading_needs_both_entries_and_the_entitlement(self):
        active = self.build(ent=["ENTRY_NORMAL"])
        self.assertTrue(active.allowed("ENTRY_NORMAL"))
        self.assertFalse(active.allowed("ENTRY_RECOVERY"))
        self.assertFalse(self.build("NO_LEASE", ent=["ENTRY_NORMAL"]).allowed("ENTRY_NORMAL"))

    def test_a_missing_entitlement_list_denies_without_raising(self):
        verdict = agent.Verdict("ACTIVE", entries=True, management=True, payload={"exp": 1})
        self.assertEqual([], verdict.entitlements)
        self.assertFalse(verdict.allowed("ENTRY_NORMAL"))

    def test_the_licence_end_wins_over_the_lease_end(self):
        now = agent.now_ts()
        bound = self.build(lic_exp=now + 100 * 86400, exp=now + 2 * 86400)
        self.assertEqual(bound.lic_exp, bound.valid_until)
        self.assertEqual("licence", dict(line.split("=", 1) for line in bound.lines())["days_source"])
        legacy = self.build(lic_exp=0, exp=now + 2 * 86400)
        self.assertEqual(legacy.exp, legacy.valid_until)
        self.assertEqual("lease", dict(line.split("=", 1) for line in legacy.lines())["days_source"])

    def test_days_left_counts_calendar_days(self):
        now = (1_700_000_000 // 86400) * 86400 + 3600
        with mock.patch.object(agent, "now_ts", return_value=now):
            self.assertEqual(0, self.build(lic_exp=now + 3600).days_left)
            self.assertEqual(1, self.build(lic_exp=now + 86400).days_left)
            self.assertEqual(365, self.build(lic_exp=now + 365 * 86400).days_left)
            self.assertEqual(0, self.build(lic_exp=now - 10 * 86400).days_left)

    def test_the_lease_clock_is_reported_separately(self):
        now = agent.now_ts()
        verdict = self.build(exp=now + 2 * 86400 + 60)
        self.assertEqual(2, verdict.lease_days)
        lines = dict(line.split("=", 1) for line in verdict.lines())
        self.assertEqual(str(verdict.exp), lines["lease_expiry"])
        self.assertEqual(str(verdict.valid_until), lines["expiry"])

    def test_reported_lines_carry_the_version_the_menu_pins_on(self):
        lines = dict(line.split("=", 1) for line in self.build().lines())
        self.assertEqual("ACTIVE", lines["status"])
        self.assertEqual("ACTIVE", lines["code"])
        self.assertEqual(agent.AGENT_VERSION, lines["agent"])
        self.assertEqual("LIC-TEST", lines["key"])
        self.assertIn("entitlements", lines)

    def test_utc_text_never_prints_a_zero_clock(self):
        self.assertEqual("-", agent.utc_text(0))
        self.assertRegex(agent.utc_text(1_700_000_000), r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$")


class RefusalTableTests(AgentTestCase):
    @staticmethod
    def body(code="", message="the server said no", verdict="") -> str:
        return json.dumps({"error": {"code": code, "message": message, "verdict": verdict}})

    def test_http_status_maps_to_the_documented_exit_codes(self):
        table = {
            400: agent.EXIT_REJECT,
            401: agent.EXIT_REJECT,
            403: agent.EXIT_REVOKED,
            404: agent.EXIT_SERIAL_INVALID,
            409: agent.EXIT_MISMATCH,
            410: agent.EXIT_SERIAL_CONSUMED,
            422: agent.EXIT_REJECT,
            429: agent.EXIT_NETWORK,
            500: agent.EXIT_NETWORK,
            503: agent.EXIT_NETWORK,
        }
        for status, expected in table.items():
            with self.subTest(status):
                self.assertEqual(expected, agent._refusal(status, self.body()).exit_code)

    def test_the_error_code_beats_the_status(self):
        cases = {
            "DEVICE_MISMATCH": agent.EXIT_MISMATCH,
            "REVOKED": agent.EXIT_REVOKED,
            "SUSPENDED": agent.EXIT_REVOKED,
            "BANNED_SECURITY": agent.EXIT_REVOKED,
            "BANNED_ADMIN": agent.EXIT_REVOKED,
            "LICENSE_NOT_FOUND": agent.EXIT_SERIAL_INVALID,
            "SERIAL_INVALID": agent.EXIT_SERIAL_INVALID,
        }
        for code, expected in cases.items():
            with self.subTest(code):
                error = agent._refusal(400, self.body(code=code))
                self.assertEqual(expected, error.exit_code)
                self.assertEqual(code, error.code)

    def test_a_verdict_field_is_read_as_a_code(self):
        error = agent._refusal(403, json.dumps({"verdict": "REVOKED"}))
        self.assertEqual("REVOKED", error.code)
        self.assertEqual(agent.EXIT_REVOKED, error.exit_code)

    def test_a_locked_code_survives_as_the_agent_sees_it(self):
        for code in agent.LOCK_CODES:
            with self.subTest(code):
                error = agent._refusal(403, self.body(code=code))
                self.assertIn(code, agent.LOCK_CODES)
                self.assertIn(error.exit_code, (agent.EXIT_REVOKED, agent.EXIT_MISMATCH))

    def test_an_html_error_page_still_yields_a_code(self):
        error = agent._refusal(502, "<html><body>Bad Gateway" + "!" * 400 + "</body></html>")
        self.assertEqual("HTTP_502", error.code)
        self.assertEqual(agent.EXIT_NETWORK, error.exit_code)
        self.assertLessEqual(len(str(error)), 161)

    def test_the_server_message_is_carried_for_the_customer(self):
        error = agent._refusal(404, self.body(code="LICENSE_NOT_FOUND", message="no such serial"))
        self.assertEqual("no such serial", str(error))


class LeaseLockTests(AgentTestCase):
    def setUp(self):
        super().setUp()
        self.path = self.state / agent.LOCK_NAME

    def hold(self, pid: str, age: int) -> None:
        self.path.write_text(pid, encoding="ascii")
        moment = time.time() - age
        os.utime(self.path, (moment, moment))

    def test_the_lock_is_taken_and_released(self):
        with agent.LeaseLock(self.state):
            self.assertTrue(self.path.exists())
        self.assertFalse(self.path.exists())

    def test_a_live_lock_is_not_stolen_and_exits_cleanly(self):
        self.hold(str(os.getpid()), 5)
        with self.assertRaises(agent.AgentError) as caught:
            with agent.LeaseLock(self.state):
                pass
        self.assertEqual("LOCKED", caught.exception.code)
        self.assertEqual(agent.EXIT_OK, caught.exception.exit_code, "a second runner is not a customer error")
        self.assertTrue(self.path.exists(), "the loser must not delete the winner's lock")

    def test_a_lock_left_by_a_crash_is_reclaimed_after_the_timeout(self):
        self.hold(str(os.getpid()), agent.LOCK_STALE_SECONDS + 60)
        with agent.LeaseLock(self.state):
            self.assertTrue(self.path.exists())

    def test_a_fresh_lock_held_by_a_dead_process_is_reclaimed(self):
        if os.name == "nt":
            self.skipTest("the pid liveness probe is a POSIX path")
        self.hold("999999", 5)
        with agent.LeaseLock(self.state):
            self.assertTrue(self.path.exists())

    def test_a_lock_file_we_cannot_parse_is_left_alone(self):
        self.hold("not-a-pid", 5)
        with self.assertRaises(agent.AgentError):
            agent.LeaseLock(self.state).__enter__()

    def test_the_lock_carries_the_owner_pid(self):
        with agent.LeaseLock(self.state):
            self.assertEqual(str(os.getpid()), self.path.read_text(encoding="ascii").strip())


class TerminalFolderTests(AgentTestCase):
    def test_nothing_is_guessed_when_the_menu_recorded_nothing(self):
        self.assertEqual([], agent.terminal_folders(self.state))

    def test_the_environment_variable_comes_first(self):
        env_folder = self.make_mql5("FromEnv")
        file_folder = self.make_mql5("FromFile")
        (self.state / agent.TERMINAL_LIST_NAME).write_text(str(file_folder) + "\n", encoding="utf-8")
        with mock.patch.dict(os.environ, {"EA_MQL5": str(env_folder)}):
            self.assertEqual([env_folder, file_folder], agent.terminal_folders(self.state))

    def test_the_list_file_accepts_comments_quotes_and_duplicates(self):
        folder = self.make_mql5("Quoted")
        (self.state / agent.TERMINAL_LIST_NAME).write_text(f"# a comment\n\n\"{folder}\"\n{folder}\n", encoding="utf-8")
        self.assertEqual([folder], agent.terminal_folders(self.state))

    def test_the_state_env_file_shape_is_understood(self):
        folder = self.make_mql5("StateEnv")
        (self.state / agent.ENV_FILE_NAME).write_text(f'EA_MQL5="{folder}"\nOTHER=/somewhere/else\n', encoding="utf-8")
        self.assertEqual([folder], agent.terminal_folders(self.state))

    def test_a_folder_removed_since_the_menu_ran_is_skipped(self):
        gone = self.root / "terminals" / "Deleted"
        (self.state / agent.TERMINAL_LIST_NAME).write_text(str(gone) + "\n", encoding="utf-8")
        self.assertEqual([], agent.terminal_folders(self.state))

    def test_a_stale_entry_naming_the_parent_folder_still_reaches_the_expert(self):
        inner = self.make_mql5("Inside")
        (self.state / agent.TERMINAL_LIST_NAME).write_text(str(inner.parent) + "\n", encoding="utf-8")
        self.assertEqual([inner], agent.terminal_folders(self.state))

    def test_recording_merges_and_persists(self):
        first = self.make_mql5("One")
        second = self.make_mql5("Two")
        self.assertEqual([first], agent.record_terminals(self.state, [first]))
        self.assertEqual([first, second], agent.record_terminals(self.state, [first, second]))
        self.assertEqual(2, len(self.read(agent.TERMINAL_LIST_NAME).strip().splitlines()))

    def test_recording_twice_does_not_duplicate(self):
        folder = self.make_mql5("Once")
        agent.record_terminals(self.state, [folder])
        agent.record_terminals(self.state, [folder])
        self.assertEqual([folder], agent.terminal_folders(self.state))


class ResolveTerminalTests(AgentTestCase):
    def test_the_mql5_folder_itself_is_accepted(self):
        folder = self.make_mql5()
        resolved, note = agent.resolve_terminal(str(folder))
        self.assertEqual(folder, resolved)
        self.assertEqual("", note)

    def test_a_parent_folder_is_corrected_and_reported(self):
        inner = self.make_mql5("MetaTrader 5")
        resolved, note = agent.resolve_terminal(str(inner.parent))
        self.assertEqual(inner, resolved)
        self.assertIn("the lease goes to", note)

    def test_windows_separators_are_understood(self):
        folder = self.make_mql5()
        self.assertEqual(folder, agent.resolve_terminal(str(folder).replace("/", "\\"))[0])

    def test_a_home_reference_is_expanded(self):
        folder = self.make_mql5()
        tilde = str(folder).replace(str(self.root), "~", 1)
        with mock.patch.object(os.path, "expanduser", lambda text: text.replace("~", str(self.root), 1)):
            self.assertEqual(folder, agent.resolve_terminal(tilde)[0])

    def test_a_folder_that_is_not_an_mql5_tree_is_refused(self):
        (self.root / "documents").mkdir(parents=True, exist_ok=True)
        with self.assertRaises(agent.AgentError) as caught:
            agent.resolve_terminal(str(self.root / "documents"))
        self.assertEqual("TERMINAL_NOT_FOUND", caught.exception.code)
        self.assertEqual(agent.EXIT_REJECT, caught.exception.exit_code)

    def test_an_empty_answer_is_refused_with_a_reason(self):
        for blank in ("", "   ", '"  "'):
            with self.subTest(repr(blank)):
                with self.assertRaises(agent.AgentError):
                    agent.resolve_terminal(blank)


class DiscoverTerminalsTests(AgentTestCase):
    def test_the_default_windows_locations_are_scanned(self):
        self.use_os("Windows", ["win"])
        appdata = self.root / "appdata"
        program = self.root / "program files"
        data = appdata / "MetaQuotes" / "Terminal" / "ABCDEF123456" / "MQL5"
        (data / "Files" / "Experts").mkdir(parents=True)
        installed = program / "MetaTrader 5" / "MQL5"
        (installed / "Files" / "Experts").mkdir(parents=True)
        (program / "MetaTrader 5" / "not-mql5").mkdir(parents=True)
        with mock.patch.dict(os.environ, {"APPDATA": str(appdata), "ProgramFiles": str(program)}):
            found = agent.discover_terminals()
        self.assertEqual([data, installed], found)

    def test_the_folder_the_expert_already_writes_to_comes_first(self):
        self.use_os("Windows", ["win"])
        appdata = self.root / "appdata"
        plain = appdata / "MetaQuotes" / "Terminal" / "AAAA" / "MQL5"
        (plain / "Files" / "Experts").mkdir(parents=True)
        live = appdata / "MetaQuotes" / "Terminal" / "BBBB" / "MQL5"
        (live / "Files" / "Experts").mkdir(parents=True)
        (live / "Files" / "MapsimLive").mkdir()
        with mock.patch.dict(os.environ, {"APPDATA": str(appdata), "ProgramFiles": str(self.root / "none")}):
            self.assertEqual([live, plain], agent.discover_terminals())

    def test_a_wine_prefix_outside_the_default_folder_is_found(self):
        self.use_os("Linux", ["linux"])
        home = self.root / "home"
        inside = home / "custom" / "drive_c" / "Program Files" / "MetaTrader 5" / "MQL5"
        (inside / "Files" / "Experts").mkdir(parents=True)
        with mock.patch.object(os.path, "expanduser", lambda text: str(home) if text == "~" else text):
            self.assertEqual([inside], agent.discover_terminals())

    def test_a_macos_application_support_folder_is_found(self):
        self.use_os("Darwin", ["mac"])
        home = self.root / "home"
        inside = home / "Library" / "Application Support" / "MetaTrader 5" / "MQL5"
        (inside / "Files" / "Experts").mkdir(parents=True)
        with mock.patch.object(os.path, "expanduser", lambda text: str(home) if text == "~" else text):
            self.assertEqual([inside], agent.discover_terminals())


class DistributionTests(AgentTestCase):
    def record(self, *folders) -> None:
        (self.state / agent.TERMINAL_LIST_NAME).write_text("".join(f"{item}\n" for item in folders), encoding="utf-8")

    def test_guard_material_is_version_key_and_device_only(self):
        guard = agent.guard_bytes(self.key, "dev-1").decode("ascii")
        self.assertEqual(["1", self.key.hex(), "dev-1", ""], guard.split("\n"))
        self.assertNotIn("exp", guard)

    def test_the_lease_and_the_guard_reach_the_folder_the_ea_reads(self):
        folder = self.make_mql5()
        self.record(folder)
        stored = self.write_lease()
        written = agent.distribute(self.state, stored, self.key, "dev-1")
        target = folder / "Files" / "MapsimLive"
        self.assertEqual([str(target)], written)
        self.assertEqual(agent.guard_bytes(self.key, "dev-1"), (target / agent.GUARD_COPY_NAME).read_bytes())
        self.assertEqual(stored, json.loads((target / agent.LEASE_COPY_NAME).read_text(encoding="utf-8")))

    def test_the_terminal_copy_is_byte_identical_to_the_state_dir(self):
        folder = self.make_mql5()
        self.record(folder)
        stored = self.write_lease()
        agent.distribute(self.state, stored, self.key, "dev-1")
        self.assertEqual(
            (self.state / agent.LEASE_NAME).read_bytes(),
            (folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).read_bytes(),
        )

    def test_a_missing_terminal_is_logged_not_fatal(self):
        stored = self.write_lease()
        self.assertEqual([], agent.distribute(self.state, stored, self.key, "dev-1"))
        self.assertIn("NO_TERMINAL", self.read(agent.LOG_NAME))

    def test_a_failing_write_is_logged_and_the_other_terminals_still_get_the_lease(self):
        good = self.make_mql5("Good")
        bad = self.make_mql5("Bad")
        self.record(good, bad)
        stored = self.write_lease()
        original = agent.write_atomic

        def flaky(path, payload):
            if "Bad" in str(path):
                raise OSError("access denied")
            original(path, payload)

        with mock.patch.object(agent, "write_atomic", side_effect=flaky):
            written = agent.distribute(self.state, stored, self.key, "dev-1")
        self.assertEqual([str(good / "Files" / "MapsimLive")], written)
        self.assertIn("DISTRIBUTE failed", self.read(agent.LOG_NAME))

    def test_removal_clears_both_copies(self):
        folder = self.make_mql5()
        self.record(folder)
        agent.distribute(self.state, self.write_lease(), self.key, "dev-1")
        agent.remove_terminal_copies(self.state)
        self.assertFalse((folder / "Files" / "MapsimLive" / agent.LEASE_COPY_NAME).exists())
        self.assertFalse((folder / "Files" / "MapsimLive" / agent.GUARD_COPY_NAME).exists())


class StateHelperTests(AgentTestCase):
    def test_the_serial_is_stored_sealed_and_reads_back(self):
        agent.remember(self.state, serial=CODE)
        self.assertNotIn(CODE, self.read(agent.DEVICE_NAME))
        self.assertTrue(self.json(agent.DEVICE_NAME)["serial"].startswith("hmac1:"))
        self.assertEqual(CODE, agent.stored_serial(self.state))

    def test_remembering_a_last_seen_time_never_moves_it_backwards(self):
        agent.remember(self.state, last_seen=2000)
        agent.remember(self.state, last_seen=1000)
        self.assertEqual(2000, agent.last_seen(self.state))

    def test_a_refusal_is_recorded_and_cleared(self):
        agent.remember_refusal(self.state, "REVOKED", "banned by support")
        record = agent.refusal_record(self.state)
        self.assertEqual("REVOKED", record["code"])
        self.assertLessEqual(len(record["message"]), 200)
        agent.clear_refusal(self.state)
        self.assertEqual({}, agent.refusal_record(self.state))

    def test_an_absent_refusal_reads_as_empty(self):
        self.assertEqual({}, agent.refusal_record(self.state))
        self.assertEqual(0, agent.last_seen(self.state))
        self.assertEqual("", agent.stored_serial(self.state))

    def locked(self, code, *, issued_before=None):
        verdict = agent.Verdict("ACTIVE", entries=True, management=True,
                                payload=lease_payload(iat=agent.now_ts() if issued_before is None else issued_before))
        agent.remember_refusal(self.state, code, "x")
        return agent.locked_verdict(self.state, verdict)

    def test_a_server_block_outranks_a_lease_that_still_looks_valid(self):
        for code in agent.LOCK_CODES:
            with self.subTest(code):
                verdict = self.locked(code)
                self.assertEqual(code, verdict.code)
                self.assertFalse(verdict.entries)
                self.assertTrue(verdict.management)
                self.assertIn("contact support", verdict.note)

    def test_an_older_block_does_not_shadow_a_fresh_activation(self):
        verdict = self.locked("REVOKED", issued_before=agent.now_ts() + 10)
        self.assertEqual("ACTIVE", verdict.code)
        self.assertTrue(verdict.entries)

    def test_an_ordinary_network_error_never_locks_the_machine(self):
        self.assertEqual("ACTIVE", self.locked("NETWORK").code)

    def test_the_api_url_comes_from_the_flag_then_the_environment(self):
        args = mock.Mock(api=None)
        self.assertEqual(agent.DEFAULT_API, agent.api_base(args))
        with mock.patch.dict(os.environ, {"MAPSIM_API_URL": "https://staging.example/"}):
            self.assertEqual("https://staging.example/", agent.api_base(args))
            args.api = "https://explicit.example"
            self.assertEqual("https://explicit.example", agent.api_base(args))


class ApiRequestTests(AgentTestCase):
    def server_call(self, path="/v1/refresh", body=None):
        server = LicenseServer()
        with mock.patch.object(urllib.request, "urlopen", side_effect=server):
            api = agent.Api("https://shop.mapsim.shop", CODE, "dev-1")
            with mock.patch.object(agent, "now_ts", return_value=1_700_000_000):
                api.post(path, body or {"x": 1})
        return server.calls[0]

    def test_the_serial_is_sent_normalised_and_never_pretty(self):
        call = self.server_call("/v1/refresh", {"y": 2})
        self.assertEqual(PLAIN, call.header("X-License-Key"))
        self.assertNotIn("-", call.header("X-License-Key"))

    def test_signed_requests_carry_the_full_stamp(self):
        call = self.server_call("/v1/refresh", {"y": 2})
        for name in ("X-Device-Id", "X-Timestamp", "X-Nonce", "X-Signature"):
            self.assertTrue(call.header(name), name)
        self.assertRegex(call.header("X-Signature"), r"^[0-9a-f]{64}$")
        self.assertEqual(16, len(call.header("X-Nonce")))

    def test_the_signature_is_the_documented_hmac_over_the_canonical_request(self):
        body = {"y": 2}
        call = self.server_call("/v1/refresh", body)
        base = "\n".join(
            ["POST", "/v1/refresh", call.header("X-Timestamp"), call.header("X-Nonce"),
             hashlib.sha256(json.dumps(body, separators=(",", ":"), sort_keys=True).encode()).hexdigest()]
        ).encode("utf-8")
        expected = hmac.new(agent.device_key(PLAIN, "dev-1"), base, hashlib.sha256).hexdigest()
        self.assertEqual(expected, call.header("X-Signature"))

    def test_the_key_lookup_is_unsigned(self):
        server = LicenseServer()
        with mock.patch.object(urllib.request, "urlopen", side_effect=server):
            agent.Api("https://shop.mapsim.shop", CODE, "dev-1").public_keys()
        call = server.calls[0]
        self.assertEqual("/v1/keys", call.path)
        self.assertEqual("", call.header("X-Signature"))
        self.assertIn(agent.AGENT_VERSION, call.header("User-agent"))

    def test_a_non_json_answer_is_a_network_fault(self):
        with mock.patch.object(urllib.request, "urlopen", return_value=FakeBody(b"<html/>")):
            with self.assertRaises(agent.AgentError) as caught:
                agent.Api("https://shop.mapsim.shop", CODE, "dev-1").get("/v1/refresh")
        self.assertEqual("BAD_RESPONSE", caught.exception.code)
        self.assertEqual(agent.EXIT_NETWORK, caught.exception.exit_code)

    def test_a_timeout_is_reported_as_unreachable_not_as_a_refusal(self):
        def boom(request, timeout=None):
            raise urllib.error.URLError("timed out")

        with mock.patch.object(urllib.request, "urlopen", side_effect=boom):
            with self.assertRaises(agent.AgentError) as caught:
                agent.Api("https://shop.mapsim.shop", CODE, "dev-1").get("/v1/refresh")
        self.assertEqual(agent.EXIT_NETWORK, caught.exception.exit_code)

    def test_the_base_url_never_doubles_the_version_prefix(self):
        server = LicenseServer()
        with mock.patch.object(urllib.request, "urlopen", side_effect=server):
            agent.Api("https://shop.mapsim.shop/", CODE, "dev-1").public_keys()
        self.assertEqual("/v1/keys", server.calls[0].path)


class FakeBody:
    def __init__(self, body: bytes) -> None:
        self._body = body

    def read(self) -> bytes:
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        return False


if __name__ == "__main__":
    unittest.main(verbosity=2)

