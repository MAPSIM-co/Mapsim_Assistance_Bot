#!/usr/bin/env python3
"""MAPSIM licence Agent: the only component on the customer machine that talks
to the network.

Commands (frozen: the control center ``mapsim-menu.ps1`` / ``mapsim-menu.sh``
calls these names; the customer has no second menu):

    activate                first activation; the serial arrives on stdin,
                          never in a command line (see also --serial)
    refresh [--force]       new lease, redistributes to every terminal
    verify [--json]         local verification only, no network
    status                  key=value block for the menu
    link-terminal [--path <folder>]   record the MQL5 folder(s) the lease must reach
    terminals               list the MQL5 folders found and recorded
    uninstall               remove local state, keep the server record
    device-info             dev, os, arch, dongle (support use)

Exit codes (architecture 9.2):
    0 ok · 10 serial invalid · 11 serial consumed · 12 device unidentifiable
    13 network · 14 server reject · 15 revoked/suspended · 16 device mismatch
    17 account required · 18 account mismatch · 19 account ambiguous
    20 any denial code from ``verify``

17 and 18 are separated from 16 on purpose (brief §6.5). A serial whose trading
account was never registered is fixed by the customer himself on his own account
page; a serial whose device moved is not. Every 409 used to arrive here as exit
16, so a missing account was announced to the customer as "this licence belongs
to another machine" - support traffic for a button he already owned.

Ground rules this file must keep:

* Standard library only. No Python on the customer machine: this module is
  frozen into ``mapsim-license-agent[.exe]``, so an import that is not in the
  stdlib becomes a packaging failure on three platforms.
* Ed25519 verification is implemented here (RFC 8032) instead of pulling in
  ``cryptography``: one fewer native dependency, identical bytes everywhere.
* The Agent never decides an entitlement. It verifies what the server signed,
  writes it, and copies it into the terminals. A network failure is never an
  error the customer has to act on before ``exp``.

Spec: Document BOT\\MAPSIM_LICENSE_ARCHITECTURE.md sections 5, 7, 8 and 9.
"""

from __future__ import annotations

import argparse
import base64
import getpass
import glob
import hashlib
import hmac
import json
import os
import platform
import secrets
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

# 2.3.6: uninstall now KEEPS device_id. The old code deleted device.json, so
# removing the licence and activating again on the SAME machine minted a fresh
# random id, the server read a different device and answered DEVICE_MISMATCH
# ("belongs to another machine"). device_id is the stable installation identity,
# not a credential, so it survives a licence removal and the cycle closes.
# 2.4.0 (Account Gate, brief phase D): activation and refresh resolve the snapshot of
# ONE terminal instead of the freshest file on the machine; the account a lease
# carries is used to tell two folders apart and never as the answer of its own
# (D-77 rewritten by B-129); an account refusal keeps its own exit code instead of
# arriving as a device problem (B-125); the serial is written down BEFORE the request
# and a refresh with no lease retries the activation instead of dead-ending, so a
# blocked licence is retried without the customer hunting for his key again (B-124);
# and ``device.json`` holds a LIST of licences, because one that overwrites the other
# is not a multi-slot machine (§7.5).
AGENT_VERSION = "2.4.0"
AGENT_NAME = "mapsim-license-agent"

# Architecture 3.3 / 5.5: the EA enforces the span, the Agent writes inside it.
MAX_LEASE_SPAN = 8 * 24 * 3600
CLOCK_SKEW = 300
REFRESH_INTERVAL = 6 * 3600
LEASE_FILE_MAX = 8192
LOCK_STALE_SECONDS = 120

# 2.4.0 (§7.1): how old an Expert snapshot may be and still be offered as
# evidence of the account a terminal is running on right now.
#
# The number comes from the writer, not from what makes the test pass. The
# Expert publishes ``MQL5/Files/MapsimLive/snapshot.json`` with a floor of one
# second between two writes (MAPSIM_LIVE_PUBLISH_INTERVAL_MS,
# Include/MapsimLiveExport.mqh:66) - but it publishes from the tick path, because
# ``EventSetTimer`` is never called at all (Mapsim_Assistance_Bot.mq5:86-88). So
# the heartbeat stops when the ticks stop: over a weekend MetaTrader sits open on
# the right account and the file does not move. The longest routine silent gap is
# that weekend (~48 h) and an exchange holiday extends it, which is why the
# ceiling is three days: every genuinely running terminal stays usable on a
# Sunday, and the evidence that actually misleads - a folder whose terminal was
# uninstalled, restored from an image, or moved to another account weeks ago - is
# rejected.
#
# Stale does not mean wrong, and the threshold's job is not to refuse work, it is
# to stop stale evidence being used *silently*: a stale answer is reported as
# ``stale`` to the menu, and §7.2's manual entry is what clears the label.
SNAPSHOT_FRESH_SECONDS = 3 * 24 * 3600
SNAPSHOT_AGE_ENV = "MAPSIM_SNAPSHOT_MAX_AGE"

STATE_DIR_NAME = ".mapsim"
LEASE_NAME = "lease.json"
DEVICE_NAME = "device.json"
KEY_NAME = "device.key"
KEYRING_NAME = "keyring.json"
KEYRING_STAMP = "keyring_at.json"
LOG_NAME = "agent.log"
TERMINAL_LIST_NAME = "ea_mql5.txt"
ENV_FILE_NAME = "ea-state.env"
LOCK_NAME = "lease.json.lock"

# Where the EA reads its copies, relative to the MQL5 folder (5.4).
MQL5_SUBDIR = ("Files", "MapsimLive")
LEASE_COPY_NAME = "license_lease.json"
GUARD_COPY_NAME = "license_guard.dat"

# 2.1.0: the dashboard reads its own two files (dashboard.license /
# dashboard.auth) but a customer owns one licence, not two. This command turns
# the active lease into the material for those files, so the serial from the
# shop opens the Expert and the dashboard alike.
DASHBOARD_TAG = "DASHBOARD"
DASHBOARD_ACTIVE_CODE = "213250101"

# 2.3.0: a server refusal used to live only in the exit code and agent.log, so
# the lease simply ran out and every reader (menu, dashboard) told a BANNED
# customer to "renew" - advice he cannot act on, because the block is ours and
# only support can lift it. The refusal is now recorded beside the device record
# and folded into current_verdict, so one verdict says "locked, contact support"
# everywhere. Management rights stay granted regardless (invariant I-3).
LOCK_CODES = (
    "REVOKED",
    "SUSPENDED",
    "BANNED_SECURITY",
    "BANNED_ADMIN",
    "DEVICE_MISMATCH",
)

# 2.4.0: the two account answers are remembered like a lock - the menu has to
# keep saying "register your trading account" after its window closes, and it
# cannot re-ask the server on every screen - but they are deliberately NOT part
# of ``LOCK_CODES``, because ``locked_verdict`` reads exactly that tuple. An
# unregistered account is not a server lock: the licence may hold a live lease
# whose management rights must stand (I-3), and the step that fixes it belongs to
# the customer, not to support. Recording them in LOCK_CODES would have the Agent
# invent a lock the server never signed.
ACCOUNT_CODES = ("ACCOUNT_REQUIRED", "ACCOUNT_MISMATCH")
REFUSAL_FIELD = "last_refusal"

# 2.3.7: a lease whose local stamp cannot be checked because THIS build cannot
# open the device key is not a tampered lease. It is the shape a customer gets
# when the Agent bundled inside an older dashboard reads a key that a newer
# Agent sealed (2.3.3 added the entropy, and an installed binary never
# downgrades), and calling that tampering accused a paying customer of editing
# a file he never touched. The word is separate so every screen can say what
# actually happened: update this component, nothing is locked anywhere.
KEYSTORE_CODE = "KEYSTORE_UNREADABLE"

# 2.0.2: the public licence host is the shop domain - the API is mounted at
# /v1 under the certificate the customer already reaches. The old default
# (license.mapsimfx.sbs) never existed in DNS, so every activation ended in
# EXIT_NETWORK before a single byte was sent.
DEFAULT_API = "https://shop.mapsim.shop"

EXIT_OK = 0
EXIT_SERIAL_INVALID = 10
EXIT_SERIAL_CONSUMED = 11
EXIT_DEVICE = 12
EXIT_NETWORK = 13
EXIT_REJECT = 14
EXIT_REVOKED = 15
EXIT_MISMATCH = 16
# 2.4.0 (B-125): the account family had no exit code of its own. ``_refusal``
# sent every 409 to EXIT_MISMATCH, so ACCOUNT_REQUIRED and ACCOUNT_MISMATCH both
# reached the customer as a device problem.
EXIT_ACCOUNT_REQUIRED = 17
EXIT_ACCOUNT_MISMATCH = 18
# 2.4.0: the Agent could not resolve ONE terminal's account and refused to choose a
# folder at random. It is not 17: 17 tells a customer to register an account he has
# already registered, while 19 tells him to say which MetaTrader he means. Two
# different screens, two different fixes, and the control centre picks the sentence
# from this number.
EXIT_ACCOUNT_AMBIGUOUS = 19
EXIT_DENIED = 20



# =====================================================================
# small helpers
# =====================================================================
def now_ts() -> int:
    return int(time.time())


def utc_text(stamp: int) -> str:
    if stamp <= 0:
        return "-"
    return time.strftime("%Y-%m-%d %H:%M", time.gmtime(stamp))


def state_dir() -> Path:
    override = os.environ.get("MAPSIM_STATE_DIR", "").strip()
    if override:
        return Path(override).expanduser()
    return Path(os.path.expanduser("~")) / STATE_DIR_NAME


# A folder is set once per run rather than once per write: icacls costs two
# subprocesses and the Agent writes state often.
_HARDENED_DIRS: set[str] = set()


# ``os.name`` is not a switch this program can flip on its own: pathlib reads the
# same attribute to choose the class of every ``Path`` in the process, so a test
# that patched it changed how the interpreter builds paths for everybody. The
# platform answer therefore goes through a function, which is safe to replace for
# one module.
def _is_windows() -> bool:
    """Whether the access-control helpers of this machine are the NT ones."""
    return os.name == "nt"


def _secure_dir(path: Path) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    if not _is_windows():
        try:
            os.chmod(path, 0o700)
        except OSError:
            pass
        return path
    marker = str(path).lower()
    if marker not in _HARDENED_DIRS:
        _HARDENED_DIRS.add(marker)
        _harden_folder(path)
    return path


def _secure_file(path: Path) -> None:
    if not _is_windows():
        try:
            os.chmod(path, 0o600)
        except OSError:
            pass


