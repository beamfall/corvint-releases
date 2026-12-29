#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Thin local dirty-overlay shim for Corvint Cloud (`corvint-remote`).
set -euo pipefail

CMD="${1:-affected}"
shift || true

API_URL="${CORVINT_API_URL:-https://api.corvint.com}"
API_URL="${API_URL%/}"
TOKEN="${CORVINT_TOKEN:-}"

if [[ -z "$TOKEN" ]]; then
  echo "corvint-remote: set CORVINT_TOKEN (from GitHub OAuth device login) to use cloud overlay mode" >&2
  exit 2
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
BASE_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD)"
REPO_NAME="${CORVINT_REPOSITORY:-$(git -C "$REPO_ROOT" config --get remote.origin.url | sed -E 's#^.*github\.com[:/]([^/]+/[^/.]+)(\.git)?$#\1#')}"

PAYLOAD="$(python3 - "$REPO_ROOT" "$REPO_NAME" "$BASE_SHA" "$CMD" "$@" <<'PY'
import base64, json, os, subprocess, sys

root, repo, base_sha, cmd = sys.argv[1:5]
args = sys.argv[5:]

status = subprocess.check_output(["git", "-C", root, "status", "--porcelain=v1", "-z"], text=False)
entries = [e for e in status.split(b"\x00") if e]
overlays = []
deletions = []
i = 0
while i < len(entries):
    entry = entries[i].decode("utf-8", errors="strict")
    code = entry[:2]
    rel = entry[3:]
    if code[0] in ("R", "C"):
        # porcelain v1 -z puts new path first, then old path
        i += 1
    full = os.path.join(root, rel)
    if "D" in code or not os.path.exists(full):
        deletions.append(rel)
    elif os.path.isfile(full):
        with open(full, "rb") as f:
            data = f.read()
        if len(data) <= 512 * 1024:
            overlays.append({"path": rel, "content_b64": base64.b64encode(data).decode("ascii")})
    i += 1

print(json.dumps({
    "repository": repo,
    "base_sha": base_sha,
    "command": cmd,
    "args": args,
    "overlay_files": overlays,
    "deleted_paths": deletions,
}))
PY
)"

curl -fsSL \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD" \
  "${API_URL}/v1/workspace/overlay"
