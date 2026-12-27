"""Opens the game's WebSocket through Caddy and sees that it is left open.

hold_socket.py DOMAIN CA_FILE TOKEN SECONDS
"""

import base64
import os
import socket
import ssl
import sys
import time

domain, ca, token, seconds = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])

raw = socket.create_connection(("127.0.0.1", 443), timeout=10)
tls = ssl.create_default_context(cafile=ca).wrap_socket(raw, server_hostname=domain)
tls.sendall(
    (
        f"GET /ws HTTP/1.1\r\nHost: {domain}\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
        f"Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\n"
        f"Authorization: Bearer {token}\r\n\r\n"
    ).encode()
)

received = b""
while b'"hello"' not in received:
    part = tls.recv(4096)
    if not part:
        sys.exit(f"closed before the first frame: {received[:300]!r}")
    received += part
if not received.startswith(b"HTTP/1.1 101"):
    sys.exit(f"no upgrade: {received[:300]!r}")

# Nothing is sent from here on: a proxy with a limit on silence would hang up.
end = time.monotonic() + seconds
while (left := end - time.monotonic()) > 0:
    tls.settimeout(left)
    try:
        part = tls.recv(4096)
    except TimeoutError:
        break
    # An empty read is the end of the stream, 0x88 a close frame.
    if not part or part[0] == 0x88:
        sys.exit(f"closed {end - time.monotonic():.0f} seconds early")
print(f"open for {seconds:.0f} seconds")