def write_atomic(path: Path, payload: bytes) -> None:
    """``.tmp`` in the same directory, fsync, then replace (9.7)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    # The mode is asked for at creation instead of being left to the process
    # umask, because os.replace carries the mode across: a record written through
    # open() sits in its final folder 0644 - the umask on a default Linux or
    # macOS install - until the chmod below lands, and on a shared box that
    # interval is long enough to read a licence out of.
    handle = os.open(str(tmp), os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600)
    with os.fdopen(handle, "wb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, path)
    _secure_file(path)


def read_json(path: Path) -> dict[str, Any] | None:
    try:
        raw = path.read_text(encoding="utf-8")
    except OSError:
        return None
    try:
        value = json.loads(raw)
    except ValueError:
        return None
    return value if isinstance(value, dict) else None


def log_line(message: str) -> None:
    """Rotating, owner-only log: 256 KB, last 200 lines (9.3)."""
    directory = state_dir()
    try:
        _secure_dir(directory)
        path = directory / LOG_NAME
        line = f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())} {message}\n"
        # The log is written the same way the records are. It is also the one
        # state file that outlives a re-install, so an agent.log created by an
        # older version at 0644 is tightened here rather than left as it was.
        handle = os.open(str(path), os.O_CREAT | os.O_APPEND | os.O_WRONLY, 0o600)
        with os.fdopen(handle, "a", encoding="utf-8") as stream:
            stream.write(line)
        _secure_file(path)
        if path.stat().st_size > 256 * 1024:
            kept = path.read_text(encoding="utf-8", errors="replace").splitlines()[-200:]
            write_atomic(path, ("\n".join(kept) + "\n").encode("utf-8"))
    except OSError:
        pass


class AgentError(Exception):
    """A refusal with an exit code attached."""

    def __init__(self, message: str, code: str = "", exit_code: int = EXIT_REJECT) -> None:
        super().__init__(message)
        self.code = code
        self.exit_code = exit_code


# =====================================================================
# Ed25519 verification (RFC 8032) - verify only, no signing
# =====================================================================
_P = 2**255 - 19
_L = 2**252 + 27742317777372353535851937790883648493
_D = (-121665 * pow(121666, _P - 2, _P)) % _P
_I = pow(2, (_P - 1) // 4, _P)
_BASE_ENCODING = bytes.fromhex("5866666666666666666666666666666666666666666666666666666666666666")


def _point_add(left: tuple[int, int, int, int], right: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
    x1, y1, z1, t1 = left
    x2, y2, z2, t2 = right
    a = (y1 - x1) * (y2 - x2) % _P
    b = (y1 + x1) * (y2 + x2) % _P
    c = t1 * 2 * _D * t2 % _P
    d = z1 * 2 * z2 % _P
    e, f, g, h = b - a, d - c, d + c, b + a
    return (e * f % _P, g * h % _P, f * g % _P, e * h % _P)


def _point_mul(scalar: int, point: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
    result = (0, 1, 1, 0)
    while scalar > 0:
        if scalar & 1:
            result = _point_add(result, point)
        point = _point_add(point, point)
        scalar >>= 1
    return result


def _recover_x(y: int, sign: int) -> int | None:
    if y >= _P:
        return None
    x2 = (y * y - 1) * pow(_D * y * y + 1, _P - 2, _P) % _P
    if x2 == 0:
        return None if sign else 0
    x = pow(x2, (_P + 3) // 8, _P)
    if (x * x - x2) % _P:
        x = x * _I % _P
    if (x * x - x2) % _P:
        return None
    if (x & 1) != sign:
        x = _P - x
    return x


def _decompress(encoded: bytes) -> tuple[int, int, int, int] | None:
    if len(encoded) != 32:
        return None
    value = int.from_bytes(encoded, "little")
    sign = value >> 255
    y = value & ((1 << 255) - 1)
    x = _recover_x(y, sign)
    if x is None:
        return None
    return (x, y, 1, x * y % _P)


def _same_point(left: tuple[int, int, int, int], right: tuple[int, int, int, int]) -> bool:
    x1, y1, z1, _ = left
    x2, y2, z2, _ = right
    return (x1 * z2 - x2 * z1) % _P == 0 and (y1 * z2 - y2 * z1) % _P == 0


def ed25519_verify(public: bytes, message: bytes, signature: bytes) -> bool:
    """True only for a valid signature by ``public`` over ``message``."""
    if len(public) != 32 or len(signature) != 64:
        return False
    r_point = _decompress(signature[:32])
    a_point = _decompress(public)
    base = _decompress(_BASE_ENCODING)
    if r_point is None or a_point is None or base is None:
        return False
    scalar = int.from_bytes(signature[32:], "little")
    if scalar >= _L:
        return False
    challenge = int.from_bytes(hashlib.sha512(signature[:32] + public + message).digest(), "little") % _L
    return _same_point(_point_mul(scalar, base), _point_add(r_point, _point_mul(challenge, a_point)))


# =====================================================================
# canonical JSON and sig_local
# =====================================================================
def canonical_json(payload: dict[str, Any]) -> str:
    return json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def canonical_bytes(payload: dict[str, Any]) -> bytes:
    return canonical_json(payload).encode("utf-8")


def sig_local(key: bytes, payload: dict[str, Any], signature: str) -> str:
    """HMAC integrity stamp (5.6). Not a security boundary, by design."""
    return hmac.new(key, canonical_bytes(payload) + signature.encode("ascii"), hashlib.sha256).hexdigest()


# =====================================================================
# key storage: the platform store first, DPAPI on Windows, file last
# =====================================================================
def _windows_dpapi(data: bytes, protect: bool, entropy: bytes | None = None) -> bytes | None:
    if not _is_windows():
        return None
    try:
        import ctypes
        from ctypes import wintypes

        class Blob(ctypes.Structure):
            _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]

        crypt32 = ctypes.windll.crypt32
        kernel32 = ctypes.windll.kernel32
        buffer = ctypes.create_string_buffer(data, len(data))
        source = Blob(len(data), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_char)))
        target = Blob()
        function = crypt32.CryptProtectData if protect else crypt32.CryptUnprotectData
        # Without argtypes ctypes truncates the 64-bit pointers and the call
        # corrupts memory instead of failing, so every parameter is typed.
        function.argtypes = [
            ctypes.POINTER(Blob),
            wintypes.LPCWSTR,
            ctypes.POINTER(Blob),
            ctypes.c_void_p,
            ctypes.c_void_p,
            wintypes.DWORD,
            ctypes.POINTER(Blob),
        ]
        function.restype = wintypes.BOOL
        kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        kernel32.LocalFree.restype = ctypes.c_void_p
        # The third parameter is DPAPI's optional entropy. Supplying it binds the
        # blob to a caller that knows the string, so another program running as
        # the same user cannot simply ask CryptUnprotectData to open ours.
        entropy_ref = None
        if entropy:
            entropy_buffer = ctypes.create_string_buffer(entropy, len(entropy))
            entropy_blob = Blob(len(entropy), ctypes.cast(entropy_buffer, ctypes.POINTER(ctypes.c_char)))
            entropy_ref = ctypes.byref(entropy_blob)
        ok = function(ctypes.byref(source), None, entropy_ref, None, None, 0, ctypes.byref(target))
        if not ok:
            return None
        try:
            return ctypes.string_at(target.pbData, target.cbData)
        finally:
            kernel32.LocalFree(target.pbData)
    except Exception:  # noqa: BLE001 - any ctypes gap falls back to the file
        return None


# =====================================================================
# platform secret providers
# =====================================================================
# Two things here are worth keeping private: the licence serial and the device
# key. Both used to be handled by one rule - ask DPAPI on Windows, and write a
# base64 copy of the value into the state folder anywhere else. On macOS and
# Linux that second half is not protection at all, because base64 is an encoding:
# anyone who can read device.json holds the licence, and anyone who can read a
# support attachment, a backup or a home folder copied off disk holds it too.
#
# So the Agent now asks the operating system first and falls back deliberately:
#
#   keychain:  the macOS login Keychain, through /usr/bin/security
#   sse:       the freedesktop Secret Service (GNOME Keyring, KWallet, KeePassXC),
#              through secret-tool, claimed only when a session bus exists
#   dpapi1:    Windows DPAPI for the current user, bound to this program by the
#              optional entropy that _windows_dpapi now passes
#   hmac1:     a keystream seal under the device key, for the headless machine
#              that has no keyring - which is most of the fleet, because the
#              product runs on VPS boxes reached over ssh
#   b64:/dpapi the two shapes written before this section existed. They still
#              open, so nobody has to reactivate; they are never written again.
#
# No provider is ever handed the secret as an argument. /proc/<pid>/cmdline is
# world-readable on Linux, `ps` shows it to every user on macOS, and Windows
# copies a process's command line into its security and audit logs; a licence that
# travels there has been disclosed to the whole machine, for as long as the logs
# live. It travels on stdin instead, which only the child process can read.
#
# hmac1 is stated plainly rather than oversold: it is not a hardware boundary. Its
# key is the device key that lives in the same folder, so it protects against the
# common accident - a copy of one configuration file, a log bundle, a home folder
# archived for a screenshot - and not against an attacker who already reads the
# whole directory as this user. Losing the device key therefore also loses the
# serial, which is the same trade the lease already makes (sig_local dies with the
# key), and the failure is a clean "not activated", never a silent guess.

KEYCHAIN_SERVICE = "sh.mapsim.license.agent"
SECRET_SERVICE = "mapsim-license-agent"
DPAPI_ENTROPY = b"mapsim.license.agent.v1"
SEAL_INFO = b"mapsim.secret.v1"
SEAL_TAG_BYTES = 16
SEAL_NONCE_BYTES = 16
VAULT_PREFIXES = ("keychain:", "sse:")


def _account_name() -> str:
    """Whose keyring this is. Never part of the secret; a label, nothing more."""
    for value in (os.environ.get("USERNAME"), os.environ.get("USER"), os.environ.get("LOGNAME")):
        if value:
            return str(value)
    try:
        return getpass.getuser()
    except Exception:  # noqa: BLE001 - a container without a name still needs one
        return "mapsim"


def _run_secret(command: list[str], stdin_text: str | None = None) -> tuple[int, str]:
    """Run a keyring helper and return (code, stdout). A missing helper, a locked
    keyring or a timeout all answer the same way - a non-zero code - so the caller
    falls back instead of waiting on a prompt nobody is there to type into."""
    try:
        completed = subprocess.run(
            command,
            input=stdin_text,
            capture_output=True,
            text=True,
            timeout=12,
            creationflags=0x08000000 if _is_windows() else 0,
        )
    except (OSError, subprocess.SubprocessError):
        return 127, ""
    if completed.returncode != 0:
        return completed.returncode, ""
    return 0, (completed.stdout or "").strip()


def _harden(path: Path) -> None:
    """Restrict a state file to the current user.

    POSIX needs nothing: ``write_atomic`` creates every file 0600 from the first
    byte and the folder is 0700. On Windows a file inherits its folder's
    permissions, and that folder is not as private as everyone assumes - so the
    explicit grant is added before
    inheritance is dropped, because in the other order a failed grant would leave
    the file unreadable to everybody including its owner.
    """
    if not _is_windows():
        try:
            os.chmod(path, 0o600)
        except OSError:
            pass
        return
    helper = shutil.which("icacls")
    if not helper:
        return
    _, who = _run_secret(["whoami"])
    if not who:
        return
    _run_secret([helper, str(path), "/grant:r", who.strip() + ":F"])
    _run_secret([helper, str(path), "/inheritance:r"])


def _harden_folder(path: Path) -> None:
    """Owner-only access rules on the state folder, applied once per run.

    The order is the same as ``_harden``'s and for the same reason: the explicit
    grant goes in before the inherited entries are dropped, because in the other
    order a failed grant leaves the folder locked against the very account that
    owns it. Everything the Agent writes afterwards inherits the grant, which is
    why this is done here rather than file by file.

    A folder that refuses the change is left exactly as it was and named in the
    log. Losing a licence because a permission could not be written would be the
    worse failure by a wide margin, and on a machine whose ACLs are managed by
    policy that is the normal case rather than the rare one.
    """
    if not _is_windows():
        return
    helper = shutil.which("icacls")
    if not helper:
        return
    _, who = _run_secret(["whoami"])
    if not who:
        return
    who = who.strip()
    code, _ = _run_secret([helper, str(path), "/grant:r", who + ":(OI)(CI)F"])
    if code != 0:
        log_line("STATE_ACL=granted=no (folder left as the machine has it)")
        return
    _run_secret([helper, str(path), "/inheritance:r"])
    log_line("STATE_ACL=owner only")


class KeychainProvider:
    """The macOS login Keychain.

    ``security add-generic-password -w`` with no value reads the secret from
    stdin, which is why the argument list below never contains it. A write is
    believed only after it has been read back: a locked keychain, a denied prompt
    or a sandboxed session all fail quietly, and a secret that was not really
    stored must not be reported as stored.
    """

    name = "keychain"

    def available(self) -> bool:
        return platform.system().lower() == "darwin" and (
            Path("/usr/bin/security").is_file() or shutil.which("security") is not None
        )

    def _args(self, verb: str, name: str) -> list[str]:
        return ["/usr/bin/security", verb, "-s", KEYCHAIN_SERVICE, "-a", _account_name() + "/" + name]

    def put(self, name: str, value: str) -> bool:
        self.drop(name)
        code, _ = _run_secret(
            self._args("add-generic-password", name) + ["-l", "Mapsim licence " + name, "-w"], value + "\n"
        )
        return code == 0 and self.get(name) == value

    def get(self, name: str) -> str:
        code, out = _run_secret(self._args("find-generic-password", name) + ["-w"])
        return out if code == 0 else ""

    def drop(self, name: str) -> None:
        _run_secret(self._args("delete-generic-password", name))


class SecretService:
    """The freedesktop Secret Service.

    A session bus is required, because secret-tool against a locked or absent
    daemon is exactly the case where a helper blocks waiting for a passphrase.
    Headless Linux therefore reports "no provider" and the hmac1 seal is used.
    """

    name = "sse"

    def available(self) -> bool:
        if platform.system().lower() != "linux":
            return False
        if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
            return False
        return shutil.which("secret-tool") is not None

    def _attrs(self, name: str) -> list[str]:
        return ["service", SECRET_SERVICE, "account", _account_name() + "/" + name]

    def put(self, name: str, value: str) -> bool:
        code, _ = _run_secret(["secret-tool", "store", "--label=Mapsim licence " + name] + self._attrs(name), value)
        return code == 0 and self.get(name) == value

    def get(self, name: str) -> str:
        code, out = _run_secret(["secret-tool", "lookup"] + self._attrs(name))
        return out if code == 0 else ""

    def drop(self, name: str) -> None:
        _run_secret(["secret-tool", "clear"] + self._attrs(name))


def _keystream(key: bytes, nonce: bytes, length: int) -> bytes:
    """HMAC-SHA256 in counter mode. stdlib only, and the Agent already carries no
    cipher: the public build ships one file with no wheels and no compiler."""
    out = bytearray()
    counter = 0
    while len(out) < length:
        out += hmac.new(key, nonce + counter.to_bytes(8, "big"), hashlib.sha256).digest()
        counter += 1
    return bytes(out[:length])


def _seal_subkeys(key: bytes) -> tuple[bytes, bytes]:
    return (
        hmac.new(key, SEAL_INFO + b":enc", hashlib.sha256).digest(),
        hmac.new(key, SEAL_INFO + b":mac", hashlib.sha256).digest(),
    )


def hmac_seal(key: bytes, text: str) -> str:
    enc, mac = _seal_subkeys(key)
    nonce = secrets.token_bytes(SEAL_NONCE_BYTES)
    raw = text.encode("utf-8")
    body = bytes(a ^ b for a, b in zip(raw, _keystream(enc, nonce, len(raw))))
    tag = hmac.new(mac, nonce + body, hashlib.sha256).digest()[:SEAL_TAG_BYTES]
    return "hmac1:" + base64.b64encode(nonce + body + tag).decode("ascii")


def hmac_open(key: bytes, token: str) -> str:
    """The sealed text, or "" for anything that is not a seal this key opens."""
    try:
        blob = base64.b64decode(token.encode("ascii"))
    except (ValueError, UnicodeEncodeError):
        return ""
    if len(blob) < SEAL_NONCE_BYTES + SEAL_TAG_BYTES + 1:
        return ""
    nonce, body, tag = blob[:SEAL_NONCE_BYTES], blob[SEAL_NONCE_BYTES:-SEAL_TAG_BYTES], blob[-SEAL_TAG_BYTES:]
    _, mac = _seal_subkeys(key)
    if not hmac.compare_digest(hmac.new(mac, nonce + body, hashlib.sha256).digest()[:SEAL_TAG_BYTES], tag):
        return ""
    enc, _ = _seal_subkeys(key)
    return bytes(a ^ b for a, b in zip(body, _keystream(enc, nonce, len(body)))).decode("utf-8", "replace")


def _b64_body(body: str) -> bytes:
    try:
        return base64.b64decode(body.encode("ascii"))
    except (ValueError, UnicodeEncodeError):
        return b""


class SecretStore:
    """Seal and open a named secret for one state directory."""

    def __init__(self, directory: Path) -> None:
        self.directory = directory

    def vaults(self) -> list:
        return [provider for provider in (KeychainProvider(), SecretService()) if provider.available()]

    def has_vault(self) -> bool:
        return bool(self.vaults())

    def seal(self, name: str, value: str, *, use_device_key: bool = True) -> str:
        """``use_device_key`` is off for exactly one caller: the sealing of the
        device key itself, which would otherwise ask for the key it is being
        called to store and spin until the interpreter gives up."""
        if not value:
            return ""
        for provider in self.vaults():
            if provider.put(name, value):
                return provider.name + ":" + name
        # The platform gate is the first line of _windows_dpapi, not a check
        # repeated here: a test stands in for that function, and gating twice would
        # hide this branch from every run that is not on Windows - which is most of
        # CI, and the only place the shape of a dpapi1 token gets checked.
        sealed = _windows_dpapi(value.encode("utf-8"), protect=True, entropy=DPAPI_ENTROPY)
        if sealed is not None:
            return "dpapi1:" + base64.b64encode(sealed).decode("ascii")
        key = KeyStore(self.directory).get() if use_device_key else None
        if key:
            return hmac_seal(key, value)
        if not use_device_key:
            # The caller is KeyStore.create, which will write the key itself and
            # only believes the answer if a real vault produced it.
            return ""
        # No key, no vault, no DPAPI: the shape the Agent has always written last.
        log_line("SECRET_SEAL=none (no provider and no device key); stored encoded, file 0600")
        return "b64:" + base64.b64encode(value.encode("utf-8")).decode("ascii")

    def open(self, token: str) -> str:
        kind, _, body = str(token).partition(":")
        if not body:
            return ""
        if kind == "keychain":
            return KeychainProvider().get(body)
        if kind == "sse":
            return SecretService().get(body)
        if kind == "dpapi1":
            plain = _windows_dpapi(_b64_body(body), protect=False, entropy=DPAPI_ENTROPY)
            return plain.decode("utf-8", "replace") if plain else ""
        if kind == "dpapi":
            plain = _windows_dpapi(_b64_body(body), protect=False)
            return plain.decode("utf-8", "replace") if plain else ""
        if kind == "hmac1":
            key = KeyStore(self.directory).load()
            return hmac_open(key, body) if key else ""
        if kind == "b64":
            raw = _b64_body(body)
            return raw.decode("utf-8", "replace") if raw else ""
        return ""

    def forget(self, token: str) -> None:
        kind, _, body = str(token).partition(":")
        if kind == "keychain":
            KeychainProvider().drop(body)
        elif kind == "sse":
            SecretService().drop(body)

    def needs_migration(self, token: str) -> bool:
        """True for the two shapes that predate this section."""
        return str(token).partition(":")[0] in ("b64", "dpapi")

    def migrated(self, name: str, token: str, value: str) -> str:
        """Move a legacy token to whatever protects it here today. The old token is
        returned unless the new one is readable, so a migration can never lose a
        licence that was working a moment earlier."""
        if not value:
            return token
        try:
            target = self.seal(name, value)
        except Exception:  # noqa: BLE001 - a provider that fails is not worth a crash
            return token
        if not target or target == token:
            return token
        try:
            if self.open(target) != value:
                return token
        except Exception:  # noqa: BLE001
            return token
        self.forget(token)
        log_line("SECRET_MIGRATED %s -> %s" % (token.partition(":")[0], target.partition(":")[0]))
        return target


# One "the key here is not mine to open" line per process: the dashboard reads
# the key on a five-second cache, and agent.log only keeps the last 200 lines.
_KEYSTORE_WARNED = False


class KeyStore:
    """``K_local``/``K_dev``: the operating system's own store first, a DPAPI blob
    on Windows, an owner-only file last (9.6).

    A key that lives in the Keychain or the Secret Service is recorded in
    ``device.key.provider`` as a token, because the bytes themselves are not on
    disk any more. The 0600 file remains supported for both reading and writing,
    so an installation that loses its keyring still works and one that gains it
    moves on its next write.
    """

    def __init__(self, directory: Path) -> None:
        self.directory = directory
        self.file = directory / KEY_NAME
        self.dpapi_file = directory / (KEY_NAME + ".dpapi")
        self.provider_file = directory / (KEY_NAME + ".provider")

    def has_material(self) -> bool:
        """Is a key stored here at all? Answering for it is a different question.

        The reader that asks is never the Agent that wrote the file: a dashboard
        built against an older copy needs exactly this distinction to report a
        version gap instead of an accusation.
        """
        return any(path.is_file() for path in (self.provider_file, self.dpapi_file, self.file))

    def _from_provider(self) -> bytes | None:
        if not self.provider_file.is_file():
            return None
        token = self.provider_file.read_text(encoding="ascii", errors="replace").strip()
        if not token:
            return None
        text = SecretStore(self.directory).open(token)
        raw = _b64_body(text) if text else b""
        return raw if len(raw) == 32 else None

    def load(self) -> bytes | None:
        stored = self._from_provider()
        if stored is not None:
            return stored
        if self.dpapi_file.is_file():
            sealed = self.dpapi_file.read_bytes()
            # A 2.3.2 blob was sealed without entropy; try that first, then the
            # entropy-bound form this class now writes.
            plain = _windows_dpapi(sealed, protect=False) or _windows_dpapi(sealed, protect=False, entropy=DPAPI_ENTROPY)
            if plain and len(plain) == 32:
                return plain
        if self.file.is_file():
            raw = self.file.read_bytes().strip()
            try:
                return base64.b64decode(raw)
            except ValueError:
                return None
        if self.has_material():
            # Once per process, because a dashboard asks every few seconds and the
            # log is a 200-line ring. The sentence names the two real causes - a
            # seal written by a build this one predates, or a Windows profile that
            # changed - and neither of them is a tampered licence.
            global _KEYSTORE_WARNED
            if not _KEYSTORE_WARNED:
                _KEYSTORE_WARNED = True
                log_line("KEYSTORE unreadable (sealed by another build or another Windows user)")
        return None

    def create(self) -> bytes:
        key = secrets.token_bytes(32)
        _secure_dir(self.directory)
        encoded = base64.b64encode(key).decode("ascii")
        store = SecretStore(self.directory)
        if store.has_vault():
            token = store.seal("device-key", encoded, use_device_key=False)
            if token.startswith(VAULT_PREFIXES) and store.open(token) == encoded:
                write_atomic(self.provider_file, (token + "\n").encode("ascii"))
                _harden(self.provider_file)
                log_line("KEYSTORE provider=%s (the key itself is not on disk)" % token.partition(":")[0])
                return key
            if self.provider_file.is_file():
                # A marker for a keyring that no longer answers is worse than no
                # marker: load() prefers it, and if the keyring ever returns it
                # would supply the key this folder no longer uses. The new key
                # goes to the 0600 file, so the pointer has to go with the old one.
                self.provider_file.unlink()
                log_line("KEYSTORE provider unusable; the 0600 key file is the record now")
        sealed = _windows_dpapi(key, protect=True, entropy=DPAPI_ENTROPY)
        if sealed is not None:
            write_atomic(self.dpapi_file, sealed)
            _harden(self.dpapi_file)
            return key
        write_atomic(self.file, base64.b64encode(key) + b"\n")
        _harden(self.file)
        if _is_windows():
            log_line("KEYSTORE_FALLBACK file, ACL limited to the current user (DPAPI refused)")
        else:
            log_line("KEYSTORE_FALLBACK file 0600 (no keyring provider on this machine)")
        return key

    def get(self) -> bytes:
        return self.load() or self.create()

    def clear(self) -> None:
        if self.provider_file.is_file():
            token = self.provider_file.read_text(encoding="ascii", errors="replace").strip()
            if token:
                SecretStore(self.directory).forget(token)
        for path in (self.file, self.dpapi_file, self.provider_file):
            if path.exists():
                path.unlink()


def seal_text(store: KeyStore, text: str) -> str:
    """Seal the serial with whatever this machine offers. The store is passed for
    its directory, which is where a fallback seal finds its key."""
    return SecretStore(store.directory).seal("serial", text)


def unseal_text(text: str, directory: Path | None = None) -> str:
    """Open any token shape, including the two that predate the providers.

    The directory only matters for hmac1, whose key is the device key; the default
    is the live state folder, so the older single-argument call still works.
    """
    return SecretStore(directory or state_dir()).open(text)


# =====================================================================
# device identity (8.2)
# =====================================================================
def _run(command: list[str]) -> str:
    try:
        completed = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=12,
            creationflags=0x08000000 if _is_windows() else 0,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    if completed.returncode != 0:
        return ""
    return (completed.stdout or "").strip()


def _windows_components() -> list[str]:
    parts: list[str] = []
    try:
        import winreg

        with winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Cryptography", 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY
        ) as key:
            parts.append(str(winreg.QueryValueEx(key, "MachineGuid")[0]))
    except OSError:
        pass
    board = _run(
        ["powershell", "-NoProfile", "-NonInteractive", "-Command",
         "(Get-CimInstance Win32_BaseBoard).SerialNumber"]
    )
    product = _run(
        ["powershell", "-NoProfile", "-NonInteractive", "-Command",
         "(Get-CimInstance Win32_ComputerSystemProduct).UUID"]
    )
    parts.extend([board, product])
    return parts


def _linux_component(path: str) -> str:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def _linux_components() -> list[str]:
    return [
        _linux_component("/etc/machine-id"),
        _linux_component("/sys/class/dmi/id/board_serial"),
        _linux_component("/sys/class/dmi/id/product_uuid"),
    ]


def _macos_components() -> list[str]:
    platform_uuid = ""
    for line in _run(["ioreg", "-rd1", "-c", "IOPlatformExpertDevice"]).splitlines():
        if "IOPlatformUUID" in line:
            platform_uuid = line.split("=")[-1].strip().strip('"')
            break
    serial = ""
    for line in _run(["system_profiler", "SPHardwareDataType"]).splitlines():
        if "Serial Number" in line:
            serial = line.split(":")[-1].strip()
            break
    volume = ""
    for line in _run(["diskutil", "info", "-plist", "/"]).splitlines():
        if "VolumeUUID" in line:
            volume = line.split("<string>")[-1].split("</string>")[0].strip()
            break
    return [platform_uuid, serial, volume]


def _normalise_component(value: str) -> str:
    return value.strip().strip("{}").replace(" ", "").lower()


def fingerprint() -> str:
    """``sha256:<hex>`` over three different components, best effort (8.2)."""
    system = platform.system().lower()
    if system == "windows":
        raw = _windows_components()
    elif system == "darwin":
        raw = _macos_components()
    else:
        raw = _linux_components()
    parts = [value for value in (_normalise_component(item) for item in raw) if value]
    parts = list(dict.fromkeys(parts))  # a duplicate source is a defect, not a component
    if not parts:
        raise AgentError("this machine exposes no device identifiers", code="DEVICE_UNIDENTIFIABLE", exit_code=EXIT_DEVICE)
    seed = "|".join(parts[:3]).encode("utf-8")
    return "sha256:" + hashlib.sha256(seed).hexdigest()


def device_record(directory: Path) -> dict[str, Any]:
    """Stable installation record. ``device_id`` never changes with hardware."""
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    changed = False
    if not record.get("device_id"):
        record["device_id"] = "dev-" + secrets.token_hex(8)
        record["created_at"] = now_ts()
        changed = True
    current = fingerprint()
    if record.get("fingerprint") != current:
        record["fingerprint"] = current
        record["fingerprint_at"] = now_ts()
        changed = True
    record.setdefault("seat", 1)
    if changed:
        write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))
    return record


def device_id(directory: Path) -> str:
    return str(device_record(directory)["device_id"])


# =====================================================================
# key ring cache
# =====================================================================
class KeyRing:
    """kid -> raw public key, cached in the state dir and refreshed on demand."""

    def __init__(self, directory: Path, fetch: Any = None) -> None:
        self.file = directory / KEYRING_NAME
        self.fetch = fetch
        self.keys: dict[str, str] = {}
        stored = read_json(self.file) or {}
        for kid, value in (stored.get("keys") or {}).items():
            if isinstance(kid, str) and isinstance(value, str):
                self.keys[kid] = value

    def refresh(self) -> None:
        if self.fetch is None:
            return
        try:
            body = self.fetch()
        except AgentError:
            return
        keys = body.get("keys") if isinstance(body, dict) else None
        if not isinstance(keys, dict) or not keys:
            return
        clean = {str(k): str(v) for k, v in keys.items() if isinstance(v, str)}
        if clean == self.keys:
            return
        self.keys = clean
        write_atomic(
            self.file,
            json.dumps({"keys": clean, "current": body.get("current"), "at": now_ts()}, sort_keys=True, indent=2).encode("utf-8"),
        )

    def public_key(self, kid: str) -> bytes | None:
        value = self.keys.get(kid)
        if not value:
            return None
        try:
            return base64.b64decode(value.encode("ascii"))
        except ValueError:
            return None


# =====================================================================
# serials
#
# The server derives the device key from ``sha256(normalise(code))``, where
# ``normalise`` drops the prefix and every separator. Getting this byte-wise
# wrong is a permanent 401, so it is implemented once here.
# =====================================================================
SERIAL_PREFIX = "MAPSIM"
SERIAL_SYMBOLS = 16
SERIAL_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


def normalise_serial(text: str) -> str:
    cleaned = "".join(ch for ch in (text or "").upper() if ch.isalnum())
    if cleaned.startswith(SERIAL_PREFIX):
        cleaned = cleaned[len(SERIAL_PREFIX) :]
    return cleaned


def serial_ok(text: str) -> bool:
    body = normalise_serial(text)
    return len(body) == SERIAL_SYMBOLS and all(ch in SERIAL_ALPHABET for ch in body)


def pretty_serial(text: str) -> str:
    body = normalise_serial(text)
    return SERIAL_PREFIX + "-" + "-".join(body[i : i + 4] for i in range(0, len(body), 4))


def device_key(code: str, device: str) -> bytes:
    seed = hashlib.sha256(normalise_serial(code).encode("ascii")).digest()
    return hmac.new(seed, f"mapsim-kdev-v1|{device}".encode("utf-8"), hashlib.sha256).digest()


class Api:
    def __init__(self, base_url: str, code: str, device: str, timeout: int = 20) -> None:
        self.base = base_url.rstrip("/")
        self.code = normalise_serial(code)
        self.device = device
        self.timeout = timeout

    def _call(self, method: str, path: str, payload: dict[str, Any] | None, signed: bool) -> dict[str, Any]:
        body = b"" if payload is None else json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        headers = {"Accept": "application/json", "User-Agent": f"{AGENT_NAME}/{AGENT_VERSION}"}
        if body:
            headers["Content-Type"] = "application/json"
        if signed:
            stamp = str(now_ts())
            nonce = secrets.token_hex(8)
            base = f"{method.upper()}\n{path}\n{stamp}\n{nonce}\n{hashlib.sha256(body).hexdigest()}".encode("utf-8")
            headers.update(
                {
                    "X-License-Key": self.code,
                    "X-Device-Id": self.device,
                    "X-Timestamp": stamp,
                    "X-Nonce": nonce,
                    "X-Signature": hmac.new(device_key(self.code, self.device), base, hashlib.sha256).hexdigest(),
                }
            )
        request = urllib.request.Request(self.base + path, data=body if body else None, headers=headers, method=method.upper())
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                text = response.read().decode("utf-8", errors="replace")
        except urllib.error.HTTPError as exc:
            text = exc.read().decode("utf-8", errors="replace")
            raise _refusal(exc.code, text) from None
        except (urllib.error.URLError, OSError) as exc:
            raise AgentError(f"cannot reach the licence server: {exc}", code="NETWORK", exit_code=EXIT_NETWORK) from None
        try:
            value = json.loads(text)
        except ValueError:
            raise AgentError("the licence server answered something that is not JSON", code="BAD_RESPONSE", exit_code=EXIT_NETWORK) from None
        if not isinstance(value, dict):
            raise AgentError("unexpected answer from the licence server", code="BAD_RESPONSE", exit_code=EXIT_NETWORK)
        return value

    def post(self, path: str, payload: dict[str, Any]) -> dict[str, Any]:
        return self._call("POST", path, payload, True)

    def get(self, path: str) -> dict[str, Any]:
        return self._call("GET", path, None, True)

    def public_keys(self) -> dict[str, Any]:
        return self._call("GET", "/v1/keys", None, False)


def _refusal(status: int, text: str) -> AgentError:
    code = ""
    message = ""
    verdict = ""
    try:
        body = json.loads(text)
        error = body.get("error") if isinstance(body.get("error"), dict) else body
        code = str(error.get("code") or "")
        message = str(error.get("message") or "")
        verdict = str(error.get("verdict") or "")
    except ValueError:
        message = text[:160]
    code = code or verdict or f"HTTP_{status}"
    table = {
        401: EXIT_REJECT,
        403: EXIT_REVOKED,
        404: EXIT_SERIAL_INVALID,
        409: EXIT_MISMATCH,
        410: EXIT_SERIAL_CONSUMED,
        422: EXIT_REJECT,
        429: EXIT_NETWORK,
    }
    exit_code = table.get(status, EXIT_REJECT if status < 500 else EXIT_NETWORK)
    if code in ("DEVICE_MISMATCH",):
        exit_code = EXIT_MISMATCH
    if code in ("REVOKED", "SUSPENDED", "BANNED_SECURITY", "BANNED_ADMIN"):
        exit_code = EXIT_REVOKED
    if code in ("LICENSE_NOT_FOUND", "SERIAL_INVALID"):
        exit_code = EXIT_SERIAL_INVALID
    # After the table, before anything can read a 409 as a device problem: the
    # account answers carry their own code, so they keep their own exit (§6.5).
    if code == "ACCOUNT_REQUIRED":
        exit_code = EXIT_ACCOUNT_REQUIRED
    if code == "ACCOUNT_MISMATCH":
        exit_code = EXIT_ACCOUNT_MISMATCH
    return AgentError(message or f"the licence server refused the request ({status})", code=code, exit_code=exit_code)


# =====================================================================
# lease file
# =====================================================================
def lease_path() -> Path:
    return state_dir() / LEASE_NAME


def load_lease(directory: Path | None = None) -> dict[str, Any] | None:
    path = (directory or state_dir()) / LEASE_NAME
    envelope = read_json(path)
    if envelope is None:
        return None
    if not isinstance(envelope.get("payload"), dict) or not isinstance(envelope.get("sig"), str):
        return None
    return envelope


def lease_body(stored: dict[str, Any]) -> bytes:
    """The exact bytes written to ``lease.json`` and to every terminal copy.

    ``ensure_ascii=False`` is mandatory, not cosmetic: the EA recomputes the
    integrity stamp over the *bytes it finds in the file*, while the Agent
    computed it over the canonical payload. A payload carrying a Persian
    label or account name would otherwise be written as ``\\uXXXX`` escapes
    and the stamp could never match, so every write goes through here.
    """
    return json.dumps(
        stored, sort_keys=True, separators=(",", ":"), ensure_ascii=False
    ).encode("utf-8")


def store_lease(directory: Path, envelope: dict[str, Any], key: bytes) -> dict[str, Any]:
    """Write the transport envelope with its integrity stamp (5.4 / 5.6)."""
    payload = envelope["payload"]
    signature = envelope["sig"]
    stored = {"payload": payload, "sig": signature, "sig_local": sig_local(key, payload, signature)}
    body = lease_body(stored)
    if len(canonical_bytes(payload)) > 4096 or len(body) > LEASE_FILE_MAX:
        raise AgentError("the server sent a lease larger than the protocol allows", code="LEASE_TOO_LARGE")
    write_atomic(directory / LEASE_NAME, body)
    return stored


def stored_sig_local(envelope: dict[str, Any], key: bytes) -> str:
    """Recompute the stamp over what is on disk and compare, in constant time."""
    payload = envelope.get("payload")
    signature = envelope.get("sig")
    if not isinstance(payload, dict) or not isinstance(signature, str):
        return ""
    return sig_local(key, payload, signature)


# =====================================================================
# verdicts (7.1 / 5.7)
# =====================================================================
ENTITLEMENTS = (
    "ENTRY_NORMAL",
    "ENTRY_RECOVERY",
    "MANAGE_POSITION",
    "PARTIAL",
    "BREAKEVEN",
    "RULES_APPLY",
    "STRUCTURE",
    "DASHBOARD",
)
MANAGEMENT_ALWAYS = ("MANAGE_POSITION", "PARTIAL", "BREAKEVEN")


def _as_int(value: Any, default: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


class Verdict:
    def __init__(self, code: str, *, entries: bool, management: bool, payload: dict[str, Any] | None, note: str = "") -> None:
        self.code = code
        self.entries = entries
        self.management = management
        self.payload = payload or {}
        self.note = note

    @property
    def entitlements(self) -> list[str]:
        values = self.payload.get("ent")
        return [str(item) for item in values] if isinstance(values, list) else []

    def allowed(self, entitlement: str) -> bool:
        if entitlement in MANAGEMENT_ALWAYS:
            return self.management
        return self.entries and entitlement in self.entitlements

    @property
    def exp(self) -> int:
        return _as_int(self.payload.get("exp"))

    @property
    def lic_exp(self) -> int:
        """End of the paid term, or 0 on a lease signed before server v1.6.2."""
        return _as_int(self.payload.get("lic_exp"))

    @property
    def grace_until(self) -> int:
        return _as_int(self.payload.get("grace_until"))

    @property
    def valid_until(self) -> int:
        """When this licence finally stops, as opposed to when it renews.

        ``exp`` is the *lease*: a 72 h ticket the Agent replaces every six
        hours, so a yearly licence counted down from it reported "2 days"
        (server v1.6.2 added ``lic_exp`` to fix exactly that). A lease written
        by an older server has no ``lic_exp``, and then the lease is the most
        this file can prove.
        """
        return self.lic_exp or self.exp

    @property
    def days_left(self) -> int:
        """Calendar days between today and the end of the licence, UTC.

        It used to be whole 24 h periods, which read one day short for the
        whole of the first day: a licence bought for 365 days showed 364 a
        minute after it was issued, and the dashboard build - which counts
        calendar days - showed 365 for the same date. Two numbers for one
        date on two screens of one product look like a broken validity read,
        so both halves now count the way a customer does: the last day is 0,
        tomorrow is 1.
        """
        return max(0, int(self.valid_until // 86400 - now_ts() // 86400))

    @property
    def lease_days(self) -> int:
        return max(0, (self.exp - now_ts()) // 86400)

    @property
    def key_hint(self) -> str:
        return str(self.payload.get("key") or "")

    @property
    def lease_account(self) -> str:
        """The trading account the SERVER signed onto this lease, or "".

        Read-only evidence for the layers above: ``status`` prints it as
        ``lease_account`` next to the ``account_*`` fields describing what the
        terminal reports right now, because those two disagreeing is the single most
        common licence problem that is not a licence problem (the Expert moved to
        another account, or B-123 bound the wrong folder in the first place).
        """
        return str(self.payload.get("acct") or "").strip()

    @property
    def lease_broker(self) -> str:
        return str(self.payload.get("brok") or "").strip()

    @property
    def gate_signed(self) -> int | None:
        """The account-gate bit this lease was signed under, or None if it predates it.

        The distinction is the whole point of the field. ``0`` is a decision: the
        server knew about the account rule (v1.17.0) and signed anyway, because this
        licence is exempt or the legacy deadline has not been set. ``None`` is the
        absence of a decision: a lease signed by an older server. A reader that
        flattens them turns a licence that was never judged into one that was judged
        and excused, and that is exactly how an unbound lease survives an upgrade.
        """
        if "gate" not in self.payload:
            return None
        return _as_int(self.payload.get("gate"))

    def lines(self) -> list[str]:
        # ``expiry`` and ``days_left`` mean the licence, because that is what a
        # customer reads; the lease keeps its own pair right below it. Both
        # pairs are the same number when the server predates lic_exp.
        valid = self.valid_until
        return [
            f"status={self.code}",
            f"code={self.code}",
            f"key={self.key_hint}",
            f"product={self.payload.get('prod', '')}",
            f"expiry={valid}",
            f"expiry_utc={utc_text(valid)}",
            f"days_left={self.days_left}",
            f"days_source={'licence' if self.lic_exp else 'lease'}",
            f"license_expiry={self.lic_exp}",
            f"license_expiry_utc={utc_text(self.lic_exp)}",
            f"lease_expiry={self.exp}",
            f"lease_expiry_utc={utc_text(self.exp)}",
            f"lease_days={self.lease_days}",
            f"grace_until_utc={utc_text(self.grace_until)}",
            f"entitlements={','.join(self.entitlements)}",
            # What the licence is registered for, beside the licence facts the menu
            # already shows. Named ``lease_*`` on purpose: the account the Expert is
            # running on is a separate live answer (``account_*``), and letting one
            # layer borrow the other's value is the defect this release closes.
            f"lease_account={self.lease_account or '-'}",
            f"lease_broker={self.lease_broker or '-'}",
            f"lease_account_type={self.payload.get('acct_type') or '-'}",
            f"gate_signed={'-' if self.gate_signed is None else self.gate_signed}",
            f"warning={self.note}",
            f"agent={AGENT_VERSION}",
        ]


def evaluate(
    envelope: dict[str, Any] | None,
    *,
    ring: KeyRing,
    key: bytes | None,
    device: str,
    product: str = "",
    last_seen: int = 0,
    now: int | None = None,
) -> Verdict:
    """The 5.7 order, one implementation for verify/status/refresh reporting."""
    now = now_ts() if now is None else now
    if envelope is None:
        return Verdict("NO_LEASE", entries=False, management=True, payload=None)
    payload = envelope.get("payload")
    signature = envelope.get("sig")
    if not isinstance(payload, dict) or not isinstance(signature, str):
        return Verdict("LEASE_MALFORMED", entries=False, management=True, payload=None)
    if _as_int(payload.get("v")) != 2:
        return Verdict("UNSUPPORTED_LEASE", entries=False, management=True, payload=payload)

    iat = _as_int(payload.get("iat"))
    nbf = _as_int(payload.get("nbf"), iat)
    exp = _as_int(payload.get("exp"))
    srv_time = _as_int(payload.get("srv_time"))
    now_eff = max(now, last_seen)

    if now < last_seen - CLOCK_SKEW:
        return Verdict("CLOCK_SKEW", entries=False, management=True, payload=payload, note="clock rolled back")
    if now_eff < nbf:
        return Verdict("NOT_YET_VALID", entries=False, management=True, payload=payload)
    if now_eff > exp:
        code = "GRACE" if now_eff <= _as_int(payload.get("grace_until")) else "EXPIRED"
        return Verdict(code, entries=False, management=True, payload=payload, note="refresh the licence")
    if exp - now_eff > MAX_LEASE_SPAN:
        return Verdict("LEASE_SPAN_VIOLATION", entries=False, management=True, payload=payload)

    if product and str(payload.get("prod") or "") != product:
        return Verdict("PRODUCT_MISMATCH", entries=False, management=True, payload=payload)

    # Signature before the stamp: a lease whose Ed25519 signature does not
    # verify is not ours, whatever its local stamp says.
    public = ring.public_key(str(payload.get("kid") or ""))
    if public is None:
        return Verdict("LEASE_TAMPERED", entries=False, management=True, payload=payload, note="unknown signing key")
    if not ed25519_verify(public, canonical_bytes(payload), _b64(signature)):
        return Verdict("LEASE_TAMPERED", entries=False, management=True, payload=payload, note="signature")

    if key is None:
        # Nothing to compare the stamp with. The lease above this line carries a
        # signature the server made and dates that hold; only the local stamp is
        # unverifiable, and an unverifiable stamp is not a forged one.
        return Verdict(KEYSTORE_CODE, entries=False, management=True, payload=payload, note="device key unreadable")
    if not hmac.compare_digest(stored_sig_local(envelope, key), str(envelope.get("sig_local") or "")):
        return Verdict("LEASE_TAMPERED", entries=False, management=True, payload=payload, note="integrity stamp")

    if device and str(payload.get("dev") or "") != device:
        return Verdict("DEVICE_MISMATCH", entries=False, management=True, payload=payload)

    note = ""
    if srv_time and now + CLOCK_SKEW < srv_time:
        note = "clock is behind the server"
    return Verdict("ACTIVE", entries=True, management=True, payload=payload, note=note)


def _b64(text: str) -> bytes:
    try:
        return base64.b64decode(text.encode("ascii"))
    except ValueError:
        return b""


# =====================================================================
# terminals and distribution (10.2)
# =====================================================================
# 2.3.1: the customer may name the folder himself. Everything below therefore
# accepts the shapes he can copy from MetaTrader - the MQL5 folder, the
# MetaTrader 5 folder above it, a MetaQuotes ``Terminal/<id>`` data folder, a
# ``drive_c``, a whole Wine prefix, and the Windows form ``C:\\...`` - and
# converts it into the one folder the Expert reads.
DRIVE_MQL5_PATTERNS = (
    "Program Files/*/MQL5",
    "Program Files/*/*/MQL5",
    "users/*/AppData/Roaming/MetaQuotes/Terminal/*/MQL5",
)


def _looks_like_mql5(folder: Path) -> bool:
    """A usable MQL5 tree carries ``Files`` plus at least one code folder.

    The name alone is not proof: pointing the lease at a folder that only
    happens to be called ``MQL5`` produces the silent NO_LEASE this module
    exists to prevent.
    """
    if not (folder / "Files").is_dir():
        return False
    return any(
        (folder / name).is_dir() for name in ("Experts", "Indicators", "Scripts", "Libraries")
    )


def wine_drive_roots() -> list[Path]:
    """Every ``drive_c`` on this machine where Windows software can live.

    MetaTrader on Linux and macOS runs in a Wine prefix the customer may have
    named anything: the default ``~/.wine``, the Flatpak prefix, or a hand-made
    one such as ``~/mt5``. Scanning only ``~/.wine`` reported ``terminals=0`` on
    a machine whose Expert was running right next door, so every prefix under
    the home folder is considered.
    """
    if platform.system().lower() == "windows":
        return []
    home = Path(os.path.expanduser("~"))
    seeds = [
        home / ".wine",
        home / ".var" / "app" / "net.metaquotes.wine.metatrader5",
        home / ".local" / "share" / "wineprefixes" / "metatrader5",
        home / "Library" / "Application Support" / "net.metaquotes.wine.metatrader5",
    ]
    for pattern in ("*/drive_c", "*/*/drive_c"):
        try:
            seeds.extend(item.parent for item in home.glob(pattern))
        except OSError:
            pass
    roots: list[Path] = []
    for seed in seeds:
        drive = seed / "drive_c"
        if drive.is_dir() and drive not in roots:
            roots.append(drive)
    return roots


def _glob_dirs(root: Path, pattern: str) -> list[Path]:
    try:
        return [Path(item) for item in sorted(glob.glob(str(root / pattern))) if Path(item).is_dir()]
    except OSError:
        return []


def _preferred_mql5(folders: list[Path]) -> Path | None:
    """The folder that already holds a lease copy wins, then a shaped tree."""
    if not folders:
        return None
    folders.sort(
        key=lambda item: (
            not item.joinpath(*MQL5_SUBDIR).is_dir(),
            not _looks_like_mql5(item),
        )
    )
    return folders[0]


def _mql5_from(base: Path) -> Path | None:
    """Best ``MQL5`` folder at or inside ``base``, or None.

    One function serves both readers: a path the customer typed
    (``link-terminal --path``) and a path an older menu recorded. A stale entry
    that names the MetaTrader folder then starts working instead of writing the
    lease one level too high, where the Expert never looks.
    """
    if base.name == "MQL5" and base.is_dir():
        return base
    if not base.is_dir():
        return None
    inline = base / "MQL5"
    if inline.is_dir():
        return inline
    drive = base if base.name == "drive_c" else base / "drive_c"
    if drive.is_dir():
        for pattern in DRIVE_MQL5_PATTERNS:
            chosen = _preferred_mql5(_glob_dirs(drive, pattern))
            if chosen is not None:
                return chosen
    if _looks_like_mql5(base):
        return base
    return None


def _windows_drive(text: str) -> tuple[str, str] | None:
    """``C:\\Program Files\\...`` -> ("c", "Program Files/..."); None otherwise."""
    if len(text) < 2 or text[1] != ":" or not text[0].isalpha():
        return None
    return text[0].lower(), text[2:].lstrip("/")


def resolve_terminal(raw: str) -> tuple[Path, str]:
    """Turn what the customer typed into the MQL5 folder, or say why not.

    A wrong entry is worse than none: ``distribute`` copies the lease into
    ``<MQL5>/Files/MapsimLive`` and the Expert reads it from there, so a folder
    that only *looks* right produces a silent NO_LEASE hours later. Anything
    accepted here is checked for the shape of an MQL5 tree, and a Windows path
    is mapped through the Wine prefix it belongs to before that check.

    Returns the folder and a one-line note when the value had to be corrected.
    """
    text = raw.strip().strip('"').strip("'").strip()
    if not text:
        raise AgentError(
            "no folder was given - pass the MQL5 folder of your MetaTrader 5 data folder",
            code="TERMINAL_NOT_FOUND",
            exit_code=EXIT_REJECT,
        )
    # Customers copy the path from MetaTrader on Windows, so backslashes arrive
    # here even on Linux, and a hand-typed path may carry an unexpanded variable.
    text = os.path.expandvars(os.path.expanduser(text.replace("\\", "/")))
    candidates: list[Path] = []
    windows = _windows_drive(text)
    if windows is not None:
        drive, rest = windows
        for root in wine_drive_roots():
            base = root if drive == "c" else root.parent / f"drive_{drive}"
            if base.is_dir():
                candidates.append(base / rest if rest else base)
    if not candidates:
        candidates.append(Path(text))
    for candidate in candidates:
        folder = _mql5_from(Path(os.path.abspath(str(candidate))))
        if folder is None:
            continue
        note = ""
        if str(folder) != str(candidate):
            note = f"{candidate} is the MetaTrader 5 folder; the lease goes to {folder}"
        return folder, note
    found = discover_terminals()
    where = ""
    if found:
        where = " Folders found on this machine: " + ", ".join(str(item) for item in found[:4])
    raise AgentError(
        f"{text} is not a MetaTrader 5 MQL5 folder.{where} "
        "In MetaTrader 5 use File > Open Data Folder and pass the folder named MQL5 inside it.",
        code="TERMINAL_NOT_FOUND",
        exit_code=EXIT_REJECT,
    )


def terminal_folders(directory: Path) -> list[Path]:
    """Every MQL5 folder the Menu recorded. The Agent never guesses.

    Order: ``EA_MQL5`` environment variable, ``ea_mql5.txt`` (one path per
    line), then ``ea-state.env`` (``EA_MQL5=`` lines written by the menu).
    Missing folders are skipped silently: a terminal may have been removed
    since the menu last ran.
    """
    values: list[str] = []
    env = os.environ.get("EA_MQL5", "").strip()
    if env:
        values.append(env)
    for name in (TERMINAL_LIST_NAME, ENV_FILE_NAME):
        path = directory / name
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            text = line.strip().strip('"')
            if not text or text.startswith("#"):
                continue
            if "=" in text:
                key, _, value = text.partition("=")
                if key.strip() != "EA_MQL5":
                    continue
                text = value.strip().strip('"')
            if text:
                values.append(text)
    folders: list[Path] = []
    for value in values:
        folder = Path(value).expanduser()
        if not folder.is_dir():
            continue
        # An entry written by an older menu may name the MetaTrader folder or the
        # whole Wine prefix instead of its MQL5 child. Deliver to the folder the
        # Expert reads from, so that entry starts working instead of staying
        # silent, and a wrong folder stops collecting an unread lease copy.
        corrected = _mql5_from(folder)
        target = corrected if corrected is not None else folder
        if target not in folders:
            folders.append(target)
    return folders


def guard_bytes(key: bytes, device: str) -> bytes:
    """``license_guard.dat``: version, K_local, device id. No expiry (5.6)."""
    return f"1\n{key.hex()}\n{device}\n".encode("ascii")


def distribute(directory: Path, stored: dict[str, Any], key: bytes, device: str) -> list[str]:
    """Copy the lease and the guard into every terminal the menu knows about."""
    written: list[str] = []
    body = lease_body(stored)
    guard = guard_bytes(key, device)
    for folder in terminal_folders(directory):
        target = folder.joinpath(*MQL5_SUBDIR)
        try:
            target.mkdir(parents=True, exist_ok=True)
            write_atomic(target / LEASE_COPY_NAME, body)
            write_atomic(target / GUARD_COPY_NAME, guard)
            written.append(str(target))
        except OSError as exc:
            log_line(f"DISTRIBUTE failed {target}: {exc}")
    if not written:
        log_line("NO_TERMINAL no MQL5 folder recorded; lease kept in the state dir")
    return written


def remove_terminal_copies(directory: Path) -> None:
    for folder in terminal_folders(directory):
        target = folder.joinpath(*MQL5_SUBDIR)
        for name in (LEASE_COPY_NAME, GUARD_COPY_NAME):
            path = target / name
            try:
                if path.exists():
                    path.unlink()
            except OSError:
                pass


def discover_terminals() -> list[Path]:
    """Every MQL5 folder this machine exposes, in a stable order (10.2).

    A guessed path is worse than no path: ``distribute`` copies the lease into
    ``<MQL5>/Files/MapsimLive`` and the EA reads it from there, so a wrong
    entry only produces a silent NO_LEASE. The patterns below are the default
    install locations per OS; ``link-terminal --path`` exists for everything
    else (portable installs, a Wine prefix outside the home directory).
    """
    system = platform.system().lower()
    patterns: list[str] = []
    home = Path(os.path.expanduser("~"))
    if system == "windows":
        roaming = os.environ.get("APPDATA", "").strip()
        if roaming:
            patterns.append(str(Path(roaming) / "MetaQuotes" / "Terminal" / "*" / "MQL5"))
        program = os.environ.get("ProgramFiles", "").strip()
        if program:
            patterns.append(str(Path(program) / "MetaTrader 5" / "MQL5"))
    else:
        if system == "darwin":
            patterns.append(str(home / "Library" / "Application Support" / "*" / "MQL5"))
        for drive in wine_drive_roots():
            patterns.append(
                str(drive / "users" / "*" / "AppData" / "Roaming" / "MetaQuotes" / "Terminal" / "*" / "MQL5")
            )
            patterns.append(str(drive / "Program Files" / "*" / "MQL5"))
            patterns.append(str(drive / "Program Files" / "*" / "*" / "MQL5"))
    found: list[Path] = []
    for pattern in patterns:
        for candidate in sorted(glob.glob(pattern)):
            folder = Path(candidate)
            if folder.is_dir() and folder not in found:
                found.append(folder)
    # The data folder the Expert really writes to comes first: it already holds
    # Files/MapsimLive once the bot has run, so it is the one to offer a customer.
    found.sort(
        key=lambda item: (
            not item.joinpath(*MQL5_SUBDIR).is_dir(),
            not _looks_like_mql5(item),
        )
    )
    return found


def record_terminals(directory: Path, folders: list[Path]) -> list[Path]:
    """Merge ``folders`` into ``ea_mql5.txt``; returns the full known list."""
    path = directory / TERMINAL_LIST_NAME
    known = terminal_folders(directory)
    added = False
    for folder in folders:
        if folder not in known:
            known.append(folder)
            added = True
    if added or not path.exists():
        text = "\n".join(str(item) for item in known) + ("\n" if known else "")
        write_atomic(path, text.encode("utf-8"))
    return known


# =====================================================================
# single-run lock (9.5)
# =====================================================================
class LeaseLock:
    """Exclusive lock file; stale after 120 s or when its process is gone."""

    def __init__(self, directory: Path) -> None:
        self.path = directory / LOCK_NAME

    def __enter__(self) -> "LeaseLock":
        _secure_dir(self.path.parent)
        for _ in range(2):
            try:
                handle = os.open(str(self.path), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            except FileExistsError:
                if not self._stale():
                    raise AgentError("another refresh is already running", code="LOCKED", exit_code=EXIT_OK) from None
                try:
                    self.path.unlink()
                except OSError:
                    pass
                continue
            os.write(handle, str(os.getpid()).encode("ascii"))
            os.close(handle)
            return self
        raise AgentError("could not take the refresh lock", code="LOCKED", exit_code=EXIT_OK)

    def _stale(self) -> bool:
        try:
            age = now_ts() - int(self.path.stat().st_mtime)
        except OSError:
            return True
        if age > LOCK_STALE_SECONDS:
            return True
        try:
            pid = int(self.path.read_text(encoding="ascii").strip() or "0")
        except (OSError, ValueError):
            return False
        if pid <= 0 or _is_windows():
            return False
        try:
            os.kill(pid, 0)
        except OSError:
            return True
        return False

    def __exit__(self, *_exc: Any) -> None:
        try:
            self.path.unlink()
        except OSError:
            pass


# =====================================================================
# state
# =====================================================================
LICENCES_FIELD = "licences"
ACTIVE_SLOT_FIELD = "active_slot"


def licence_slot(device: str, serial: str) -> str:
    """A stable, unrecoverable id for one licence on one machine.

    ``device.json`` is the file a support bundle carries, so the licence list is
    keyed by a digest and never by the serial: keyed with this installation's
    identity, the same machine recognises the same licence again while two
    machines produce different tokens for it, and nobody can read a serial out of
    the record. It is a label, not a secret and not a credential.
    """
    digest = hmac.new(
        str(device or "device").encode("utf-8"),
        b"mapsim-slot-v1|" + normalise_serial(serial).encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    return digest[:12]


def licence_records(directory: Path) -> list[dict[str, Any]]:
    """Every serial this machine has been told about, in the order it learned them."""
    record = read_json(directory / DEVICE_NAME) or {}
    entries = record.get(LICENCES_FIELD)
    if not isinstance(entries, list):
        return []
    return [item for item in entries if isinstance(item, dict) and item.get("token")]


def remember_licence(directory: Path, serial: str, *, active: bool = True) -> str:
    """Seal ``serial`` into the machine's licence list and return its slot.

    This is the §7.5 half of the state problem. ``device.json`` held exactly one
    sealed serial, and writing a second licence overwrote the first - so a
    customer running the Assistance build on one account and the Automatic build
    on another could lose the record of whichever he typed last, including the
    record he needed in order to retry an activation the server had not finished.
    A list changes the write from destructive to additive; the single ``serial``
    field is still maintained next to it, because every older reader - this
    file's ``stored_serial``, the menu, the dashboard gate - looks there.

    ``active`` says which licence this machine currently answers for. A serial
    that is merely *known* (learned before the server said yes, §7.3) is kept
    without being promoted, so a refused second licence cannot silently take over
    a machine that is trading under the first one.
    """
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    slot = licence_slot(str(record.get("device_id") or "device"), serial)
    raw = record.get(LICENCES_FIELD)
    entries = [item for item in raw if isinstance(item, dict)] if isinstance(raw, list) else []

    # An installation predating this field keeps its serial in ``serial`` and has
    # no list. Adopt it before anything can overwrite it, or the first activation
    # of a second licence loses the first licence's retry material.
    carried = str(record.get("serial") or "")
    if carried and not any(str(item.get("token") or "") == carried for item in entries):
        entries.append({"token": carried, "slot": "", "at": _as_int(record.get("last_seen_srv_time"))})

    known = {str(item.get("slot") or ""): item for item in entries if item.get("slot")}
    if slot in known and known[slot].get("token"):
        # Re-sealing the same serial would mint a second blob for one licence and
        # the list would grow on every refresh.
        token = str(known[slot]["token"])
        known[slot]["at"] = now_ts()
    else:
        token = seal_text(KeyStore(directory), pretty_serial(serial))
        entries = [item for item in entries if str(item.get("token") or "") != token]
        entries.append({"token": token, "slot": slot, "at": now_ts()})

    record[LICENCES_FIELD] = entries
    if active or not record.get("serial"):
        record["serial"] = token
        record[ACTIVE_SLOT_FIELD] = slot
    write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))
    _harden(path)
    return slot


def stored_serials(directory: Path) -> list[str]:
    """The serials this machine holds, the active one first. Never empty-safe: a
    record written by an older Agent is read through ``stored_serial``, which is
    also where a legacy seal gets migrated."""
    record = read_json(directory / DEVICE_NAME) or {}
    active = str(record.get(ACTIVE_SLOT_FIELD) or "")
    store = SecretStore(directory)
    ordered: list[str] = []
    for item in sorted(licence_records(directory), key=lambda entry: str(entry.get("slot") or "") == active, reverse=True):
        value = store.open(str(item.get("token") or ""))
        if value and value not in ordered:
            ordered.append(value)
    if not ordered:
        legacy = stored_serial(directory)
        if legacy:
            ordered.append(legacy)
    return ordered


def forget_licences(directory: Path) -> list[str]:
    """Every sealed token this machine holds, so a removal can destroy all of them.

    Deleting ``device.json`` stops being enough the moment a second serial exists:
    the serial itself may live in the Keychain or the Secret Service, named and
    readable after every local trace is gone (see ``cmd_uninstall``).
    """
    record = read_json(directory / DEVICE_NAME) or {}
    tokens = [str(item.get("token") or "") for item in licence_records(directory)]
    single = str(record.get("serial") or "")
    if single and single not in tokens:
        tokens.append(single)
    return [token for token in tokens if token]


def remember(directory: Path, *, serial: str = "", last_seen: int = 0) -> None:
    """Persist what this machine knows, without ever writing the serial itself."""
    if serial:
        remember_licence(directory, serial)
    if not last_seen:
        return
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    record["last_seen_srv_time"] = max(int(record.get("last_seen_srv_time") or 0), int(last_seen))
    write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))
    # device.json is the file a support bundle ends up carrying, so it gets the
    # explicit rule as well as the folder default: a record written by an older
    # Agent inherited the folder's permissions and nothing else.
    _harden(path)


def stored_serial(directory: Path) -> str:
    """The serial, and on the way past the one chance an old installation gets to
    move itself onto a real provider. Nothing about the value is logged."""
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    token = str(record.get("serial") or "")
    if not token:
        return ""
    store = SecretStore(directory)
    value = store.open(token)
    if value and store.needs_migration(token):
        moved = store.migrated("serial", token, value)
        if moved != token:
            record["serial"] = moved
            write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))
            _harden(path)
    return value


def last_seen(directory: Path) -> int:
    record = read_json(directory / DEVICE_NAME) or {}
    return _as_int(record.get("last_seen_srv_time"))


def remember_refusal(directory: Path, code: str, message: str) -> None:
    """Keep the server's own block on disk so every reader reports the same thing."""
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    record[REFUSAL_FIELD] = {"code": code, "at": now_ts(), "message": message[:200]}
    write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))


