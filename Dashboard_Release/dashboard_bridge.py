#!/usr/bin/env python3
"""Loopback bridge in front of the Mapsim dashboard.

Why this exists
---------------
The dashboard binary protects itself with the licence username/password pair the
Mapsim_BOT menu writes to ``~/.mapsim/dashboard.auth``. It is a good check - the
binary verifies the pair and the licence on every request and refuses to run
without an active licence - but it is an HTTP Basic check, so the browser asks
the customer for that long pair at every start.

This bridge listens on 127.0.0.1 only, adds the saved pair to each request it
forwards and hands the answer back untouched. The dashboard still performs its
own check; nothing here decides whether a request is allowed. The pair the
bridge adds is exactly the pair the customer would otherwise type, so the
protection level does not change - the typing does.

Only loopback is ever bound, so no other machine can reach the bridge.

Live updates
------------
The page subscribes to ``/stream`` (server-sent events) and only falls back to
polling when that stream errors. A bridge that buffered the answer would leave
the browser waiting on a response that never ends - measured: 0 bytes relayed
and a timeout after 6s, while the same request straight to the dashboard
streamed at once - and the page then shows no data at all. So a
``text/event-stream`` answer is passed through chunk by chunk, flushed as it
arrives; every other answer stays a single buffered reply.
"""

from __future__ import annotations

import argparse
import base64
import http.client
import os
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HOP_BY_HOP = {
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
}
DEFAULT_AUTH = Path.home() / ".mapsim" / "dashboard.auth"
TIMEOUT_SECONDS = 30


