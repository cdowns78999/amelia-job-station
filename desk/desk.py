# Miles Desk (Chad, 2026-11-30). Local only: 127.0.0.1:8231. Lists incoming searches, APPROVE / DENY,
# and on APPROVE runs the listener once right away. No polling loop: it calls the relay only when the
# page opens, when REFRESH is pressed, or once a minute while a search is approved or running.
# The relay key is read from %LOCALAPPDATA%\AmeliaRelay\relay-key.txt and never sent to the page.
import json, os, re, subprocess, time, urllib.request, urllib.error
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 8231  # own port (2026-11-30): 8201-8210 belong to /preview
HERE = os.path.dirname(os.path.abspath(__file__))
LISTENER = os.path.normpath(os.path.join(HERE, "..", "relay", "listener.ps1"))
RUNS = os.path.join(os.environ.get("LOCALAPPDATA", ""), "AmeliaRelay", "runs")
KEYFILE = os.path.join(os.environ.get("LOCALAPPDATA", ""), "AmeliaRelay", "relay-key.txt")
RUN = {"proc": None}
# Relay host switch (2026-12-10): relay-base.txt next to the key holds the host (for example the Vercel address).
# AJS_HOST is the default when relay-base.txt is absent. LIVE = Netlify.
# AT CUTOVER: set to "https://amelia-job-hunt-vercel.vercel.app" (or just write that into relay-base.txt).
AJS_HOST = "https://amelia-job-hunt.netlify.app"
def base():
    f = os.path.join(os.path.dirname(KEYFILE), "relay-base.txt")
    try:
        h = open(f, encoding="utf-8").read().strip().rstrip("/")
        if re.match(r"^https://[a-z0-9.-]+$", h): return h + "/api/relay"
    except Exception: pass
    return AJS_HOST + "/api/relay"

VERCEL_BASE = "https://amelia-job-hunt-vercel.vercel.app/api/relay"  # preview twin of the cloud app (2026-12-11)
SKILL = os.path.join(os.path.expanduser("~"), ".claude", "skills", "amelia-job-hunt", "SKILL.md")

LIMIT_FILE = os.path.join(os.path.dirname(KEYFILE), "limit-warn.json")
LIMIT_HDR = re.compile(r"DEPLOYMENT_DISABLED|DEPLOYMENT_PAUSED|FUNCTION_THROTTLED|RESOURCE_PAUSED|DEPLOYMENT_BLOCKED|USAGE", re.I)

def limit_get():
    try:
        with open(LIMIT_FILE, encoding="utf-8") as f: return json.load(f)
    except Exception: return None

def limit_trip(source, status, host):
    # Hosting limit warning (2026-12-11): notify only, pinned until Miles clears it. Never switches hosting.
    if limit_get(): return
    try:
        with open(LIMIT_FILE, "w", encoding="utf-8") as f:
            json.dump({"at": time.strftime("%Y-%m-%dT%H:%M:%S"), "source": source, "status": status, "host": host}, f)
    except Exception: pass

def limit_clear():
    try: os.remove(LIMIT_FILE)
    except Exception: pass