def clear_refusal(directory: Path) -> None:
    path = directory / DEVICE_NAME
    record = read_json(path) or {}
    if REFUSAL_FIELD not in record:
        return
    record.pop(REFUSAL_FIELD, None)
    write_atomic(path, json.dumps(record, sort_keys=True, indent=2).encode("utf-8"))


def refusal_record(directory: Path) -> dict[str, Any]:
    record = read_json(directory / DEVICE_NAME) or {}
    value = record.get(REFUSAL_FIELD)
    return value if isinstance(value, dict) else {}


def locked_verdict(directory: Path, verdict: Verdict) -> Verdict:
    """A recorded server block outranks a lease that still looks valid.

    Only a refusal at or after the lease was issued counts, so a successful
    re-activation is never shadowed by an older block. ``entries`` goes false and
    ``management`` stays as it was: a blocked licence must never strip the
    protection off a position that is already open (I-3).
    """
    refusal = refusal_record(directory)
    code = str(refusal.get("code") or "")
    if code not in LOCK_CODES:
        return verdict
    if _as_int(refusal.get("at")) < _as_int(verdict.payload.get("iat")):
        return verdict
    return Verdict(
        code,
        entries=False,
        management=verdict.management,
        payload=verdict.payload,
        note="locked by the licence server - contact support",
    )


