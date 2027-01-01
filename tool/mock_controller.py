"""Fake Home Assistant controller for testing the Quinteca app without a real one.

Run:   python tool/mock_controller.py
Then in the app (Android emulator) use the address  http://10.0.2.2:8123
and sign in with the test account below.

It answers the parts of Home Assistant the app uses (login API, tokens, the
Quint check, phone registration) and serves a stand-in Quint panel with the same
"Sign out" and "Close" behaviour as the real one. Any real Home Assistant page
is drawn bright red with "HOME ASSISTANT" on it, so a leak is easy to spot.

Test alerts: while the app is linked, send one to the phone with
    curl -X POST "http://127.0.0.1:8123/mock/push?title=Doorbell&message=Someone+is+at+the+door"
(the same websocket push channel Home Assistant uses for notify.mobile_app_*).
"""
import base64
import hashlib
import struct
import threading
import json
import secrets
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

# Test account for this fake controller only.
TEST_USERNAME = "demo"
TEST_PASSWORD = "quinteca-demo"

PORT = 8123
flows = {}
codes = set()
refresh_tokens = set()
push_sockets = []  # (handler, webhook_id, subscription id) of connected phones
push_lock = threading.Lock()

PANEL_HTML = r"""<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="theme-color" content="#0b1220"><title>Mock HA</title>
<style>html,body{margin:0;height:100%;background:#fff;font-family:sans-serif}</style></head>
<body><home-assistant></home-assistant>
<script>
// like quint-go.js: the old address forwards to the new one
if (location.pathname === "/quint") history.replaceState(null, "", "/intellect");
const ROOT = location.pathname;
function haPage(title) {
  return `<div style="position:fixed;inset:0;background:#d32f2f;color:#fff;display:flex;align-items:center;justify-content:center;font:700 28px sans-serif;text-align:center">HOME ASSISTANT<br>${title}</div>`;
}
class QuintPanel extends HTMLElement {
  connectedCallback() {
    const s = this.attachShadow({mode: "open"});
    setTimeout(() => {
      s.innerHTML = `<style>
        :host{display:block;min-height:100vh;background:linear-gradient(160deg,#0b1220,#111c33);color:#e7ecf7;font-family:sans-serif}
        .w{padding:22px} h1{margin:6px 0 2px;font-size:26px} .sub{color:#8b97b5;font-size:14px}
        .g{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:22px}
        .c{background:#18233d;border-radius:18px;padding:16px;min-height:70px} .c b{display:block;margin-top:8px}
        button{margin:18px 8px 0 0;padding:12px 16px;border-radius:12px;border:0;background:#2bb3a3;color:#04201c;font-weight:700}
      </style><div class="w"><div class="sub">Good evening</div><h1>Quint Home (mock)</h1>
      <div class="sub">4 lights on · 21.5°C · Alarm off</div>
      <div class="g"><div class="c">💡<b>Lighting</b></div><div class="c">🌡️<b>Climate</b></div>
      <div class="c">📹<b>Cameras</b></div><div class="c">🔒<b>Security</b></div></div>
      <button id="close">Close</button><button id="out">Sign out</button></div>`;
      s.getElementById("close").onclick = () => { location.href = "/"; };
      s.getElementById("out").onclick = async () => {
        try { await fetch("/auth/revoke", {method: "POST", body: "token=x"}); } catch (e) {}
        localStorage.removeItem("hassTokens");
        location.href = "/";
      };
    }, 400);
  }
}
customElements.define("quint-panel", QuintPanel);
class HaMain extends HTMLElement {
  connectedCallback() {
    const s = this.attachShadow({mode: "open"});
    const side = `<ha-sidebar style="position:fixed;left:0;top:0;bottom:0;width:70px;background:#03a9f4;color:#fff;writing-mode:vertical-rl;font:700 16px sans-serif;padding:10px">HA SIDEBAR</ha-sidebar>`;
    if (ROOT === "/intellect" || ROOT.startsWith("/intellect/")) s.innerHTML = side + `<div><quint-panel></quint-panel></div>`;
    else s.innerHTML = side + haPage("Overview " + ROOT);
  }
}
customElements.define("home-assistant-main", HaMain);
const tokens = localStorage.getItem("hassTokens");
if (!tokens) {
  // Real Home Assistant sends you to its own login page.
  location.href = "/auth/authorize?client_id=" + encodeURIComponent(location.origin + "/");
} else {
  setTimeout(() => {
    const ha = document.querySelector("home-assistant");
    ha.attachShadow({mode: "open"}).innerHTML = "<home-assistant-main></home-assistant-main>";
  }, 300);
}
</script></body></html>"""

