"""Test harness for the MAPSIM licence Agent.

Everything here exists so the tests can run offline, on all three target
platforms, with nothing but the standard library:

* the Agent is imported by path, so the suite survives a rename of the folder
  and needs no installed package;
* ``MAPSIM_STATE_DIR`` points every test at its own temporary directory, so no
  test can read or destroy a real ``~/.mapsim``;
* the platform hooks the Agent reaches for (DPAPI, the keyring helpers, the
  device identifiers, ``urllib``) are replaced per test instead of being called
  for real, so a suite run never touches a real keychain or a real ACL;
* the default fixture is a Linux box with no session bus, because "no keyring
  here" is the case most of the fleet is in and the one that must not hang;
* an RFC 8032 signer is built from the Agent's own curve arithmetic, which lets
  the suite produce leases that really verify - a fixture full of fake
  signatures would only prove that the code accepts fake signatures.

Run from the ``Agent`` folder: ``python -m unittest discover -s tests -t tests``
"""

from __future__ import annotations

import base64
import contextlib
import hashlib
import importlib.util
import io
import json
import os
import platform
import shutil
import sys
import tempfile
import unittest
import urllib.error
import urllib.parse
import urllib.request
import urllib.response
from pathlib import Path
from unittest import mock

AGENT_PATH = Path(__file__).resolve().parents[1] / "mapsim_license_agent.py"


def _load_agent():
    spec = importlib.util.spec_from_file_location("mapsim_license_agent", AGENT_PATH)
    if spec is None or spec.loader is None:  # pragma: no cover - packaging accident
        raise RuntimeError(f"cannot import the Agent from {AGENT_PATH}")
    module = importlib.util.module_from_spec(spec)
    sys.modules["mapsim_license_agent"] = module
    spec.loader.exec_module(module)
    return module


agent = _load_agent()
REAL_DPAPI = agent._windows_dpapi

KID = "k-test"
OTHER_KID = "k-other"


class Ed25519Signer:
    """RFC 8032 signing built on the primitives the Agent already ships.

    The Agent only verifies, on purpose. Tests need the other half to produce
    leases that pass ``ed25519_verify``, and reusing ``_point_mul``/``_decompress``
    guarantees signer and verifier agree on the same curve implementation.
    """

    def __init__(self, seed: bytes) -> None:
        assert len(seed) == 32, "an Ed25519 private seed is 32 bytes"
        self.seed = seed
        digest = hashlib.sha512(seed).digest()
        # RFC 8032 section 5.1.5 clamp, written the way the RFC writes it.
        head = bytearray(digest[:32])
        head[0] &= 248
        head[31] &= 127
        head[31] |= 64
        self.a = int.from_bytes(head, "little")
        self.prefix = digest[32:]
        self.g = agent._decompress(agent._BASE_ENCODING)
        self.public = self._encode(agent._point_mul(self.a, self.g))

    @staticmethod
    def _encode(point) -> bytes:
        x, y, z, _ = point
        inverse = pow(z, agent._P - 2, agent._P)
        x = x * inverse % agent._P
        y = y * inverse % agent._P
        return ((y & ((1 << 255) - 1)) | ((x & 1) << 255)).to_bytes(32, "little")

    def sign(self, message: bytes) -> bytes:
        r = int.from_bytes(hashlib.sha512(self.prefix + message).digest(), "little") % agent._L
        encoded_r = self._encode(agent._point_mul(r, self.g))
        k = int.from_bytes(hashlib.sha512(encoded_r + self.public + message).digest(), "little") % agent._L
        s = (r + k * self.a) % agent._L
        return encoded_r + s.to_bytes(32, "little")


PRIMARY = Ed25519Signer(hashlib.sha256(b"mapsim-agent-test-primary").digest())
SECONDARY = Ed25519Signer(hashlib.sha256(b"mapsim-agent-test-secondary").digest())
KEYS = {
    KID: base64.b64encode(PRIMARY.public).decode("ascii"),
    OTHER_KID: base64.b64encode(SECONDARY.public).decode("ascii"),
}


def lease_payload(**over) -> dict:
    """A protocol-v2 lease inside every local limit, overridable per test."""
    now = over.pop("now", None) or agent.now_ts()
    payload = {
        "v": 2,
        "lease_id": "ls-1",
        "iat": now,
        "nbf": now,
        "exp": now + 3 * 86400,
        "srv_time": now,
        "lic_exp": now + 300 * 86400,
        "grace_until": now + 4 * 86400,
        "prod": "",
        "dev": "",
        "acct": "",
        "key": "LIC-TEST",
        "kid": KID,
        "ent": list(agent.ENTITLEMENTS),
        "plan": "assist",
    }
    payload.update(over)
    return payload