def api_base(args: argparse.Namespace) -> str:
    return (
        getattr(args, "api", None)
        or os.environ.get("MAPSIM_API_URL", "").strip()
        or DEFAULT_API
    )


def current_verdict(directory: Path, product: str = "", *, fetch_keys: bool = False) -> Verdict:
    store = KeyStore(directory)
    key = store.load()
    ring = KeyRing(directory)
    if fetch_keys and store.load() is not None:
        serial = stored_serial(directory)
        if serial:
            ring.fetch = Api(api_base(_BlankArgs()), serial, device_id(directory)).public_keys
            ring.refresh()
    return locked_verdict(
        directory,
        evaluate(
            load_lease(directory),
            ring=ring,
            key=key,
            device=device_id(directory),
            product=product,
            last_seen=last_seen(directory),
        ),
    )


class _BlankArgs:
    api = None


# =====================================================================
# commands
# =====================================================================
def print_status(verdict: Verdict) -> None:
    for line in verdict.lines():
        print(line)


def print_evidence(evidence: dict[str, Any]) -> None:
    """Say what this machine proved about the trading account, in the menu's format.

    Every field exists so no layer downstream has to re-derive it: the control centre
    prints ``account_state`` and the customer reads the same word the Agent used to
    decide. Candidate folders are listed because §7.2's manual entry is only possible
    if he can tell his two terminals apart - and because "which one did you bind?" is
    the first question support asks after a mismatch.
    """
    print(f"account_state={evidence.get('state', '')}")
    print(f"account_login={evidence.get('login', '')}")
    print(f"account_broker={evidence.get('broker', '')}")
    print(f"account_type={evidence.get('account_type', '')}")
    print(f"account_terminal={evidence.get('folder', '')}")
    print(f"account_age={_as_int(evidence.get('age'), -1)}")
    print(f"account_max_age={_as_int(evidence.get('max_age'))}")
    print(f"account_source={evidence.get('source', '')}")
    print(f"account_note={evidence.get('note', '')}")
    for index, item in enumerate(evidence.get("candidates") or [], start=1):
        print(
            f"account_candidate={index}|{item.get('folder', '')}|{item.get('login', '')}"
            f"|{item.get('age', -1)}|{'fresh' if item.get('fresh') else 'stale'}"
        )