class Credentials:
    """The saved dashboard pair, re-read when the file changes."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.stamp = None
        self.header = ""

    def current(self) -> str:
        try:
            info = self.path.stat()
            stamp = (info.st_mtime_ns, info.st_size)
        except OSError:
            self.stamp = None
            self.header = ""
            return ""
        if stamp == self.stamp:
            return self.header
        try:
            lines = self.path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            lines = []
        user = lines[0].strip() if len(lines) >= 1 else ""
        password = lines[1].strip() if len(lines) >= 2 else ""
        self.stamp = stamp
        if not user or not password:
            self.header = ""
            return ""
        token = base64.b64encode(f"{user}:{password}".encode("utf-8")).decode("ascii")
        self.header = "Basic " + token
        return self.header


class Bridge(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "MapsimBridge/1.1"
    sys_version = ""

    upstream_host = "127.0.0.1"
    upstream_port = 8766
    credentials: Credentials

    def log_message(self, fmt: str, *args) -> None:  # keep the window quiet
        if os.environ.get("MAPSIM_BRIDGE_VERBOSE"):
            sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def _reply_text(self, status: int, message: str) -> None:
        payload = message.encode("utf-8", "replace")
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        try:
            self.wfile.write(payload)
        except OSError:
            pass

    def _body(self) -> bytes:
        length = self.headers.get("Content-Length")
        if not length:
            return b""
        try:
            size = int(length)
        except ValueError:
            return b""
        return self.rfile.read(size) if size > 0 else b""

    def _forward(self) -> None:
        body = self._body()
        auth = self.credentials.current()
        if not auth:
            self._reply_text(
                503,
                "the dashboard login file is missing or empty; run Mapsim_BOT menu -> 2 to create it\n",
            )
            return

        headers = {}
        for name, value in self.headers.items():
            if name.lower() in HOP_BY_HOP or name.lower() in ("host", "authorization"):
                continue
            headers[name] = value
        headers["Host"] = f"{self.upstream_host}:{self.upstream_port}"
        headers["Authorization"] = auth
        if body:
            headers["Content-Length"] = str(len(body))

        connection = http.client.HTTPConnection(
            self.upstream_host, self.upstream_port, timeout=TIMEOUT_SECONDS
        )
        try:
            connection.request(self.command, self.path, body=body or None, headers=headers)
            response = connection.getresponse()
        except OSError as exc:
            connection.close()
            self._reply_text(502, f"the dashboard did not answer: {exc}\n")
            return

        content_type = (response.getheader("Content-Type") or "").lower()
        if content_type.startswith("text/event-stream") and self.command != "HEAD":
            try:
                self._relay_stream(response, connection)
            except (OSError, ValueError) as exc:
                self.close_connection = True
                if os.environ.get("MAPSIM_BRIDGE_VERBOSE"):
                    sys.stderr.write(f"bridge: stream ended: {exc}\n")
            finally:
                connection.close()
            return

        try:
            payload = response.read()
        except OSError as exc:
            connection.close()
            self._reply_text(502, f"the dashboard did not answer: {exc}\n")
            return
        finally:
            connection.close()

        # One request per connection: the dashboard answers with a mix of
        # Content-Length and chunked bodies, and reusing the client socket after
        # a body we had to re-frame is how the second request used to hang.
        self.close_connection = True
        self.send_response(response.status, response.reason)
        for name, value in response.getheaders():
            lowered = name.lower()
            # Content-Length is recomputed below: copying the upstream one and
            # adding a second gives the browser two of them and it drops the
            # answer (measured: /api/snapshot came back as connection reset).
            if lowered in HOP_BY_HOP or lowered in ("content-length", "server", "date"):
                continue
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Connection", "close")
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(payload)
            except OSError:
                pass

    def _relay_stream(self, response, connection) -> None:
        """Pass a server-sent event stream through as it arrives.

        No Content-Length and no buffering: the browser must see each frame the
        moment the dashboard writes it, otherwise the page sits on a request that
        never completes and shows nothing.
        """
        self.close_connection = True
        self.send_response(response.status, response.reason)
        for name, value in response.getheaders():
            lowered = name.lower()
            if lowered in HOP_BY_HOP or lowered in (
                "content-length",
                "server",
                "date",
                "connection",
            ):
                continue
            self.send_header(name, value)
        self.send_header("Cache-Control", "no-cache, no-store")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.flush()

        while True:
            chunk = response.read1(65536)
            if not chunk:
                break
            self.wfile.write(chunk)
            self.wfile.flush()

    def _dispatch(self) -> None:
        try:
            self._forward()
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        except Exception as exc:  # never kill the listener over one request
            sys.stderr.write(f"bridge: {self.command} {self.path} failed: {exc}\n")
            self.close_connection = True

    def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler naming
        self._dispatch()

    def do_HEAD(self) -> None:  # noqa: N802
        self._dispatch()

    def do_POST(self) -> None:  # noqa: N802
        self._dispatch()

    def do_PUT(self) -> None:  # noqa: N802
        self._dispatch()

    def do_DELETE(self) -> None:  # noqa: N802
        self._dispatch()

    def do_OPTIONS(self) -> None:  # noqa: N802
        self._dispatch()


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Loopback bridge for the Mapsim dashboard.")
    parser.add_argument("--port", type=int, default=8765, help="port the browser opens")
    parser.add_argument("--upstream-port", type=int, default=8766, help="port the dashboard listens on")
    parser.add_argument("--upstream-host", default="127.0.0.1")
    parser.add_argument("--auth-file", default=str(DEFAULT_AUTH))
    parser.add_argument("--pid-file", default="", help="write the process id here")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    if args.pid_file:
        try:
            Path(args.pid_file).write_text(str(os.getpid()), encoding="ascii")
        except OSError:
            pass

    Bridge.upstream_host = args.upstream_host
    Bridge.upstream_port = args.upstream_port
    Bridge.credentials = Credentials(Path(os.path.expanduser(args.auth_file)))

    server = ThreadingHTTPServer(("127.0.0.1", args.port), Bridge)
    server.daemon_threads = True
    sys.stdout.write(f"bridge on 127.0.0.1:{args.port} -> {args.upstream_host}:{args.upstream_port}\n")
    sys.stdout.flush()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())