def envelope_for(payload: dict, signer: Ed25519Signer = PRIMARY, *, kid: str = KID) -> dict:
    """The transport envelope: what the server signed, before the local stamp."""
    body = dict(payload)
    body["kid"] = kid
    signature = signer.sign(agent.canonical_bytes(body))
    return {"payload": body, "sig": base64.b64encode(signature).decode("ascii")}


def with_stamp(envelope: dict, key: bytes) -> dict:
    """The on-disk shape: envelope plus the HMAC integrity stamp."""
    return dict(envelope, sig_local=agent.sig_local(key, envelope["payload"], envelope["sig"]))


def ring_with(directory: Path, *pairs) -> agent.KeyRing:
    ring = agent.KeyRing(directory)
    ring.keys = dict(pairs) if pairs else dict(KEYS)
    return ring


def xor_dpapi(data: bytes, protect: bool, entropy: bytes | None = None) -> bytes | None:
    """A stand-in for Windows DPAPI: reversible, never plaintext, entropy-bound.

    The one behaviour the Agent now leans on is that a blob sealed with an
    entropy value only opens for a caller that supplies the same value - that is
    the whole point of ``DPAPI_ENTROPY``, and a bare keystream would let any
    caller open anything. So eight bytes of the entropy's digest travel with the
    blob, and an unprotect whose digest does not match answers ``None`` exactly
    as ``CryptUnprotectData`` does for a blob it cannot open.
    """
    pad = bytes((index * 31 + 7) & 0xFF for index in range(64))

    def stream(payload: bytes) -> bytes:
        return bytes(byte ^ pad[index % 64] for index, byte in enumerate(payload))

    tag = hashlib.sha256(b"xor-dpapi|" + (entropy or b"")).digest()[:8]
    if protect:
        return tag + stream(data)
    if data[:8] != tag:
        return None
    return stream(data[8:])


class FakeStdin:
    def __init__(self, text: str) -> None:
        self._lines = text.splitlines(keepends=True) or [""]

    def isatty(self) -> bool:
        return False

    def readline(self) -> str:
        return self._lines.pop(0) if self._lines else ""

    def read(self) -> str:
        text = "".join(self._lines)
        self._lines = []
        return text


class FakeResponse:
    def __init__(self, body: bytes) -> None:
        self._body = body

    def read(self) -> bytes:
        return self._body

    def __enter__(self) -> "FakeResponse":
        return self

    def __exit__(self, *_exc) -> bool:
        return False


class HttpCall:
    """One request as the Agent sent it, with header names lower-cased."""

    def __init__(self, method: str, path: str, headers: dict, body: dict, host: str = "") -> None:
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
        self.host = host

    def header(self, name: str) -> str:
        return str(self.headers.get(name.lower(), ""))


class RefusalError(urllib.error.HTTPError):
    """An ``HTTPError`` that carries its body without holding a file open.

    ``urllib`` wraps an error body in a temporary-file closer that raises a
    ``ResourceWarning`` when it is collected, and the Agent reads the refused
    answer and moves on without closing it. A scripted refusal never had a
    socket behind it, so the buffer is closed straight away and the body is
    served from memory instead - otherwise every refusal test would end with a
    cleanup warning instead of a clean run.
    """

    def __init__(self, url: str, code: int, detail: dict) -> None:
        self._body = json.dumps(detail).encode("utf-8")
        super().__init__(url, code, "refused", {}, None)
        urllib.response.addinfourl.close(self)

    def read(self, amount: int = -1) -> bytes:
        if amount is None or amount < 0:
            body, self._body = self._body, b""
            return body
        body, self._body = self._body[:amount], self._body[amount:]
        return body

    def close(self) -> None:
        self._body = b""

    def __exit__(self, *_exc) -> bool:
        self.close()
        return False