def print_gate(body: dict[str, Any]) -> None:
    """Carry the server's own gate answer out to the menu.

    The rule is decided on the server (D-120); nothing here interprets it. A response
    from an older host has no ``gate`` member and prints nothing at all, which is the
    honest answer - the reader then falls back to the ``gate_signed`` bit on the lease
    and knows it is reading a signature rather than a statement.
    """
    gate = body.get("gate") if isinstance(body.get("gate"), dict) else {}
    if not gate:
        return

    def flag(value: Any) -> str:
        if isinstance(value, bool):
            return "1" if value else "0"
        return str(value)

    for name in ("policy", "applies", "enforced", "bound", "registered"):
        if name in gate:
            print(f"gate_{name}={flag(gate.get(name))}")
    if "legacy_enforce_at" in gate:
        moment = _as_int(gate.get("legacy_enforce_at"))
        print(f"gate_legacy_enforce_at={moment}")
        print(f"gate_legacy_enforce_at_utc={utc_text(moment) if moment else '-'}")
    if gate.get("reason"):
        print(f"gate_reason={str(gate.get('reason'))[:200]}")


def read_evidence(directory: Path, verdict: Verdict, args: argparse.Namespace) -> dict[str, Any]:
    """The evidence block for a reporting command, with nothing fatal in it.

    ``status`` and ``verify`` are read on every screen of the control centre, so a
    mistuned ``MAPSIM_SNAPSHOT_MAX_AGE`` must not turn the whole licence panel into an
    error: the bad value is reported as ``account_state=invalid`` with the reason, and
    the signed facts printed above it stay true.
    """
    try:
        return account_evidence(
            directory,
            bound_login=verdict.lease_account,
            terminal=getattr(args, "terminal", "") or "",
            max_age=getattr(args, "max_age", 0) or 0,
        )
    except AgentError as exc:
        return {
            "state": "invalid",
            "login": "",
            "broker": "",
            "account_type": "",
            "folder": "",
            "age": -1,
            "max_age": 0,
            "candidates": [],
            "note": str(exc),
        }