def relay(body, url=None):
    with open(KEYFILE, encoding="utf-8") as f:
        key = f.read().strip()
    target = url or base()
    req = urllib.request.Request(target, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", "X-Relay-Key": key})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        h = e.headers.get("x-ajs-limit") or ""
        v = e.headers.get("x-vercel-error") or e.headers.get("x-vercel-mitigated") or ""
        host = target.split("/api/")[0].replace("https://", "")
        if "netlify" not in host:  # Netlify is the old host: only Vercel or Upstash trips the card
            if h: limit_trip(h, e.code, host)
            elif e.code == 402 or (e.code in (429, 503) and LIMIT_HDR.search(v)): limit_trip("vercel", e.code, host)
        try: return json.loads(e.read())
        except Exception: return {"ok": False, "error": "relay said %s" % e.code}

def checks():
    # Pre-written checks (Chad, 2026-11-30): each one is PASS or FAIL with a short note; the page shows the percent.
    import shutil
    out = []
    def add(name, ok, note): out.append({"name": name, "ok": bool(ok), "note": note})
    add("Desk engine", True, "running on 127.0.0.1:%d" % PORT)
    add("Relay key file", os.path.exists(KEYFILE), KEYFILE if os.path.exists(KEYFILE) else "missing")
    add("Listener script", os.path.exists(LISTENER), LISTENER)
    add("Claude Code", shutil.which("claude"), "found" if shutil.which("claude") else "not on PATH")
    ch = [p for p in (r"C:\Program Files\Google\Chrome\Application\chrome.exe", os.path.expandvars(r"%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe")) if os.path.exists(p)]
    add("Chrome", ch, "found" if ch else "not found")
    j = relay({"op": "pc-board"}) if os.path.exists(KEYFILE) else {"ok": False, "error": "no key"}
    add("Relay accepts the key", j.get("ok"), "board loaded" if j.get("ok") else j.get("error", "failed"))
    t = relay({"op": "test-status", "email": "check@example.com"})
    add("Relay answers test-status", t.get("ok"), base().split("/api/")[0] if t.get("ok") else t.get("error", "failed"))
    # Cloud app and skill links (2026-12-11): the Desk reports which cloud it talks to, proves the Vercel twin answers with the same key, and finds the skill.
    live = base().split("/api/")[0].replace("https://", "")
    add("Cloud app in use", True, live + (" (Netlify)" if "netlify" in live else " (Vercel)"))
    try:
        v = relay({"op": "pc-board"}, VERCEL_BASE) if os.path.exists(KEYFILE) else {"ok": False, "error": "no key"}
    except Exception as e:
        v = {"ok": False, "error": str(e)[:60]}
    add("Vercel preview answers the key", v.get("ok"), "amelia-job-hunt-vercel.vercel.app" if v.get("ok") else v.get("error", "failed"))
    add("Amelia skill found", os.path.exists(SKILL), "/amelia-job-hunt" if os.path.exists(SKILL) else SKILL)
    return out

def preflight():
    # BEFORE gate (2026-12-10): every check must pass before an email approval starts Claude in Chrome.
    out = checks()
    return out, [c for c in out if not c["ok"]]

FIELDS = ["title", "employer", "city", "miles", "pay", "clearance", "why", "url", "category", "site"]
def txt_path(jid):
    if not jid.isalnum(): return None
    p = os.path.join(RUNS, jid, "job-search-relay-%s.txt" % jid)
    return p if os.path.exists(p) else None
def read_clusters(jid):
    # The txt cluster is the source: each job is a block of "field: value" lines, one blank line apart.
    p = txt_path(jid)
    if not p: return None, []
    raw = open(p, encoding="utf-8-sig").read().replace("\r\n", "\n")
    head, _, body = raw.partition("\n")
    jobs = []
    for block in [b for b in re.split(r"\n\s*\n", body.strip()) if b.strip()]:
        job = {}
        for line in block.splitlines():
            k, sep, v = line.partition(":")
            if sep and k.strip().lower() in FIELDS: job[k.strip().lower()] = v.strip()
        if job.get("title"): job["_block"] = block.strip(); jobs.append(job)
    return head, jobs

def busy():
    # The listener writes listener.busy while it works and deletes it when done (windows stay open for reading).
    f = os.path.join(os.path.dirname(KEYFILE), "listener.busy")
    import time
    return os.path.exists(f) and time.time() - os.path.getmtime(f) < 50 * 60

def run_listener(tests=False):
    if busy(): return "already running"
    # Its own window so Chad can watch the search. -Once: take the approved job, run it, stop.
    # -TestsOnly (2026-12-10): skip searches, add the approved test email in the Google console, stop.
    RUN["proc"] = subprocess.Popen(["powershell", "-NoExit", "-ExecutionPolicy", "Bypass", "-File", LISTENER, "-Once", "-Hold"] + (["-TestsOnly"] if tests else []),
                                   cwd=os.path.dirname(LISTENER), creationflags=subprocess.CREATE_NEW_CONSOLE)
    return "started"

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def ok_origin(self):
        # Only this desk page may call the API: right host and the custom header (other sites cannot send it).
        return self.headers.get("Host") in ("127.0.0.1:%d" % PORT, "localhost:%d" % PORT) and self.headers.get("X-Desk") == "1"
    def send(self, code, body, ctype="application/json"):
        b = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Cache-Control", "no-store")
        self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        if self.path == "/api/health":
            b = b'{"app":"miles-desk","ok":true}'
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b); return
        if self.path in ("/", "/desk.html"):
            with open(os.path.join(HERE, "desk.html"), "rb") as f:
                return self.send(200, f.read(), "text/html; charset=utf-8")
        self.send(404, {"ok": False})
    def do_POST(self):
        if not self.ok_origin(): return self.send(403, {"ok": False, "error": "not allowed"})
        n = int(self.headers.get("Content-Length") or 0)
        try: d = json.loads(self.rfile.read(min(n, 4096)) or b"{}")
        except Exception: d = {}
        if self.path == "/api/board":
            j = relay({"op": "pc-board"})
            j["listener"] = "running" if busy() else "idle"
            return self.send(200, j)
        if self.path == "/api/limit":
            return self.send(200, {"ok": True, "warn": limit_get()})
        if self.path == "/api/limit-clear":
            limit_clear(); return self.send(200, {"ok": True})
        if self.path == "/api/limit-test":  # preview only, nothing saved
            return self.send(200, {"ok": True, "warn": {"at": time.strftime("%Y-%m-%dT%H:%M:%S"), "source": "vercel", "status": 402, "host": "test", "test": True}})
        if self.path == "/api/checks":
            c = checks(); n = sum(1 for x in c if x["ok"])
            return self.send(200, {"ok": True, "checks": c, "percent": round(100 * n / len(c))})
        if self.path == "/api/results":
            head, jobs = read_clusters(str(d.get("id", ""))[:40])
            return self.send(200, {"ok": head is not None, "jobs": [{k: v for k, v in j.items() if k != "_block"} for j in jobs], "error": "" if head else "No results file yet."})
        if self.path == "/api/send":
            jid = str(d.get("id", ""))[:40]; head, jobs = read_clusters(jid)
            if head is None: return self.send(200, {"ok": False, "error": "No results file yet."})
            keep = d.get("keep"); keep = set(int(i) for i in keep) if isinstance(keep, list) else set(range(len(jobs)))
            picked = [j["_block"] for i, j in enumerate(jobs) if i in keep]
            if not picked: return self.send(200, {"ok": False, "error": "Pick at least one job to send down."})
            txt = "JOB SEARCH - %d verified live results\n\n" % len(picked) + "\n\n".join(picked) + "\n"
            return self.send(200, relay({"op": "done", "id": jid, "txt": txt}))
        if self.path == "/api/preflight":
            out, bad = preflight()
            return self.send(200, {"ok": not bad, "checks": out})
        if self.path == "/api/tests":
            return self.send(200, relay({"op": "pc-tests"}))
        if self.path == "/api/test-decide":
            email = str(d.get("email", ""))[:100].strip().lower()
            if not re.match(r"^[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,180}\.[a-z]{2,24}$", email): return self.send(400, {"ok": False, "error": "bad email"})
            if d.get("approve") is True:
                if busy(): return self.send(200, {"ok": False, "error": "a run is already going", "failed": []})
                out, bad = preflight()
                if bad: return self.send(200, {"ok": False, "error": "preflight failed", "failed": [c["name"] + ": " + c["note"] for c in bad]})
            j = relay({"op": "pc-test-decide", "email": email, "approve": d.get("approve") is True})
            if j.get("ok") and d.get("approve") is True: j["listener"] = run_listener(tests=True)
            return self.send(200, j)
        if self.path == "/api/decide":
            jid = str(d.get("id", ""))[:40]
            j = relay({"op": "pc-decide", "id": jid, "approve": d.get("approve") is True})
            if j.get("ok") and d.get("approve") is True: j["listener"] = run_listener()
            return self.send(200, j)
        self.send(404, {"ok": False})

def auto_approve():
    # Chad 2026-11-30: "I always approve". Every minute, approve any waiting search and start the listener
    # when an approved one is in line and nothing is running. SEND DOWN stays a manual, ticked-only step.
    import time
    while True:
        try:
            jobs = relay({"op": "pc-board"}).get("jobs") or []
            for x in jobs:
                if x.get("status") == "waiting":
                    relay({"op": "pc-decide", "id": x.get("id"), "approve": True}); x["status"] = "queued"
            if any(x.get("status") == "queued" for x in jobs) and not busy(): run_listener()
        except Exception: pass
        time.sleep(60)

if __name__ == "__main__":
    import threading
    # 2026-12-11: auto-approve is OFF unless AMELIA_AUTO_APPROVE=1 (searches run only after Chad presses GO).
    if os.environ.get("AMELIA_AUTO_APPROVE") == "1":
        threading.Thread(target=auto_approve, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
