#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd -P)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP" <<'PY' &
import http.server, json, os, sys

tmp = sys.argv[1]
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({"value": "oidc-test-jwt"}).encode())
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(n).decode())
        with open(os.path.join(tmp, "last_post.json"), "w", encoding="utf-8") as f:
            json.dump({"path": self.path, "body": body}, f)
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        if self.path == "/v1/plan":
            self.wfile.write(json.dumps({"planDigest": "sha256:abc", "selectedUnits": ["pkg/a"], "unknownFrontier": [], "commands": ["echo selected-ok"]}).encode())
        elif self.path == "/v1/certify":
            self.wfile.write(json.dumps({"certified": True}).encode())
        else:
            self.wfile.write(json.dumps({"ok": True, "command": body.get("command"), "overlayCount": len(body.get("overlay_files", []))}).encode())
    def log_message(self, *args):
        pass

srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(tmp, "port"), "w", encoding="utf-8") as f:
    f.write(str(srv.server_port))
srv.serve_forever()
PY
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null || true; rm -rf "$TMP"' EXIT

for _ in $(seq 1 30); do
  [[ -s "$TMP/port" ]] && break
  sleep 0.1
done
PORT="$(cat "$TMP/port")"

# Test 1: corvint-plan.sh
OUT_FILE="$TMP/gh_output"
SUM_FILE="$TMP/gh_summary"
READ_LOG="$TMP/reads.txt"
printf 'internal/foo.go\n' > "$READ_LOG"

GITHUB_REPOSITORY="beamfall/demo" \
GITHUB_SHA="deadbeef" \
CORVINT_BASE_SHA="cafebabe" \
ACTIONS_ID_TOKEN_REQUEST_URL="http://127.0.0.1:${PORT}/oidc?x=1" \
ACTIONS_ID_TOKEN_REQUEST_TOKEN="gh-req-tok" \
CORVINT_API_URL="http://127.0.0.1:${PORT}" \
CORVINT_RUN_SELECTED="true" \
CORVINT_READ_LOG_FILE="$READ_LOG" \
GITHUB_OUTPUT="$OUT_FILE" \
GITHUB_STEP_SUMMARY="$SUM_FILE" \
bash "$ROOT/scripts/corvint-plan.sh" | grep -q "selected-ok"

grep -q "^plan_digest=sha256:abc$" "$OUT_FILE"
grep -q "^selected_count=1$" "$OUT_FILE"
grep -q "^certified=true$" "$OUT_FILE"

# Test 2: corvint-remote.sh dirty overlay
REPO="$TMP/repo"
mkdir -p "$REPO"
git -C "$REPO" init -q
git -C "$REPO" config user.name "Test"
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" remote add origin "https://github.com/beamfall/demo.git"
echo "v1" > "$REPO/a.txt"
git -C "$REPO" add a.txt
git -C "$REPO" commit -q -m "init"
echo '{"flows":[]}' > "$REPO/flows.json"

(cd "$REPO" && CORVINT_TOKEN="dev-tok" CORVINT_API_URL="http://127.0.0.1:${PORT}" bash "$ROOT/scripts/corvint-remote.sh" flows-gaps) | grep -q '"overlayCount": 1'
echo "corvint-client_test: PASS"