def resolve_account(directory: Path, args: argparse.Namespace, *, bound_login: str = "") -> dict[str, Any]:
    """§7.2 steps 1-4 for either verb: prove one terminal's account, or say what is missing.

    ``--login`` is the manual-entry path and outranks the snapshot, which is what the
    customer needs when MetaTrader has not run on this machine yet or when the folder
    he was sold is not the one he meant. Without it, ``--terminal`` is read alone, and
    folders that disagree are resolved by the account the lease already carries - never
    by whichever ``snapshot.json`` was touched last (B-123).

    Two answers stop the call here, because going on would mean guessing:
    ``ambiguous`` and ``unknown``. An empty answer does NOT stop it. The account may
    already be registered on the portal - the state the gate exists to encourage - and
    the server is the layer that decides (§6.1), so the Agent's job on this path is to
    send nothing it cannot stand behind and to say out loud that it did.
    """
    manual_login, manual_broker, complaint = account_pair(
        getattr(args, "login", "") or "", getattr(args, "broker", "") or ""
    )
    if complaint:
        raise AgentError(
            f"{complaint}, and it was typed rather than detected; nothing was sent to the server",
            code="ACCOUNT_INVALID",
            exit_code=EXIT_REJECT,
        )
    evidence = account_evidence(
        directory,
        bound_login=bound_login,
        terminal=getattr(args, "terminal", "") or "",
        max_age=getattr(args, "max_age", 0) or 0,
    )
    note = str(evidence.get("note") or "")

    if manual_login:
        detected = str(evidence.get("login") or "")
        if detected and detected != manual_login:
            # Reported, not reconciled: the typed value is what gets bound, and the
            # disagreement is what a support ticket needs to see afterwards.
            note = (note + "; " if note else "") + f"the Expert reports {detected} but {manual_login} was given"
        return dict(
            evidence,
            login=manual_login,
            broker=manual_broker or str(evidence.get("broker") or ""),
            source="manual",
            note=note,
        )

    if evidence.get("state") in ("ambiguous", "unknown"):
        raise AgentError(
            note or "this machine cannot tell which terminal to read",
            code="ACCOUNT_AMBIGUOUS",
            exit_code=EXIT_ACCOUNT_AMBIGUOUS,
        )

    login, broker, dropped = account_pair(
        str(evidence.get("login") or ""), str(evidence.get("broker") or "")
    )
    if dropped:
        # A snapshot naming an impossible login is not evidence of anything. Say so
        # and send nothing, rather than forwarding a value the server cannot store.
        note = (note + "; " if note else "") + f"{dropped}, so nothing was read from the terminal"
    return dict(
        evidence,
        login=login,
        broker=broker,
        source="snapshot" if login else "none",
        note=note,
    )


def confirm_account(evidence: dict[str, Any], args: argparse.Namespace) -> None:
    """§7.2 step 5, and only where a person is actually at the keyboard.

    The control centre asks this question in its own window and passes ``--yes``, and
    a piped activation has nobody to answer it - stopping either on a prompt no one can
    see would simply be a new way to fail an activation that was about to work. On a
    real console the account is the one value that must not be bound without the owner
    agreeing to it: the licence is enforced against it for the whole of its term.
    """
    if getattr(args, "yes", False) or not sys.stdin.isatty():
        return
    login = str(evidence.get("login") or "")
    if not login:
        return
    print(f"detected account={login} broker={evidence.get('broker') or '-'}")
    print("is this the account the licence will trade on? [y/N]")
    try:
        answer = sys.stdin.readline().strip().lower()
    except OSError:
        answer = ""
    # One fact per line, always. The prompt used to end without a newline, so the
    # refusal printed right after it ran onto the same line, and ``error=`` - which is
    # exactly what the control centre greps for - arrived glued to a question.
    # ``account_confirmed`` is printed because "the owner agreed to this account" is
    # the sentence a later binding dispute turns on, and §7.2 step 5 is the only place
    # anyone can say it.
    agreed = answer in ("y", "yes")
    print(f"account_confirmed={'yes' if agreed else 'no'}")
    log_line(f"ACCOUNT_CONFIRM={'yes' if agreed else 'no'} account={login}")
    if agreed:
        return
    raise AgentError(
        "activation stopped: the account shown is not the one this licence will trade on. "
        "Run it again with --login <number> --broker <name> for the correct terminal, or "
        "register that account on your MAPSIM account page first",
        code="ACCOUNT_DECLINED",
        exit_code=EXIT_REJECT,
    )


def max_snapshot_age(requested: int = 0) -> int:
    """The freshness ceiling in force for this call, in seconds.

    ``--max-age`` wins, then ``MAPSIM_SNAPSHOT_MAX_AGE``, then the default justified
    next to the constant. A value that is not a whole number is refused instead of
    being rounded, ignored, or quietly switching the check off - a technician who
    widens the window on purpose can do it, one who mistypes it finds out.
    """
    raw = str(requested if requested else os.environ.get(SNAPSHOT_AGE_ENV, "") or "").strip()
    if not raw:
        return SNAPSHOT_FRESH_SECONDS
    try:
        value = int(raw)
    except ValueError:
        raise AgentError(
            f"the snapshot freshness window must be a whole number of seconds, got {raw!r}",
            code="BAD_CONFIG",
            exit_code=EXIT_REJECT,
        ) from None
    if value < 0:
        raise AgentError("the snapshot freshness window cannot be negative", code="BAD_CONFIG", exit_code=EXIT_REJECT)
    return value


def snapshot_file(folder: Path) -> Path:
    return folder.joinpath(*MQL5_SUBDIR) / "snapshot.json"


def snapshot_account(document: dict[str, Any]) -> tuple[str, str, str]:
    """(login, broker, account_type) exactly as the Expert exported them.

    ``report.license.account_login_terminal`` is preferred over ``account.login``:
    both come from ``ACCOUNT_LOGIN``, but the report field is the value the
    licence panel of that same build showed, so a reader comparing the two finds a
    disagreement instead of inheriting one.
    """
    account = document.get("account") if isinstance(document.get("account"), dict) else {}
    report = document.get("report") if isinstance(document.get("report"), dict) else {}
    licence_obj = report.get("license") if isinstance(report.get("license"), dict) else {}
    login = str(licence_obj.get("account_login_terminal") or account.get("login") or "").strip()
    broker = " ".join(str(account.get("server") or "").split())
    kind = str(account.get("account_type") or account.get("type") or "").strip().lower()
    if kind not in ("demo", "real"):
        kind = ""
    return login, broker[:64], kind


def login_ok(text: str) -> bool:
    """Whether the server could ever store this as an account number.

    The same rule as ``accounts.LOGIN_PATTERN`` on the platform
    (``^[A-Za-z0-9][A-Za-z0-9._-]{1,31}$``), spelled without ``re``: this file is
    frozen into a binary on three platforms and every newly imported module is one
    more thing that has to survive the freeze. Detecting it here turns a typo into
    one line the menu can print, instead of a 422 from a server that was never
    going to accept the value.
    """
    body = (text or "").strip()
    if not 2 <= len(body) <= 32:
        return False
    if not (body[0].isascii() and body[0].isalnum()):
        return False
    return all(ch.isascii() and (ch.isalnum() or ch in "._-") for ch in body[1:])


def account_pair(login: str, broker: str) -> tuple[str, str, str]:
    """(login, broker, complaint) - the pair to send, and what had to be dropped.

    Validation belongs before the network call (§7.2 step 3). A malformed number
    is dropped rather than sent, because the server's own behaviour for one is to
    refuse to register it: better that the licence stay honestly unbound with a
    stated reason than that a typo in a serial field be answered as a server
    rejection the customer cannot interpret.
    """
    number = "".join((login or "").split())
    name = " ".join((broker or "").split())[:64]
    if number and not login_ok(number):
        return "", name, f"the account number {number[:34]!r} is not a valid MT5 login"
    return number, name, ""


def _same_folder(left: Path, right: Path) -> bool:
    try:
        return os.path.normcase(str(left.resolve())) == os.path.normcase(str(right.resolve()))
    except OSError:
        return os.path.normcase(str(left)) == os.path.normcase(str(right))


def _match_terminal(folders: list[Path], wanted: str) -> Path | None:
    """Which recorded folder the customer means by ``--terminal``.

    Three accepted spellings, one answer: the MQL5 folder itself, the folder above
    it (which is what File > Open Data Folder shows), or a fragment of the path -
    the terminal's hexadecimal id, say. Anything that matches more than one
    recorded folder is refused, because choosing between them is the defect this
    whole function replaces.
    """
    probe = Path(wanted).expanduser()
    for folder in folders:
        if _same_folder(folder, probe) or _same_folder(_mql5_from(probe) or probe, folder):
            return folder
    needle = os.path.normcase(wanted.rstrip("\\/"))
    if needle:
        hits = [folder for folder in folders if needle in os.path.normcase(str(folder))]
        if len(hits) == 1:
            return hits[0]
    return None


def account_evidence(
    directory: Path,
    *,
    bound_login: str = "",
    terminal: str = "",
    now: int | None = None,
    max_age: int = 0,
) -> dict[str, Any]:
    """The account this machine can prove, folder by folder, without guessing.

    B-123 was one line wide: ``_newest_snapshot(terminal_folders(directory))``
    returned whichever ``snapshot.json`` had the biggest mtime, machine-wide. On a
    customer with two terminals - the ordinary shape of someone who tests on a
    demo install while a real one runs - that answered "which account?" with
    "whichever file changed last", so a serial could be bound to a terminal it was
    never activated on, and an abandoned folder or a restored backup could outrank
    a live one. Four rules replace it (§7.1):

    * the folder named by ``--terminal`` is read alone and is never replaced by a
      different folder's answer;
    * folders that agree about the account are one answer, not an ambiguity -
      agreement is not guessing;
    * folders that disagree are resolved only by ``bound_login`` (the account the
      lease already carries) or by exactly one of them still reporting inside the
      freshness window; otherwise nothing is chosen and ``ambiguous`` is returned
      with the candidates, so the menu asks instead of the Agent deciding;
    * a file older than the ceiling is reported as ``stale``, never used as if it
      were current.

    The returned dict is what every layer prints: ``state``, the pair, the folder
    it came from, its age, the ceiling, and the candidate list.
    """
    moment = now_ts() if now is None else int(now)
    ceiling = max_snapshot_age(max_age)
    folders = terminal_folders(directory)
    empty = {
        "login": "",
        "broker": "",
        "account_type": "",
        "folder": "",
        "age": -1,
        "max_age": ceiling,
        "source": "none",
        "candidates": [],
        "unreadable": 0,
        "note": "",
    }

    scoped = folders
    if terminal.strip():
        match = _match_terminal(folders, terminal.strip())
        if match is None:
            # The customer named a terminal this machine was never told about.
            # Reading some other folder instead is exactly what §7.1 forbids, so
            # the answer is "not registered" plus the list that is.
            known = "; ".join(str(item) for item in folders) or "none recorded"
            return dict(empty, state="unknown", note=f"{terminal.strip()} is not a registered terminal (known: {known})")
        scoped = [match]

    candidates: list[dict[str, Any]] = []
    unreadable = 0
    for folder in scoped:
        path = snapshot_file(folder)
        document = read_json(path)
        if document is None:
            if path.exists():
                unreadable += 1
            continue
        login, broker, kind = snapshot_account(document)
        if not login:
            continue
        try:
            age = max(0, moment - int(path.stat().st_mtime))
        except OSError:
            age = 0
        candidates.append(
            {
                "folder": str(folder),
                "login": login,
                "broker": broker,
                "account_type": kind,
                "age": age,
                "fresh": age <= ceiling,
                "matches_bound": bool(bound_login.strip()) and login == bound_login.strip(),
            }
        )

    if not candidates:
        hint = "no snapshot yet" if not scoped else f"{len(scoped)} terminal(s) read, none naming an account"
        if unreadable:
            hint += f"; {unreadable} unreadable"
        return dict(empty, state="missing", candidates=[], unreadable=unreadable, note=hint)

    # A terminal that is not running cannot contradict anyone: only the folders
    # still reporting inside the window get a vote on whether this machine is
    # ambiguous. The weekend exception is documented at SNAPSHOT_FRESH_SECONDS.
    fresh = [item for item in candidates if item["fresh"]]
    pool = fresh or candidates
    distinct = {item["login"] for item in pool}
    note = ""

    if len(distinct) == 1:
        chosen = min(pool, key=lambda item: item["age"])
        if len(pool) > 1:
            note = "every reporting terminal names the same account"
    elif bound_login.strip():
        hits = [item for item in pool if item["matches_bound"]]
        if len(hits) != 1:
            detail = ", ".join(f"{item['folder']}={item['login']}" for item in candidates)
            return dict(
                empty,
                state="ambiguous",
                candidates=candidates,
                unreadable=unreadable,
                note=f"the terminals disagree and none is the account the lease carries ({detail})",
            )
        chosen = hits[0]
        note = "matched the account this licence is already registered for"
    else:
        detail = ", ".join(f"{item['folder']}={item['login']}" for item in candidates)
        return dict(
            empty,
            state="ambiguous",
            candidates=candidates,
            unreadable=unreadable,
            note=f"{len(distinct)} accounts are reported by {len(candidates)} terminal(s) ({detail}); "
            "pass --terminal or --login so the licence is bound to the one you mean",
        )

    if not fresh:
        note = (note + "; " if note else "") + f"the newest snapshot is {chosen['age']} s old, past the {ceiling} s window"

    return dict(
        empty,
        state="detected" if chosen["fresh"] else "stale",
        # ``source`` is the field the menu prints as the reason an activation is
        # trustworthy: a value read off the Expert, one typed by the customer, or none.
        source="snapshot",
        login=chosen["login"],
        broker=chosen["broker"],
        account_type=chosen["account_type"],
        folder=chosen["folder"],
        age=chosen["age"],
        candidates=candidates,
        unreadable=unreadable,
        note=note,
    )


