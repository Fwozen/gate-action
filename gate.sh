#!/usr/bin/env bash
# The Fwozen deploy gate (SPEC §3.10 / api.md §14).
#
# FAIL-CLOSED IS NORMATIVE: any non-2xx, timeout (10s × 3 attempts with backoff), or missing
# `Fwozen-Frozen` header is treated as FROZEN unless FWOZEN_FAIL_OPEN=true is set explicitly.
# The decision comes from the response HEADER (which tracks the DEPLOY decision, not the merge
# decision); the JSON body only enriches the outputs.
set -uo pipefail

API_URL="${FWOZEN_API_URL:-https://api.fwozen.com}"
REPO="${FWOZEN_REPO:-}"
BRANCH="${FWOZEN_BRANCH:-}"
PR_NUMBER="${FWOZEN_PR_NUMBER:-}"
FAIL_ON_FROZEN="${FWOZEN_FAIL_ON_FROZEN:-true}"
FAIL_OPEN="${FWOZEN_FAIL_OPEN:-false}"
GITHUB_OUTPUT="${GITHUB_OUTPUT:-/dev/null}"

if [ -z "${FWOZEN_TOKEN:-}" ]; then
  echo "::error::fwozen/gate-action: the 'token' input is required (a fwz_ API key with freeze:read)."
  exit 2
fi

url="${API_URL%/}/v1/freeze-state"
sep='?'
if [ -n "$REPO" ]; then url="${url}${sep}repo=$(printf %s "$REPO" | sed 's|/|%2F|g')"; sep='&'; fi
if [ -n "$BRANCH" ]; then url="${url}${sep}branch=${BRANCH}"; sep='&'; fi
if [ -n "$PR_NUMBER" ]; then url="${url}${sep}prNumber=${PR_NUMBER}"; sep='&'; fi

headers_file="$(mktemp)"
body_file="$(mktemp)"
trap 'rm -f "$headers_file" "$body_file"' EXIT

status=0
http_code=""
for attempt in 1 2 3; do
  http_code="$(curl -sS -m 10 -o "$body_file" -D "$headers_file" -w '%{http_code}' \
    -H "authorization: Bearer ${FWOZEN_TOKEN}" \
    -H 'accept: application/json' \
    "$url" 2>/dev/null)" && status=0 || status=$?
  if [ "$status" -eq 0 ] && [ "${http_code:0:1}" = "2" ]; then break; fi
  [ "$attempt" -lt 3 ] && sleep "$attempt"
done

# The header is the decision (case-insensitive per RFC 9110).
frozen_header="$(awk 'tolower($1) == "fwozen-frozen:" { gsub(/\r/,"",$2); print tolower($2) }' "$headers_file" | tail -1)"

emit() { printf '%s=%s\n' "$1" "$2" >> "$GITHUB_OUTPUT"; }

json_field() {
  python3 - "$1" "$body_file" <<'PY' 2>/dev/null || true
import json, sys
try:
    with open(sys.argv[2]) as f:
        doc = json.load(f)
    v = doc.get(sys.argv[1])
    if v is not None:
        print(v)
except Exception:
    pass
PY
}

indeterminate() {
  local why="$1"
  if [ "$FAIL_OPEN" = "true" ]; then
    echo "::warning::fwozen/gate-action: ${why} — continuing because fail-open: true was set explicitly."
    emit frozen "false"; emit reason ""; emit thaws-at ""
    exit 0
  fi
  echo "::error::fwozen/gate-action: ${why} — treating the target as FROZEN (fail-closed). Set fail-open: true only if you accept deploying blind."
  emit frozen "true"; emit reason "freeze state indeterminate: ${why}"; emit thaws-at ""
  exit 1
}

if [ "$status" -ne 0 ]; then indeterminate "the Fwozen API did not respond within 10s × 3 attempts"; fi
case "$http_code" in
  2*) : ;;
  *) indeterminate "the Fwozen API answered HTTP ${http_code}" ;;
esac
if [ "$frozen_header" != "true" ] && [ "$frozen_header" != "false" ]; then
  indeterminate "the response carried no Fwozen-Frozen header"
fi

reason="$(json_field reason)"
thaws_at="$(json_field endsAt)"
emit frozen "$frozen_header"
emit reason "$reason"
emit thaws-at "$thaws_at"

if [ "$frozen_header" = "true" ]; then
  echo "::error::fwozen/gate-action: ❄ deploys are FROZEN for ${REPO:-this org}${BRANCH:+#$BRANCH}${reason:+ — $reason}${thaws_at:+ (thaws $thaws_at)}"
  [ "$FAIL_ON_FROZEN" = "true" ] && exit 1
  exit 0
fi

echo "fwozen/gate-action: ☀ thawed — deploys may proceed for ${REPO:-this org}${BRANCH:+#$BRANCH}."
exit 0
