#!/usr/bin/env python3
"""Serve two synthetic PDFs to Safari on a disposable CI simulator."""

from http.server import BaseHTTPRequestHandler
import os
from pathlib import Path
from socketserver import TCPServer
import sys


MAX_PDF_BYTES = 1024 * 1024
DOWNLOAD_PAGE = b"""<!doctype html><html lang="en">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Synthetic CV downloads</title>
<h1>Synthetic CV downloads</h1>
<p><a href="/CV-A.pdf" download="CV-A.pdf">Get CV-A PDF</a></p>
<p><a href="/CV-B.pdf" download="CV-B.pdf">Get CV-B PDF</a></p>
</html>"""


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit("usage: serve-safari-fixtures.py PORT_FILE CV_A_SOURCE CV_B_SOURCE")
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("GITHUB_ACTIONS=true is required")

    port_file = Path(sys.argv[1])
    fixtures = {}
    for name, source in zip(("CV-A.pdf", "CV-B.pdf"), sys.argv[2:]):
        with open(source, "rb") as file:
            data = file.read(MAX_PDF_BYTES + 1)
        if not data or len(data) > MAX_PDF_BYTES:
            raise SystemExit(f"invalid synthetic PDF size: {name}")
        fixtures["/" + name] = (name, data)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: object) -> None:
            pass

        def serve_fixture(self, body: bool) -> None:
            if self.path == "/":
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(DOWNLOAD_PAGE)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                if body:
                    self.wfile.write(DOWNLOAD_PAGE)
                return
            fixture = fixtures.get(self.path)
            if fixture is None:
                self.send_response(404)
                self.send_header("Content-Length", "0")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                return
            name, data = fixture
            print(f"{self.command} {name}", flush=True)
            self.send_response(200)
            self.send_header("Content-Type", "application/pdf")
            self.send_header("Content-Disposition", f'attachment; filename="{name}"')
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            if body:
                try:
                    self.wfile.write(data)
                except (BrokenPipeError, ConnectionResetError):
                    pass

        def do_GET(self) -> None:
            self.serve_fixture(body=True)

        def do_HEAD(self) -> None:
            self.serve_fixture(body=False)

    with TCPServer(("127.0.0.1", 0), Handler) as server:
        staged = port_file.with_name(f".{port_file.name}.{os.getpid()}.tmp")
        try:
            with open(staged, "w", encoding="ascii") as file:
                file.write(f"{server.server_address[1]}\n")
                file.flush()
                os.fsync(file.fileno())
            os.replace(staged, port_file)
        finally:
            staged.unlink(missing_ok=True)
        print(f"Fixture server ready on {server.server_address}.", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