def terminal_account(
    directory: Path,
    bound_login: str = "",
    *,
    terminal: str = "",
    now: int | None = None,
    max_age: int = 0,
) -> tuple[str, str, str]:
    """The trading account the Expert is running on, proven for one terminal.

    Architecture 5.1 binds a serial to a trading account, so activation has to
    report it. Before 24.0.31 nothing sent ``login``, the server signed
    ``"acct":null`` and the Expert therefore ran on any account; ``--login``
    stays available for a machine where MetaTrader has not run yet. The selection
    rules - and the reasons they refuse to guess - are in :func:`account_evidence`.
    """
    evidence = account_evidence(
        directory, bound_login=bound_login, terminal=terminal, now=now, max_age=max_age
    )
    return evidence["login"], evidence["broker"], evidence["account_type"]


def _note_argv_serial(args: argparse.Namespace) -> None:
    """Record the moment a licence was carried in the open, without quoting it.

    ``--serial`` stays because a technician in recovery has to be able to type it,
    and removing it would break the documented path. It is not private: every other
    account on this machine can read the argument vector of a running process, the
    operating systems keep it in their process logs, and a serial written into a log
    outlives the installation that used it. So the log says that it happened, which
    is the only way support can later decide the serial should be rotated.
    """
    # ``carried`` marks a serial this process read back out of the machine's own
    # storage (the §7.3 retry inside ``cmd_refresh``). Nothing was typed and nothing
    # entered an argument vector, so the warning would be a false confession.
    if getattr(args, "serial", "") and not getattr(args, "carried", False):
        log_line("SERIAL_VIA_ARGV=the licence was passed as an argument and is readable "
                 "on this machine; prefer piping it on standard input")


def cmd_activate(args: argparse.Namespace) -> int:
    directory = _secure_dir(state_dir())
    _note_argv_serial(args)
    serial = args.serial or (sys.stdin.readline().strip() if not sys.stdin.isatty() else "")
    if not serial_ok(serial):
        print("error=serial_invalid")
        print("hint=the serial looks like MAPSIM-XXXX-XXXX-XXXX-XXXX")
        return EXIT_SERIAL_INVALID
    record = device_record(directory)
    store = KeyStore(directory)
    key = store.get()
    api = Api(api_base(args), serial, str(record["device_id"]))

    # 2.4.0 (B-124): the serial is kept BEFORE the request. It used to be written only
    # on the success path, so the one situation the gate now creates deliberately - a
    # valid licence whose trading account is not registered yet - left this machine
    # holding nothing to retry with, and the customer had to read the serial out of his
    # purchase mail again. ``active=False`` because a licence the server has not
    # accepted must not silently take over a machine already trading under another one
    # (§7.5); the promotion happens once the lease is on disk.
    remember_licence(directory, serial, active=False)

    # The account this licence already carries, used only to tell two folders apart.
    # It is never the answer: a lease bound to a number this machine no longer reads
    # has to stay detectable as such, or a moved terminal re-signs itself forever
    # (B-129, which is why D-77 had to be rewritten).
    bound = str(((load_lease(directory) or {}).get("payload") or {}).get("acct") or "").strip()
    evidence = resolve_account(directory, args, bound_login=bound)
    print_evidence(evidence)
    confirm_account(evidence, args)

    payload = {
        "device_id": record["device_id"],
        "fingerprint": record.get("fingerprint", ""),
        "product": args.product,
        "mode": "live",
        "os": platform.system().lower(),
        "arch": platform.machine().lower(),
        "agent_version": AGENT_VERSION,
        # Exactly the fields docs/API_CONTRACT.md freezes. The evidence is printed for
        # the menu rather than posted: an unknown member is dropped by the request
        # model, so sending it would make the Agent look like it reported something
        # the server never received.
        "broker": str(evidence.get("broker") or "").strip(),
        "login": str(evidence.get("login") or "").strip(),
        "account_type": (getattr(args, "account_type", "") or str(evidence.get("account_type") or "")).strip(),
        "label": args.label or None,
    }
    with LeaseLock(directory):
        body = api.post("/v1/activate", payload)
    envelope = body.get("lease")
    if not isinstance(envelope, dict):
        raise AgentError("the server did not return a lease", code="NO_LEASE")
    stored = store_lease(directory, envelope, key)
    # The server said yes: this licence is now the one this machine answers for.
    remember_licence(directory, serial)
    remember(directory, last_seen=_as_int((envelope.get("payload") or {}).get("srv_time")))
    # The server just issued a lease, so any block it recorded earlier is lifted.
    clear_refusal(directory)
    ring = KeyRing(directory, fetch=api.public_keys)
    ring.refresh()
    written = distribute(directory, stored, key, str(record["device_id"]))
    verdict = evaluate(stored, ring=ring, key=key, device=str(record["device_id"]), product=args.product, last_seen=last_seen(directory))
    print_status(verdict)
    print_gate(body)
    print(f"terminals={len(written)}")
    log_line(
        f"ACTIVATE ok device={record['device_id']} exp={verdict.exp} terminals={len(written)} "
        f"account={verdict.lease_account or '-'} source={evidence.get('source', '')} "
        f"state={evidence.get('state', '')}"
    )
    return EXIT_OK


def refresh_due(payload: dict, verdict, *, force: bool, now: int | None = None) -> bool:
    """True when this run must talk to the server.

    ``force`` wins; a verdict that is not in force must be re-checked; an
    **unbound** lease (no ``acct``) always is, because the server signs the
    account onto the first report and nothing else ever binds it (D-70). The
    freshness skip exists to spare the server an hourly call inside a lease
    that is already valid, and applying it to an unbound lease postponed the
    binding to the last ``REFRESH_INTERVAL`` of the lease - a year, on the
    365-day serial measured here - so the Expert started on any account.
    """
    if force:
        return True
    if verdict.code not in ("ACTIVE", "GRACE"):
        return True
    if not str(payload.get("acct") or "").strip():
        return True
    return (verdict.exp - (now if now is not None else now_ts())) <= REFRESH_INTERVAL


class _ActivateArgs:
    """Re-shape a ``refresh`` namespace into what ``cmd_activate`` reads (§7.3).

    ``refresh`` has no ``--label`` and may not have been given the account flags the
    activation verb has, so every field is taken with a fallback: the retry has to
    behave like the customer running the activation again, not like a new decision made
    on his behalf. ``carried`` tells ``_note_argv_serial`` that the serial came out of
    this machine's own storage rather than from a command line.
    """

    def __init__(self, args: argparse.Namespace, serial: str) -> None:
        self.api = getattr(args, "api", None)
        self.serial = serial
        self.carried = True
        self.product = getattr(args, "product", "") or ""
        self.login = getattr(args, "login", "") or ""
        self.broker = getattr(args, "broker", "") or ""
        self.account_type = getattr(args, "account_type", "") or ""
        self.terminal = getattr(args, "terminal", "") or ""
        self.max_age = getattr(args, "max_age", 0) or 0
        self.yes = bool(getattr(args, "yes", False))
        self.label = None


def cmd_refresh(args: argparse.Namespace) -> int:
    directory = state_dir()
    _note_argv_serial(args)
    serial = args.serial or stored_serial(directory)
    if not serial:
        print("error=not_activated")
        print("hint=run: " + AGENT_NAME + " activate  (the serial is read from standard input)")
        return EXIT_SERIAL_INVALID
    record = device_record(directory)
    lease = load_lease(directory)
    if lease is None:
        # 2.4.0 (B-124, §7.3): a serial on the machine with no lease is not "not
        # activated" - it is an activation the server refused, which is precisely the
        # state the gate now produces on purpose. The serial is already here, the
        # account may exist on the portal by now, so the retry runs the activation
        # again instead of telling the customer to install the Agent from scratch.
        # Nothing is destroyed on the way: ``cmd_activate`` stores a lease only after
        # the server has signed one, so a second refusal leaves this machine exactly as
        # it was and the next scheduled run tries again.
        print("retry=activating with the serial this machine already holds")
        log_line("REFRESH no-lease retried activation with the stored serial")
        return cmd_activate(_ActivateArgs(args, serial))
    payload = lease.get("payload") or {}
    verdict = current_verdict(directory, args.product)
    if not refresh_due(payload, verdict, force=args.force):
        print_status(verdict)
        print("refreshed=no")
        return EXIT_OK

    store = KeyStore(directory)
    key = store.get()
    api = Api(api_base(args), serial, str(record["device_id"]))
    # 24.0.31: report the account on every refresh. The server signs `acct` into
    # the lease and refuses a refresh from a different account, so this is the
    # half that keeps the binding true after the first activation.
    # 2.4.0 (B-123): the account is read for THIS licence's terminal, and the account
    # the lease carries is passed in only to tell two recorded folders apart. Before
    # this, one refresh could report whichever machine wrote a snapshot last - which on
    # a demo-plus-real box meant a bound licence being told its own account was the
    # wrong one, and the answer arriving as exit 16 (B-125).
    bound = str(payload.get("acct") or "").strip()
    evidence = resolve_account(directory, args, bound_login=bound)
    print_evidence(evidence)
    if not evidence.get("login") and not bound:
        # The server can only bind what it is told. Say why it was told nothing
        # instead of leaving a licence unbound when the menu reports it as fine.
        log_line("REFRESH no-account snapshot has no terminal login; the server cannot bind this machine")
    body = api.post(
        "/v1/refresh",
        {
            "device_id": record["device_id"],
            "lease_id": str(payload.get("lease_id") or ""),
            "fingerprint": record.get("fingerprint", ""),
            "login": str(evidence.get("login") or ""),
            "broker": str(evidence.get("broker") or ""),
            "account_type": (getattr(args, "account_type", "") or str(evidence.get("account_type") or "")).strip(),
        },
    )
    envelope = body.get("lease")
    if not isinstance(envelope, dict):
        raise AgentError("the server did not return a lease", code="NO_LEASE")
    with LeaseLock(directory):
        stored = store_lease(directory, envelope, key)
        remember(directory, last_seen=_as_int((envelope.get("payload") or {}).get("srv_time")))
        clear_refusal(directory)
    ring = KeyRing(directory, fetch=api.public_keys)
    ring.refresh()
    written = distribute(directory, stored, key, str(record["device_id"]))
    new_verdict = evaluate(stored, ring=ring, key=key, device=str(record["device_id"]), product=args.product, last_seen=last_seen(directory))
    print_status(new_verdict)
    print_gate(body)
    print(f"terminals={len(written)}")
    print("refreshed=yes")
    log_line(
        f"REFRESH {new_verdict.code} exp={new_verdict.exp} terminals={len(written)} "
        f"account={new_verdict.lease_account or '-'} state={evidence.get('state', '')}"
    )
    return EXIT_OK


def cmd_verify(args: argparse.Namespace) -> int:
    directory = state_dir()
    verdict = current_verdict(directory, args.product)
    evidence = read_evidence(directory, verdict, args)
    if args.json:
        print(
            json.dumps(
                {
                    "status": verdict.code,
                    "code": verdict.code,
                    "product": verdict.payload.get("prod", ""),
                    "expiry": verdict.valid_until,
                    "days_left": verdict.days_left,
                    "license_expiry": verdict.lic_exp,
                    "lease_expiry": verdict.exp,
                    "lease_days": verdict.lease_days,
                    "entries": verdict.entries,
                    "management": verdict.management,
                    "entitlements": verdict.entitlements,
                    # Two account facts, kept apart on purpose: what the licence is
                    # registered for, and what this machine can prove right now. A
                    # reader that collapses them cannot tell "register your account"
                    # from "you picked the wrong terminal", and those are different
                    # screens of the portal (§6.5).
                    "lease_account": verdict.lease_account,
                    "account": str(evidence.get("login") or ""),
                    "account_state": str(evidence.get("state") or ""),
                    "gate_signed": verdict.gate_signed,
                    "warning": verdict.note,
                },
                sort_keys=True,
            )
        )
    else:
        print_status(verdict)
    log_line(f"VERIFY {verdict.code} entries={int(verdict.entries)}")
    return EXIT_OK if verdict.code in ("ACTIVE", "GRACE") else EXIT_DENIED


def cmd_status(args: argparse.Namespace) -> int:
    directory = state_dir()
    verdict = current_verdict(directory, args.product)
    # The menu parses key=value; `user` is the licence hint, never the serial.
    print(f"user={verdict.key_hint or '-'}")
    print_status(verdict)
    # Whether the Expert can see the licence at all is the number of folders the
    # lease is copied into, and it is not part of the signed payload, so the menu
    # had no field to read and reported "not registered" even after a good link.
    print(f"terminals={len(terminal_folders(directory))}")
    print(f"device={device_id(directory) if (directory / DEVICE_NAME).exists() else '-'}")
    # 2.4.0 (§7.1, §7.2): what this machine can PROVE, beside the ``lease_account``
    # line ``print_status`` has already written. The menu reads both and prints one
    # sentence per disagreement, which is only possible while the two stay separate
    # fields.
    print_evidence(read_evidence(directory, verdict, args))
    refusal = refusal_record(directory)
    if str(refusal.get("code") or "") in ACCOUNT_CODES:
        # The server's own answer outlives this process, so an operator who opens the
        # control centre tomorrow still sees why the last activation was refused.
        print(f"refusal={refusal.get('code')}")
        print(f"refusal_at={_as_int(refusal.get('at'))}")
        print(f"refusal_message={str(refusal.get('message') or '')[:200]}")
    # How many licences this machine holds (§7.5). A count and nothing else: an
    # operator about to remove the installation has to know a second licence is in
    # there, and a serial is never printed.
    held = licence_records(directory)
    if not held and str((read_json(directory / DEVICE_NAME) or {}).get("serial") or ""):
        held = [{"token": "legacy"}]
    print(f"licences={len(held)}")
    return EXIT_OK


# =====================================================================
# the dashboard login, derived from the same lease
# =====================================================================
def _newest_snapshot(folders: list[Path]) -> dict[str, Any]:
    """The freshest snapshot.json among the recorded terminals, or {}."""
    best: tuple[float, Path] | None = None
    for folder in folders:
        candidate = folder.joinpath(*MQL5_SUBDIR) / "snapshot.json"
        try:
            stamp = candidate.stat().st_mtime
        except OSError:
            continue
        if best is None or stamp > best[0]:
            best = (stamp, candidate)
    if best is None:
        return {}
    return read_json(best[1]) or {}


def _server_offset(snapshot: dict[str, Any]) -> int:
    """Seconds the broker clock runs ahead of this machine (0 when unknown).

    The dashboard compares its licence expiry with broker time, so an expiry
    formatted in local time would be wrong by the broker offset.
    """
    stamp = "%Y.%m.%d %H:%M:%S"
    try:
        server = time.strptime(str(snapshot.get("server_time") or ""), stamp)
        local = time.strptime(str(snapshot.get("local_time") or ""), stamp)
    except ValueError:
        return 0
    return int(time.mktime(server) - time.mktime(local))


def _dashboard_token(verdict: Verdict, directory: Path, snapshot: dict[str, Any]) -> tuple[str, str]:
    """(token, source): the one string the dashboard checks against the Expert.

    The dashboard splits its licence text on "-", so a serial or a key with
    dashes cannot be used verbatim; stripping them keeps one memorable value.
    When the Expert already exports its own licence user, that exact text is
    used instead: the dashboard cross-checks it with the Expert and would
    refuse any other spelling.
    """
    report = snapshot.get("report") if isinstance(snapshot.get("report"), dict) else {}
    licence_obj = report.get("license") if isinstance(report.get("license"), dict) else {}
    expert_user = str(licence_obj.get("license_user") or "").strip()
    if expert_user and "-" not in expert_user:
        return expert_user, "expert"
    source = verdict.key_hint or stored_serial(directory)
    return "".join(ch for ch in str(source) if ch.isalnum()).upper(), "key"


