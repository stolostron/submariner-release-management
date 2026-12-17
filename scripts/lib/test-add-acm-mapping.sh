#!/usr/bin/env bash
# Tests for add-acm-mapping.sh.
# Run: ./scripts/lib/test-add-acm-mapping.sh
#
# Runs the real helper against a disposable copy of scripts/, then runs the
# real test-konflux-setup.sh against that patched copy: the proof that the
# helper's output is correct is that the suite it edited still passes.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/platform.sh"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(dirname "$SCRIPT_DIR")"

PASS=0 FAIL=0
assert_eq() {
  if [ "$2" = "$3" ]; then echo "  ✓ $1"; PASS=$((PASS + 1))
  else echo "  ✗ $1"; echo "    got:  '$2'"; echo "    want: '$3'"; FAIL=$((FAIL + 1)); fi
}
assert_contains() {
  if printf '%s' "$2" | grep -qF -- "$3"; then echo "  ✓ $1"; PASS=$((PASS + 1))
  else echo "  ✗ $1 (missing: '$3')"; FAIL=$((FAIL + 1)); fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

COPY="$TMP/scripts"
cp -R "$SCRIPTS" "$COPY"

# Discover the real, current gap: whatever the repo's own test file says is
# unmapped right now. This keeps the test valid as rows get added over time.
# shellcheck source=lib/acm-version.sh
source "$COPY/lib/acm-version.sh"
PROBE=$(grep -m1 -E '^acm_fails "0\.[0-9]+ unknown"' "$COPY/lib/test-konflux-setup.sh" | sed -E 's/^acm_fails "0\.([0-9]+) unknown".*/\1/')
NEXT=$((PROBE + 1))

echo "=== Happy path: maps the real current gap (0.$PROBE) ==="
OUT=$("$COPY/add-acm-mapping.sh" "0.$PROBE" 9.9 2>&1)
RC=$?
assert_eq "exits 0" "$RC" 0
assert_contains "reports what it did" "$OUT" "Adding Submariner 0.$PROBE -> ACM 9.9"

assert_eq "acm-version.sh gets the new row" \
  "$(bash -c 'source "$1"; acm_version_for "$2"' _ "$COPY/lib/acm-version.sh" "0.$PROBE")" "9.9"
assert_eq "helper script stays executable" "$([ -x "$COPY/add-acm-mapping.sh" ] && echo yes)" "yes"
assert_eq "patched acm-version.sh stays readable (not clobbered)" \
  "$([ -s "$COPY/lib/acm-version.sh" ] && echo yes)" "yes"
assert_eq "patched test file stays executable" \
  "$([ -x "$COPY/lib/test-konflux-setup.sh" ] && echo yes)" "yes"

echo "=== The patched test suite it edited still passes ==="
SUITE_OUT=$("$COPY/lib/test-konflux-setup.sh" 2>&1) && SUITE_RC=0 || SUITE_RC=$?
assert_eq "patched test-konflux-setup.sh passes" "$SUITE_RC" 0
assert_contains "exercises the new mapping" "$SUITE_OUT" "0.$PROBE is 9.9"
assert_contains "probe moved forward" "$SUITE_OUT" "0.$NEXT says what to do"

echo "=== Rejects what it should ==="
err=$("$COPY/add-acm-mapping.sh" "0.$PROBE" 9.9 2>&1) && rc=0 || rc=$?
assert_eq "re-adding the same version fails" "$rc" 1
assert_contains "says it's already mapped" "$err" "is already mapped to ACM 9.9"

err=$("$COPY/add-acm-mapping.sh" "0.$((NEXT + 5))" 1.0 2>&1) && rc=0 || rc=$?
assert_eq "skipping ahead fails" "$rc" 1
assert_contains "says where the real gap is" "$err" "the table's next gap is 0.$NEXT"

err=$("$COPY/add-acm-mapping.sh" "0.$NEXT.1" 1.0 2>&1) && rc=0 || rc=$?
assert_eq "a Z-stream version is rejected" "$rc" 1
assert_contains "says why" "$err" "no .Z"

err=$("$COPY/add-acm-mapping.sh" "0.$NEXT" "five" 2>&1) && rc=0 || rc=$?
assert_eq "a non-numeric ACM version is rejected" "$rc" 1
assert_contains "says why" "$err" "must look like X.Y"

echo "=== Chains: adding the next real gap after that ==="
OUT=$("$COPY/add-acm-mapping.sh" "0.$NEXT" 9.10 2>&1) && RC=0 || RC=$?
assert_eq "second mapping exits 0" "$RC" 0
SUITE_RC=0
"$COPY/lib/test-konflux-setup.sh" >/dev/null 2>&1 || SUITE_RC=$?
assert_eq "suite still passes after two additions" "$SUITE_RC" 0

echo ""
echo "Passed: $PASS  Failed: $FAIL"
[ "$FAIL" -eq 0 ]