class LicenseServer:
    """A scripted stand-in for shop.mapsim.shop.

    Answers ``/v1/keys``, ``/v1/activate`` and ``/v1/refresh`` with leases
    signed by ``signer``. ``reject`` short-circuits one call so the refusal
    paths can be driven without a socket.
    """

    # Shared across instances so a second server hands out a different lease_id,
    # the way the real host does.
    serial = 1

    def __init__(self, *, signer: Ed25519Signer = PRIMARY, kid: str = KID, product: str = "",
                 span: int = 3 * 86400, account: str = "", keys: dict | None = None,
                 reject: tuple[int, dict] | None = None, reject_path: str = "",
                 gate: int | None = None, broker: str = "", echo_account: bool = False,
                 refusals: list[tuple[str, int, dict]] | None = None,
                 gate_block: dict | None = None) -> None:
        """Three additions for the account gate, none of them changing the old defaults.

        ``gate`` signs the account-rule bit onto the lease; ``None`` omits the member
        altogether, which is a different fact and the one an upgrade relies on: a lease
        from before server v1.17.0 must not read as "signed exempt". ``echo_account``
        binds the lease to whatever login the Agent reported, the way the platform
        does, so a test about an account is a test about the Agent's read rather than
        about a constant in the fixture. ``refusals`` is a queue of
        ``(path, status, detail)`` consumed one per matching call, which is what the
        §7.3 flow needs - refused now, accepted after the portal update, on one server.
        """
        self.signer = signer
        self.kid = kid
        self.product = product
        self.span = span
        self.account = account
        self.keys = dict(keys) if keys is not None else dict(KEYS)
        self.reject = reject
        self.reject_path = reject_path
        self.gate = gate
        self.broker = broker
        self.echo_account = echo_account
        self.refusals = list(refusals or [])
        self.gate_block = dict(gate_block) if gate_block is not None else None
        self.calls: list[HttpCall] = []
        self.issued = 0

    def __call__(self, request, timeout=None) -> FakeResponse:
        raw = request.data or b""
        body = json.loads(raw.decode("utf-8")) if raw else {}
        headers = {str(k).lower(): v for k, v in request.headers.items()}
        parsed = urllib.parse.urlparse(request.full_url)
        call = HttpCall(request.get_method(), parsed.path, headers, body, parsed.netloc)
        self.calls.append(call)
        if self.reject and (not self.reject_path or self.reject_path == call.path):
            status, detail = self.reject
            raise RefusalError(request.full_url, status, detail)
        for index, (path, status, detail) in enumerate(self.refusals):
            # Consumed, not consulted: the next call sees the next scripted answer,
            # so a retry can be proven to have been made rather than assumed.
            if not path or path == call.path:
                del self.refusals[index]
                raise RefusalError(request.full_url, status, detail)
        if call.path == "/v1/keys":
            return FakeResponse(json.dumps({"keys": self.keys, "current": self.kid}).encode("utf-8"))
        if call.path in ("/v1/activate", "/v1/refresh"):
            self.issued += 1
            now = agent.now_ts()
            over: dict = {
                "now": now,
                "dev": str(body.get("device_id") or ""),
                "prod": self.product,
                "acct": str(body.get("login") or "") if self.echo_account else self.account,
                "lease_id": f"ls-{LicenseServer.serial}",
                "exp": now + self.span,
                "grace_until": now + self.span + 86400,
            }
            if self.echo_account:
                over["brok"] = str(body.get("broker") or "")
                over["acct_type"] = str(body.get("account_type") or "")
            elif self.broker:
                over["brok"] = self.broker
            if self.gate is not None:
                over["gate"] = int(self.gate)
            LicenseServer.serial += 1
            envelope = envelope_for(lease_payload(**over), self.signer, kid=self.kid)
            answer: dict = {"lease": envelope}
            if self.gate_block is not None:
                answer["gate"] = dict(self.gate_block)
            return FakeResponse(json.dumps(answer).encode("utf-8"))
        raise RefusalError(request.full_url, 404, {"error": {"code": "ROUTE"}})

    def call_for(self, path: str) -> HttpCall:
        for call in self.calls:
            if call.path == path:
                return call
        raise AssertionError(f"{path} was never called ({[c.path for c in self.calls]})")