def cmd_dashboard_login(args: argparse.Namespace) -> int:
    """Print the dashboard login derived from the active lease.

    Nothing is written here: the control center encrypts these fields into the
    dashboard's own files with the tool its platform already has.
    """
    directory = state_dir()
    verdict = current_verdict(directory)
    if verdict.code not in ("ACTIVE", "GRACE"):
        print("status=NOT_ACTIVE")
        print(f"code={verdict.code}")
        print("message=activate the serial first")
        return EXIT_DENIED
    if verdict.entitlements and DASHBOARD_TAG not in verdict.entitlements:
        print("status=NO_DASHBOARD")
        print(f"code={verdict.code}")
        print("message=this licence does not include the dashboard")
        return EXIT_DENIED

    # 2.4.0 (B-123): the account comes from the same per-terminal evidence the licence
    # was bound with, not from whichever snapshot this machine wrote last. A dashboard
    # login naming account X while the Expert on the terminal the customer is sitting
    # at reports Y used to be one click away, and the control centre then compared the
    # two and called the licence broken.
    evidence = account_evidence(directory, bound_login=verdict.lease_account)
    if evidence.get("state") in ("ambiguous", "unknown"):
        # Refusing here is not a lost convenience: the dashboard cross-checks this
        # value against the Expert, so a guessed account produces a worse failure than
        # no account at all.
        print("status=NO_ACCOUNT")
        print(f"account_state={evidence.get('state', '')}")
        print(f"account_note={evidence.get('note', '')}")
        print("message=run: " + AGENT_NAME + " account-evidence --terminal <folder> and repeat with the terminal you mean")
        return EXIT_DENIED
    folder = str(evidence.get("folder") or "")
    snapshot = (read_json(snapshot_file(Path(folder))) or {}) if folder else {}
    if not snapshot:
        # A recorded folder that has since been removed still should not cost the
        # customer his dashboard: the Expert's own licence user, read from anywhere on
        # the machine, is preferred when the choice is unambiguous. The account itself
        # is never taken from here.
        snapshot = _newest_snapshot(terminal_folders(directory))
    report = snapshot.get("report") if isinstance(snapshot.get("report"), dict) else {}
    licence_obj = report.get("license") if isinstance(report.get("license"), dict) else {}
    account_obj = snapshot.get("account") if isinstance(snapshot.get("account"), dict) else {}
    account = str(evidence.get("login") or licence_obj.get("account_login_terminal") or account_obj.get("login") or "").strip()
    if not account:
        print("status=NO_ACCOUNT")
        print("message=start MetaTrader with the Expert on a chart once, then repeat")
        print(f"account_state={evidence.get('state', '')}")
        print(f"account_note={evidence.get('note', '')}")
        return EXIT_DENIED

    token, source = _dashboard_token(verdict, directory, snapshot)
    if not token or (source == "key" and len(token) < 6):
        print("status=NO_KEY")
        print("message=the lease carries no licence key")
        return EXIT_DENIED

    # In GRACE the dashboard keeps working to the end of grace, like the EA.
    moment = verdict.valid_until if verdict.code == "ACTIVE" else max(verdict.valid_until, verdict.grace_until)
    expiry = time.strftime("%Y.%m.%d %H:%M", time.localtime(moment + _server_offset(snapshot)))
    print("status=OK")
    print(f"code={verdict.code}")
    print(f"user={token}")
    print(f"password={token}")
    print(f"source={source}")
    print(f"account={account}")
    print(f"expiry={expiry}")
    print(f"expires_at={moment}")
    print(f"product={verdict.payload.get('prod', '')}")
    log_line(f"DASHBOARD-LOGIN {verdict.code} account={account}")
    return EXIT_OK


def cmd_link_terminal(args: argparse.Namespace) -> int:
    """Record the MQL5 folder(s) so the lease reaches the EA (5.4 / 10.2).

    Without an entry here ``distribute`` has nowhere to copy and the EA only
    ever sees ``NO_LEASE``, which looks like a broken licence but is a missing
    path. When a lease already exists it is delivered immediately, so the
    customer never has to think about the order of these two steps.

    2.3.1: ``--path`` accepts what the customer can actually copy out of the
    terminal - the MQL5 folder, the MetaTrader 5 folder above it, a MetaQuotes
    data folder, a Wine prefix, or the Windows form ``C:\\...`` - and a value
    that is not an MQL5 tree is refused with the reason, instead of being
    recorded and then failing silently inside MetaTrader.
    """
    directory = _secure_dir(state_dir())
    requested: list[Path] = []
    note = ""
    if args.path:
        folder, note = resolve_terminal(args.path)
        requested.append(folder)
    if not requested:
        requested = discover_terminals()
    if not requested:
        print("terminals=0")
        print("hint=open MetaTrader 5, use File > Open Data Folder, and pass that folder's MQL5 with --path")
        return EXIT_REJECT
    known = record_terminals(directory, requested)
    for item in requested:
        print(f"terminal={item}")
    if note:
        print(f"mapped={note}")
    print(f"terminals={len(known)}")
    stored = load_lease(directory)
    key = KeyStore(directory).load()
    if stored is not None and key is not None:
        device = device_id(directory)
        written = distribute(directory, stored, key, device)
        print(f"delivered={len(written)}")
        log_line(f"LINK terminals={len(known)} delivered={len(written)}")
    else:
        print("delivered=0")
        log_line(f"LINK terminals={len(known)} no lease yet")
    return EXIT_OK


def cmd_terminals(args: argparse.Namespace) -> int:
    """List the MQL5 folders found on this machine and the ones recorded.

    The menu asks one question - which folder is your MetaTrader 5 - and this is
    the list it offers, so the customer picks one instead of typing a path he
    would have to look up first.
    """
    directory = _secure_dir(state_dir())
    found = discover_terminals()
    recorded = terminal_folders(directory)
    seen = {str(item) for item in found}
    for item in found:
        print(f"candidate={item}")
    for item in recorded:
        if str(item) not in seen:
            print(f"recorded={item}")
    print(f"terminals={len(found)}")
    print(f"known={len(recorded)}")
    return EXIT_OK


def cmd_uninstall(args: argparse.Namespace) -> int:
    directory = state_dir()
    remove_terminal_copies(directory)
    device_file = directory / DEVICE_NAME
    record = read_json(device_file) or {}
    # 2.4.0 (§7.5): a machine can now hold more than one licence, so a removal has to
    # destroy every sealed copy and not only the one printed in ``serial``. Deleting
    # device.json would leave the others in the Keychain or the Secret Service -
    # named, readable by this user, and still on the machine after every trace of the
    # installation had gone.
    tokens = forget_licences(directory)
    if tokens:
        store = SecretStore(directory)
        for token in tokens:
            store.forget(token)
    for name in (LEASE_NAME, KEYRING_NAME, KEYRING_STAMP, LOG_NAME, LOCK_NAME):
        path = directory / name
        try:
            if path.exists():
                path.unlink()
        except OSError:
            pass
    KeyStore(directory).clear()
    # device_id is the machine's stable installation identity, not a credential: the
    # server bound this licence to it (issuance._bind_device matches device_id, never
    # the fingerprint) and it is designed never to change with hardware (8.2). Wiping
    # it here was the defect that made "remove the licence, then activate again on the
    # SAME computer" fail: the menu minted a fresh random id, the server read a new
    # machine and answered DEVICE_MISMATCH - "belongs to another machine". Keeping the
    # id and clearing only the licence material above makes that cycle reversible,
    # exactly as the menu promises. A machine that was never activated has no id to
    # keep, so nothing is written and the old clean-machine behaviour still holds.
    if record.get("device_id"):
        kept = {
            "device_id": record["device_id"],
            "created_at": record.get("created_at", now_ts()),
            "seat": record.get("seat", 1),
        }
        if record.get("fingerprint"):
            kept["fingerprint"] = record["fingerprint"]
            kept["fingerprint_at"] = record.get("fingerprint_at", now_ts())
        write_atomic(device_file, json.dumps(kept, sort_keys=True, indent=2).encode("utf-8"))
        _harden(device_file)
    elif device_file.exists():
        try:
            device_file.unlink()
        except OSError:
            pass
    print("status=UNINSTALLED")
    return EXIT_OK


def cmd_account_evidence(args: argparse.Namespace) -> int:
    """What this machine can prove about the trading account, without the network.

    The control centre has to answer one question before it binds a licence - which
    account is this terminal running on - and this is the only place that answer is
    computed. It prints the same fields ``activate`` and ``refresh`` decide on, so the
    menu can show the detection, take the confirmation, and offer manual entry without
    running an activation just to find out what the machine saw (§7.2 steps 1-6).

    Nothing is sent anywhere and nothing is written: a technician can run it on a
    customer's machine mid-incident without changing the licence.
    """
    directory = _secure_dir(state_dir())
    verdict = current_verdict(directory)
    evidence = account_evidence(
        directory,
        bound_login=verdict.lease_account,
        terminal=args.terminal or "",
        max_age=args.max_age or 0,
    )
    print_evidence(evidence)
    print(f"lease_account={verdict.lease_account or '-'}")
    print(f"lease_broker={verdict.lease_broker or '-'}")
    print(f"bound={'yes' if verdict.lease_account else 'no'}")
    print(f"gate_signed={'-' if verdict.gate_signed is None else verdict.gate_signed}")
    refusal = refusal_record(directory)
    if str(refusal.get("code") or "") in ACCOUNT_CODES:
        print(f"refusal={refusal.get('code')}")
    print(f"terminals={len(terminal_folders(directory))}")
    print(f"status={'OK' if evidence.get('login') else 'NO_ACCOUNT'}")
    if str(evidence.get("state") or "") in ("ambiguous", "unknown"):
        # The caller asked a question this machine cannot answer, and that is a
        # distinct outcome from "no account yet" - the first needs --terminal, the
        # second needs the portal.
        return EXIT_ACCOUNT_AMBIGUOUS
    return EXIT_OK


def cmd_device_info(args: argparse.Namespace) -> int:
    directory = _secure_dir(state_dir())
    record = device_record(directory)
    print(f"dev={record.get('fingerprint', '')}")
    print(f"device_id={record['device_id']}")
    print(f"os={platform.system().lower()}")
    print(f"arch={platform.machine().lower()}")
    print(f"dongle={_dongle_state()}")
    print(f"agent={AGENT_VERSION}")
    return EXIT_OK


def _dongle_state() -> str:
    """The Arduino dongle is a presence signal, never an identity (8.5)."""
    if _is_windows():
        return "unknown"
    try:
        for port in Path("/dev").glob("ttyACM*"):
            return "present"
    except OSError:
        pass
    return "unknown"


# =====================================================================
# CLI
# =====================================================================
def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog=AGENT_NAME, description="MAPSIM licence agent")
    parser.add_argument("--api", default=None, help=f"licence server base URL (default {DEFAULT_API})")
    parser.add_argument("--version", action="version", version=f"{AGENT_NAME} {AGENT_VERSION}")
    sub = parser.add_subparsers(dest="command", required=True)

    def account_flags(command: argparse.ArgumentParser) -> None:
        """``--terminal`` and ``--max-age`` wherever an account is read from a snapshot.

        One helper instead of four copies, because these two flags are the caller's only
        control over a decision the Agent refuses to make for itself: they have to mean
        the same thing in every verb that asks the question.
        """
        command.add_argument("--terminal", default="", help="MQL5 folder to read the account from; needed when this machine runs two")
        command.add_argument(
            "--max-age",
            dest="max_age",
            type=int,
            default=0,
            help=f"accept a snapshot up to N seconds old (default {SNAPSHOT_FRESH_SECONDS})",
        )

    activate = sub.add_parser("activate", help="first activation, writes lease.json")
    activate.add_argument("--serial", default="", help="licence serial; read from stdin when omitted")
    # "" is the normal value: the serial decides the product (D-68), and one
    # control center serves both products without ever guessing which was bought.
    activate.add_argument("--product", default="", choices=("", "assist", "full"))
    activate.add_argument("--broker", default="")
    activate.add_argument("--login", default="")
    activate.add_argument("--account-type", dest="account_type", default="", choices=("", "demo", "real"))
    activate.add_argument("--label", default=None)
    account_flags(activate)
    # 2.4.0 (§7.2 step 5): skip the console confirmation. The control centre asks the
    # same question in its own window and passes this; a script has nobody to answer.
    activate.add_argument("--yes", action="store_true", help="do not ask to confirm the detected account")
    activate.set_defaults(handler=cmd_activate)

    refresh = sub.add_parser("refresh", help="new lease, redistribute")
    refresh.add_argument("--force", action="store_true")
    refresh.add_argument("--serial", default="")
    # An assertion, not a default: empty means "whatever the lease says".
    refresh.add_argument("--product", default="", choices=("", "assist", "full"))
    # 2.4.0 (§7.3): a refresh with no lease retries the activation, and the retry has to
    # be able to carry the account the customer just registered on the portal.
    refresh.add_argument("--broker", default="")
    refresh.add_argument("--login", default="")
    refresh.add_argument("--account-type", dest="account_type", default="", choices=("", "demo", "real"))
    refresh.add_argument("--yes", action="store_true", help="do not ask to confirm the detected account")
    account_flags(refresh)
    refresh.set_defaults(handler=cmd_refresh)

    verify = sub.add_parser("verify", help="local verification only")
    verify.add_argument("--json", action="store_true")
    verify.add_argument("--product", default="", choices=("", "assist", "full"))
    account_flags(verify)
    verify.set_defaults(handler=cmd_verify)

    status = sub.add_parser("status", help="key=value block for the menu")
    status.add_argument("--product", default="", choices=("", "assist", "full"))
    account_flags(status)
    status.set_defaults(handler=cmd_status)

    uninstall = sub.add_parser("uninstall", help="remove local state")
    uninstall.set_defaults(handler=cmd_uninstall)

    info = sub.add_parser("device-info", help="dev, os, arch, dongle")
    info.set_defaults(handler=cmd_device_info)

    link = sub.add_parser("link-terminal", help="record the MQL5 folder(s) the lease must reach")
    link.add_argument("--path", default="", help="MQL5 folder; auto-discovered when omitted")
    link.set_defaults(handler=cmd_link_terminal)

    found = sub.add_parser("terminals", help="list the MQL5 folders found and recorded")
    found.set_defaults(handler=cmd_terminals)

    dash = sub.add_parser("dashboard-login", help="the dashboard login derived from the lease")
    dash.set_defaults(handler=cmd_dashboard_login)

    evidence = sub.add_parser(
        "account-evidence", help="the trading account this machine can prove, offline"
    )
    account_flags(evidence)
    evidence.set_defaults(handler=cmd_account_evidence)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.handler(args))
    except AgentError as exc:
        print(f"error={exc.code or 'error'}")
        print(f"message={exc}")
        log_line(f"ERROR {exc.code} {exc}")
        if exc.code in LOCK_CODES or exc.code in ACCOUNT_CODES:
            # The account answers are remembered so the menu can still name the
            # required step after this process is gone. Only LOCK_CODES reach
            # ``locked_verdict``, so remembering one never downgrades a lease the
            # server actually signed.
            try:
                remember_refusal(state_dir(), exc.code, str(exc))
            except OSError:
                pass
        return exc.exit_code
    except KeyboardInterrupt:
        return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
