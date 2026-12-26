#!/usr/bin/env bash
# deploy-core.sh against a fake Dockhand: the job result decides, and a prune never overlaps a redeploy. Run: bash tests/core.sh
set -euo pipefail
SRC="$(cd "$(dirname "$0")/../src/bin" && pwd)"
T="$(mktemp -d)"; trap 'kill "$srv" 2>/dev/null || true; rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/run"; printf '#!/bin/sh\necho ok\n' > "$T/bin/skopeo"; chmod +x "$T/bin/skopeo"
cat > "$T/dockhand.py" <<'PY'
import json, sys, http.server
T = sys.argv[1]; polls = {}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, body, code=200):
        self.send_response(code); self.end_headers(); self.wfile.write(json.dumps(body).encode())
    def note(self, what): open(T + "/calls", "a").write(what + "\n")
    def handle_any(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        mode = open(T + "/mode").read().strip()
        if "/compose" in self.path: polls.clear(); self.note("deploy"); return self.out({"jobId": "d"})
        if "/prune/" in self.path: self.note("prune"); return self.out({"jobId": "p"})
        if "/api/containers" in self.path: return self.out([{"name": "stk-web-1", "state": "running"}])   # the old one
        if "/api/jobs/d" in self.path:
            if mode == "gone": return self.out({"error": "Job not found"}, 404)
            polls["d"] = polls.get("d", 0) + 1
            if polls["d"] < 2: return self.out({"status": "running", "result": None})
            self.note("deployed")
            return self.out({"status": "done", "result": {"success": False, "error": "Image x Pulling\nlease does not exist"} if mode == "fail" else {"success": True}})
        if "/api/jobs/p" in self.path: return self.out({"status": "done", "result": {"success": True}})
        self.out({})
    do_GET = do_POST = do_PUT = do_DELETE = handle_any
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
open(T + "/port", "w").write(str(s.server_port)); s.serve_forever()
PY
echo ok > "$T/mode"; python3 "$T/dockhand.py" "$T" & srv=$!
for _ in $(seq 50); do [ -s "$T/port" ] && break; sleep 0.1; done
cp "$SRC/deploy-core.sh" "$T/run/deploy.sh"
printf 'services:\n  web:\n    image: ${API_IMAGE:-x}\n' > "$T/run/compose.yaml"
cat > "$T/run/.env" <<EOF
GH_REPO=me/app
APP=app
CS_REGISTRY=127.0.0.1:1
REG_USER=u
REG_PASS=p
GH_USER=u
GHCR_PAT=p
DOCKHAND_URL=http://127.0.0.1:$(cat "$T/port")
DOCKHAND_ENV_ID=1
DOCKHAND_STACK=stk
DOCKHAND_USER=u
DOCKHAND_PASS=p
HOST_PRUNE=1
CLEANUP=0
EOF
run() { echo "$1" > "$T/mode"; : > "$T/calls"
  out="$(cd "$T/run" && HOME="$T" SKIP_MIRROR=1 PATH="$T/bin:$PATH" bash deploy.sh sha-1234567 2>&1)" && rc=0 || rc=$?
  calls="$(paste -sd' ' "$T/calls")"; }
ok()  { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc, calls=$calls)"; echo "$out"; exit 1; fi; }

run fail
ok "a failed job fails the deploy even though the old container is running" '[ $rc != 0 ]'
ok "Dockhand's own error is shown on one line" 'grep -q "^!! Dockhand: .*lease does not exist" <<<"$out"'
ok "nothing is pruned after a failure" '[ "$calls" = "deploy deployed" ]'
run ok
ok "a finished job succeeds, and the prune comes after it" '[ $rc = 0 ] && [ "$calls" = "deploy deployed prune" ]'
( exec 7>"$T/.ls-deploy-prune.lock"; flock -s 7; sleep 20 ) & other=$!; sleep 0.3
run ok
pkill -P "$other" 2>/dev/null || true; kill "$other" 2>/dev/null || true
ok "another service deploying: the deploy still works but doesn't prune" '[ $rc = 0 ] && [ "$calls" = "deploy deployed" ]'
run gone
ok "unreadable job: falls back to the container check without pruning" '[ $rc = 0 ] && [ "$calls" = "deploy" ]'
echo "all passed"
