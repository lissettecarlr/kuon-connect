"""Exercise the patched AnyConnect client against disposable loopback HTTPS servers."""
import http.server
import pathlib
import ssl
import subprocess
import sys
import tempfile
import threading

LOGIN = b'''<?xml version="1.0"?>
<config-auth client="vpn" type="auth-request" aggregate-auth-version="2">
<auth id="main"><message>Test login</message><form method="post" action="{action}">
<input type="text" name="username" label="Username:"/>
<input type="password" name="password" label="Password:"/>
</form></auth></config-auth>'''
SUCCESS = b'''<?xml version="1.0"?>
<config-auth client="vpn" type="complete" aggregate-auth-version="2">
<session-id>test</session-id><session-token>test-only-cookie</session-token>
<auth id="success"/><config/></config-auth>'''
PASSWORD = b"synthetic-password"


def run(client, cert, key):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def reply(self, body, code=200, location=None):
            self.send_response(code)
            if location:
                self.send_header("Location", location)
            self.send_header("Content-Type", "text/xml")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self):
            body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            self.server.requests.append((self.path, body))
            if self.server.sink:
                self.reply(SUCCESS)
            elif self.path == "/":
                self.reply(LOGIN.replace(b"{action}", self.server.action.encode()))
            elif self.path == "/auth":
                self.reply(b"", 302, self.server.redirect)
            elif self.path == "/finish":
                self.reply(SUCCESS)
            else:
                self.reply(b"", 404)

        do_GET = do_POST

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    servers = []
    for sink in (False, True):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        server.sink, server.requests = sink, []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        servers.append(server)
    main, sink = servers
    base = f"https://127.0.0.1:{main.server_port}"
    other = f"https://127.0.0.1:{sink.server_port}/finish"
    try:
        for name, action, redirect, expected in [
            ("same-origin relative", "/auth", "/finish", True),
            ("same-origin absolute", "/auth", base + "/finish", True),
            ("cross-port POST", "/auth", other, False),
            ("cross-host POST", "/auth", f"https://localhost:{main.server_port}/finish", False),
            ("cross-origin form", other, "/finish", False),
            ("scheme-relative form", "//localhost/finish", "/finish", False),
        ]:
            main.action, main.redirect = action, redirect
            main.requests.clear()
            sink.requests.clear()
            result = subprocess.run(
                [client, "--protocol=anyconnect", "--non-inter", "--passwd-on-stdin",
                 "--user=demo", "--no-system-trust", f"--cafile={cert}", "--cookieonly", base],
                input=PASSWORD + b"\n", stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                timeout=20,
            )
            completed = any(path == "/finish" for path, _ in main.requests)
            if expected:
                assert result.returncode == 0 and completed, (name, result.stderr.decode(errors="replace"))
                assert any(path == "/auth" and PASSWORD in body for path, body in main.requests), name
            else:
                assert result.returncode != 0 and not completed and not sink.requests, (
                    name, result.stderr.decode(errors="replace"))
            print(name, "passed")
    finally:
        for server in servers:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    executable = str(pathlib.Path(sys.argv[1]).resolve())
    with tempfile.TemporaryDirectory() as tmp:
        cert = str(pathlib.Path(tmp) / "cert.pem")
        key = str(pathlib.Path(tmp) / "key.pem")
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                        "-days", "2", "-subj", "/CN=localhost",
                        "-addext", "subjectAltName=IP:127.0.0.1,DNS:localhost",
                        "-keyout", key, "-out", cert], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        run(executable, cert, key)