class AgentTestCase(unittest.TestCase):
    """Isolated state directory, frozen identity, no real secret storage."""

    def setUp(self) -> None:
        if not AGENT_PATH.is_file():  # pragma: no cover
            raise unittest.SkipTest(f"the Agent is not at {AGENT_PATH}")
        holder = tempfile.mkdtemp(prefix="mapsim-agent-test-")
        self.addCleanup(shutil.rmtree, holder, ignore_errors=True)
        self.root = Path(holder).resolve()
        self.state = self.root / "state"
        patcher = mock.patch.dict(os.environ, {"MAPSIM_STATE_DIR": str(self.state)})
        patcher.start()
        self.addCleanup(patcher.stop)
        # MAPSIM_SNAPSHOT_MAX_AGE belongs here for the same reason the others do: a
        # developer's own shell must not decide how fresh this suite thinks a snapshot
        # is allowed to be.
        for name in ("MAPSIM_API_URL", "EA_MQL5", "MAPSIM_SERIAL", "DBUS_SESSION_BUS_ADDRESS",
                     "MAPSIM_SNAPSHOT_MAX_AGE"):
            os.environ.pop(name, None)
        self.state.mkdir(parents=True, exist_ok=True)
        # DPAPI is a machine service. Off by default so every platform takes the
        # same, inspectable path; the Windows test turns the real one back on.
        self.stub_dpapi(None)
        self.stub_harden()
        self.use_os("Linux", ["machine-id-fixed", "board-fixed", "uuid-fixed"])

    # -- platform seams -------------------------------------------------
    def stub_dpapi(self, behaviour) -> None:
        """``None`` means "this machine offers no platform secret store"."""
        if behaviour is None:
            patcher = mock.patch.object(agent, "_windows_dpapi", return_value=None)
        else:
            patcher = mock.patch.object(agent, "_windows_dpapi", side_effect=behaviour)
        patcher.start()
        self.addCleanup(patcher.stop)

    def stub_harden(self) -> None:
        """Record ``_harden`` instead of running it, and keep the original handy.

        ``_harden`` shells out to ``whoami`` and ``icacls`` on Windows. An
        ordinary test must not spend three subprocesses on a file it is about to
        delete, and must not rewrite real access rules on the machine running the
        suite; ``test_secret_providers.HardenTests`` is the file that does check
        the ordering, through ``self.real_harden``.
        """
        self.real_harden = agent._harden
        self.real_harden_folder = agent._harden_folder
        self.hardened: list = []
        self.folders: list = []
        patcher = mock.patch.object(agent, "_harden", side_effect=lambda path: self.hardened.append(Path(path)))
        patcher.start()
        self.addCleanup(patcher.stop)
        # ``_secure_dir`` reaches the same helper on Windows, and every test calls
        # it through ``log_line``. Recording the folder is enough for a test.
        patcher = mock.patch.object(agent, "_harden_folder", side_effect=lambda path: self.folders.append(Path(path)))
        patcher.start()
        self.addCleanup(patcher.stop)

    def use_os(self, system: str, components: list[str]) -> None:
        patcher = mock.patch.object(platform, "system", return_value=system)
        patcher.start()
        self.addCleanup(patcher.stop)
        hook = {"windows": "_windows_components", "darwin": "_macos_components"}.get(
            system.lower(), "_linux_components"
        )
        target = mock.patch.object(agent, hook, return_value=list(components))
        target.start()
        self.addCleanup(target.stop)

    # -- fixtures -------------------------------------------------------
    def make_mql5(self, name: str = "MetaTrader 5", *, shaped: bool = True, live: bool = False) -> Path:
        """A terminal tree shaped like the real one, and its MQL5 folder.

        ``<holder>/terminals/<name>/MQL5/Files[/MapsimLive]`` plus ``Experts``,
        because the Agent only trusts a folder that carries ``Files`` and a code
        folder, and because a parent named ``MetaTrader 5`` is what a customer
        actually pastes into ``link-terminal --path``.
        """
        folder = self.root / "terminals" / name / "MQL5"
        (folder / "Files").mkdir(parents=True, exist_ok=True)
        if shaped:
            (folder / "Experts").mkdir(parents=True, exist_ok=True)
        if live:
            folder.joinpath(*agent.MQL5_SUBDIR).mkdir(parents=True, exist_ok=True)
        return folder

    @property
    def key(self) -> bytes:
        return hashlib.sha256(b"mapsim-test-k-local").digest()

    def install_key(self, key: bytes | None = None) -> bytes:
        """Put a known ``K_local`` where ``KeyStore.load()`` will find it.

        ``cmd_activate`` mints its own random key, so a test that writes a lease
        of its own has to say which key the machine is holding; without this the
        integrity stamp can never match and every verdict reads LEASE_TAMPERED.
        """
        secret = self.key if key is None else key
        agent.write_atomic(self.state / agent.KEY_NAME, base64.b64encode(secret) + b"\n")
        return secret

    def install_ring(self, keys: dict | None = None) -> None:
        """Seed the signing-key cache so an offline verdict can verify."""
        agent.write_atomic(
            self.state / agent.KEYRING_NAME,
            json.dumps({"keys": keys or KEYS, "current": KID}).encode("utf-8"),
        )

    def write_lease(self, *, key: bytes | None = None, signer: Ed25519Signer = PRIMARY,
                    directory: Path | None = None, **payload_over) -> dict:
        secret = self.key if key is None else key
        target = self.state if directory is None else directory
        envelope = envelope_for(lease_payload(**payload_over), signer)
        return agent.store_lease(target, envelope, secret)

    # -- CLI ------------------------------------------------------------
    def run_cli(self, argv: list[str], stdin_text: str | None = None,
                server: LicenseServer | None = None) -> tuple[int, str]:
        out = io.StringIO()
        patches = []
        if server is not None:
            patches.append(mock.patch.object(urllib.request, "urlopen", side_effect=server))
        if stdin_text is not None:
            patches.append(mock.patch.object(sys, "stdin", FakeStdin(stdin_text)))
        for patcher in patches:
            patcher.start()
            self.addCleanup(patcher.stop)
        with contextlib.redirect_stdout(out):
            code = agent.main(argv)
        return code, out.getvalue()

    def read(self, name: str, directory: Path | None = None) -> str:
        target = self.state if directory is None else directory
        path = target / name
        return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""

    def json(self, name: str, directory: Path | None = None) -> dict:
        return json.loads(self.read(name, directory))
