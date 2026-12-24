#!/usr/bin/env python3
"""TEST ONLY: answers Lambda MicroVM hooks, and RUNS ANY COMMAND SENT TO /exec AS ROOT and serves any file under /file.
Its only protection is the MicroVM endpoint's auth token. Do not put it in an image that anyone else can reach."""
import http.server, json, os, subprocess, time
READY = os.environ.get("READY_FILE", "")
HOOKLOG = "/var/log/hooks.log"
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def reply(self, code, body, kind="application/json"):
        self.send_response(code); self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        self.handle_any(b"")
    def do_POST(self):
        self.handle_any(self.rfile.read(int(self.headers.get("Content-Length") or 0)))
    def handle_any(self, body):
        if self.path.startswith("/aws/lambda-microvms/runtime/v1/"):
            hook = self.path.rsplit("/", 1)[1]
            if hook == "ready" and os.path.exists("/failed"): os._exit(1)  # setup failed: end the build now
            ok = hook != "ready" or not READY or os.path.exists(READY)
            if hook != "ready" or ok:
                with open(HOOKLOG, "a") as f: f.write(f"{time.time():.3f} {hook}\n")
            return self.reply(200 if ok else 503, b"{}")
        if self.path == "/ping":
            return self.reply(200, json.dumps({"t": time.time()}).encode())
        if self.path.startswith("/file"):
            try: data = open(self.path[5:], "rb").read()
            except OSError: return self.reply(404, b"{}")
            return self.reply(200, data, "application/octet-stream")
        if self.path == "/exec":
            t = time.time()
            r = subprocess.run(["/bin/bash", "-c", body.decode()], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
            return self.reply(200, json.dumps({"rc": r.returncode, "out": r.stdout.decode(errors="replace"), "s": round(time.time() - t, 3)}).encode())
        self.reply(404, b"{}")
http.server.ThreadingHTTPServer(("0.0.0.0", 8080), H).serve_forever()
