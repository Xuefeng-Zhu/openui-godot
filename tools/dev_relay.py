"""Dev-only loopback relay: forwards http://127.0.0.1:8787/v1/* to an upstream
OpenAI-compatible endpoint using the host's proxy/CA settings (requests honours
HTTPS_PROXY), streaming the response through. Lets Godot (whose HTTPClient has no
proxy authentication) reach a provider from a sandboxed VM. Not part of the addon."""
import os, sys, http.server, requests

UPSTREAM = os.environ.get("RELAY_UPSTREAM", "https://api.tokenfactory.nebius.com")
PORT = int(os.environ.get("RELAY_PORT", "8787"))

class Relay(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def _forward(self, method):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        hdrs = {k: v for k, v in self.headers.items() if k.lower() in ("content-type", "authorization", "accept")}
        r = requests.request(method, UPSTREAM + self.path, data=body or None, headers=hdrs, stream=True, timeout=120)
        self.send_response(r.status_code)
        self.send_header("Content-Type", r.headers.get("Content-Type", "application/json"))
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        for chunk in r.iter_content(chunk_size=None):
            if chunk:
                self.wfile.write(b"%x\r\n%s\r\n" % (len(chunk), chunk)); self.wfile.flush()
        self.wfile.write(b"0\r\n\r\n"); self.wfile.flush()
    def do_GET(self): self._forward("GET")
    def do_POST(self): self._forward("POST")
    def log_message(self, *a): sys.stderr.write("relay: " + (a[0] % a[1:]) + "\n")

if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Relay).serve_forever()