AUTH_HTML = """<!doctype html><html><body style="margin:0;background:#d32f2f;color:#fff;
font:700 28px sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;text-align:center">
HOME ASSISTANT<br>LOGIN PAGE</body></html>"""


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else (body if isinstance(body, str) else json.dumps(body)).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n).decode() if n else ""

    def _authed(self):
        return (self.headers.get("Authorization") or "").startswith("Bearer at-")

    # ---- minimal websocket (Home Assistant's /api/websocket push channel) ----
    def _ws_send(self, obj):
        data = json.dumps(obj).encode()
        head = bytes([0x81])
        if len(data) < 126:
            head += bytes([len(data)])
        elif len(data) < 65536:
            head += bytes([126]) + struct.pack(">H", len(data))
        else:
            head += bytes([127]) + struct.pack(">Q", len(data))
        with push_lock:
            self.wfile.write(head + data)
            self.wfile.flush()

    def _ws_recv(self):
        while True:
            b1, b2 = self.rfile.read(2)
            op, n = b1 & 0x0F, b2 & 0x7F
            if n == 126:
                n = struct.unpack(">H", self.rfile.read(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", self.rfile.read(8))[0]
            mask = self.rfile.read(4) if b2 & 0x80 else b"\0\0\0\0"
            data = bytes(c ^ mask[i % 4] for i, c in enumerate(self.rfile.read(n)))
            if op == 0x8:
                return None
            if op == 0x9:  # ping -> pong
                continue
            if op in (0x1, 0x2):
                return json.loads(data.decode())

    def _websocket(self):
        key = self.headers.get("Sec-WebSocket-Key", "")
        accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept)
        self.end_headers()
        self.close_connection = True
        entry = None
        try:
            self._ws_send({"type": "auth_required", "ha_version": "mock"})
            while True:
                msg = self._ws_recv()
                if msg is None:
                    break
                if msg.get("type") == "auth":
                    ok = str(msg.get("access_token", "")).startswith("at-")
                    self._ws_send({"type": "auth_ok" if ok else "auth_invalid", "ha_version": "mock"})
                    if not ok:
                        break
                elif msg.get("type") == "mobile_app/push_notification_channel":
                    with push_lock:
                        for old in [e for e in push_sockets if e[1] == msg.get("webhook_id")]:
                            push_sockets.remove(old)  # like HA: the newest listener wins
                        entry = (self, msg.get("webhook_id"), msg.get("id"))
                        push_sockets.append(entry)
                    self._ws_send({"id": msg.get("id"), "type": "result", "success": True, "result": None})
                    print("push channel open for", msg.get("webhook_id"))
                elif "id" in msg:
                    self._ws_send({"id": msg["id"], "type": "result", "success": True, "result": None})
        except Exception as e:  # noqa: BLE001
            print("websocket closed:", e)
        finally:
            with push_lock:
                if entry in push_sockets:
                    push_sockets.remove(entry)

    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/api/websocket" and self.headers.get("Upgrade", "").lower() == "websocket":
            return self._websocket()
        if path == "/manifest.json":
            return self._send(200, {"name": "Home Assistant", "short_name": "Home Assistant"})
        if path == "/api/":
            return self._send(200 if self._authed() else 401, {"message": "API running."})
        if path == "/auth/providers":
            return self._send(200, {"providers": [{"name": "Home Assistant Local", "id": None, "type": "homeassistant"}]})
        if path == "/api/quint/version":
            return self._send(200 if self._authed() else 401, {"running": "1.139.0", "disk": "1.139.0", "pending": False})
        if path == "/api/quint/config":
            return self._send(200 if self._authed() else 401, {})
        if path.startswith("/auth/"):
            return self._send(200, AUTH_HTML, "text/html")
        if path.startswith("/api/"):
            return self._send(404, {"message": "Not found"})
        return self._send(200, PANEL_HTML, "text/html")

    def do_POST(self):
        path = urlparse(self.path).path
        raw = self._body()
        if path == "/mock/push":
            q = {k: v[0] for k, v in parse_qs(urlparse(self.path).query).items()}
            event = {"title": q.get("title", "Quint test"), "message": q.get("message", "This is how Quint alerts arrive"),
                     "data": {"tag": "test", "url": "/intellect", "channel": q.get("channel", "Quint alerts")}}
            sent = 0
            with push_lock:
                targets = list(push_sockets)
            for handler, _wid, sub in targets:
                try:
                    handler._ws_send({"id": sub, "type": "event", "event": event})
                    sent += 1
                except Exception:  # noqa: BLE001
                    pass
            return self._send(200, {"sent": sent})
        if path == "/auth/login_flow":
            fid = secrets.token_hex(8)
            flows[fid] = True
            return self._send(200, {
                "type": "form", "flow_id": fid, "step_id": "init", "errors": {},
                "data_schema": [{"name": "username", "type": "string"}, {"name": "password", "type": "string"}],
            })
        if path.startswith("/auth/login_flow/"):
            fid = path.rsplit("/", 1)[1]
            if fid not in flows:
                return self._send(404, {"message": "Invalid flow specified"})
            body = json.loads(raw or "{}")
            if body.get("username") == TEST_USERNAME and body.get("password") == TEST_PASSWORD:
                flows.pop(fid, None)
                code = secrets.token_hex(8)
                codes.add(code)
                return self._send(200, {"type": "create_entry", "flow_id": fid, "result": code})
            return self._send(200, {
                "type": "form", "flow_id": fid, "step_id": "init", "errors": {"base": "invalid_auth"},
                "data_schema": [{"name": "username", "type": "string"}, {"name": "password", "type": "string"}],
            })
        if path == "/auth/token":
            form = {k: v[0] for k, v in parse_qs(raw).items()}
            if form.get("grant_type") == "authorization_code" and form.get("code") in codes:
                codes.discard(form["code"])
                rt = "rt-" + secrets.token_hex(8)
                refresh_tokens.add(rt)
                return self._send(200, {"access_token": "at-" + secrets.token_hex(8), "token_type": "Bearer",
                                        "expires_in": 1800, "refresh_token": rt})
            if form.get("grant_type") == "refresh_token" and form.get("refresh_token") in refresh_tokens:
                return self._send(200, {"access_token": "at-" + secrets.token_hex(8), "token_type": "Bearer", "expires_in": 1800})
            return self._send(400, {"error": "invalid_grant"})
        if path == "/auth/revoke":
            return self._send(200, {})
        if path == "/api/mobile_app/registrations":
            return self._send(201 if self._authed() else 401, {"webhook_id": "mock-" + secrets.token_hex(6)})
        if path.startswith("/api/webhook/"):
            return self._send(200, {})
        return self._send(404, {"message": "Not found"})

    def log_message(self, fmt, *args):
        print(self.command, self.path, "->", args[1] if len(args) > 1 else "")


if __name__ == "__main__":
    print(f"Mock controller on http://0.0.0.0:{PORT}  (emulator: http://10.0.2.2:{PORT})")
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
