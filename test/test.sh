#!/usr/bin/env bash
# gate.sh test harness — runs against the local mock server, asserts exit codes and outputs.
# The SPEC-required case: a 503 MUST abort the gate (fail-closed).
set -uo pipefail
cd "$(dirname "$0")"

PORT=8199
python3 mock_server.py "$PORT" & MOCK_PID=$!
trap 'kill $MOCK_PID 2>/dev/null' EXIT
sleep 1

pass=0; fail=0
check() {
  local name="$1" want_exit="$2" want_frozen="$3" repo="$4"; shift 4
  local out; out="$(mktemp)"
  GITHUB_OUTPUT="$out" FWOZEN_TOKEN="fwz_test_x" FWOZEN_REPO="$repo" \
    FWOZEN_API_URL="http://127.0.0.1:$PORT" "$@" bash ../gate.sh >/dev/null 2>&1
  local got_exit=$?
  local got_frozen; got_frozen="$(awk -F= '$1=="frozen"{print $2}' "$out" | tail -1)"
  if [ "$got_exit" = "$want_exit" ] && [ "$got_frozen" = "$want_frozen" ]; then
    echo "  ✅ $name"; pass=$((pass+1))
  else
    echo "  ❌ $name (exit $got_exit want $want_exit; frozen '$got_frozen' want '$want_frozen')"
    fail=$((fail+1))
  fi
  rm -f "$out"
}

echo "gate.sh contract:"
check "200 thawed → pass"                    0 false "thawed/api"
check "200 frozen → fail with reason"        1 true  "frozen/api"
check "503 → fail (FAIL-CLOSED, SPEC §3.10)" 1 true  "error503/api"
check "missing Fwozen-Frozen header → fail"  1 true  "missingheader/api"
check "frozen + fail-on-frozen=false → pass" 0 true  "frozen/api" env FWOZEN_FAIL_ON_FROZEN=false
check "503 + fail-open=true → pass w/ warn"  0 false "error503/api" env FWOZEN_FAIL_OPEN=true

# Timeout case: point at a hanging endpooint with 1 retry budget — bounded by curl -m 10 × 3.
# Kept separate because it takes ~35s; skip with FAST=1.
if [ "${FAST:-0}" != "1" ]; then
  check "timeout → fail (fail-closed)"       1 true  "hang/api"
fi

# Outputs shape: frozen run must emit reason + thaws-at.
out="$(mktemp)"
GITHUB_OUTPUT="$out" FWOZEN_TOKEN="fwz_test_x" FWOZEN_REPO="frozen/api" \
  FWOZEN_API_URL="http://127.0.0.1:$PORT" bash ../gate.sh >/dev/null 2>&1
if grep -q '^reason=Black Friday freeze$' "$out" && grep -q '^thaws-at=2026-12-01' "$out"; then
  echo "  ✅ outputs: reason + thaws-at emitted"; pass=$((pass+1))
else
  echo "  ❌ outputs: reason/thaws-at missing"; cat "$out" | sed 's/^/       /'; fail=$((fail+1))
fi
rm -f "$out"

echo
echo "gate-action tests: $pass passed, $fail failed"
exit "$((fail > 0 ? 1 : 0))"
