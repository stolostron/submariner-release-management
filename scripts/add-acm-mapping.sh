#!/usr/bin/env bash
# Add a Submariner-to-ACM version row to scripts/lib/acm-version.sh, plus the
# matching test-fixture updates, so a new Y-stream needs one confirmed input
# instead of a hand-edited multi-file diff (see PR #181 for what that looked like).
#
# This does NOT guess the ACM version. The mapping stopped being derivable by
# arithmetic at Submariner 0.25 (ACM 5.0, not the "expected" 2.18), so the
# caller must pass a value already confirmed with the release owner.
#
# Usage: add-acm-mapping.sh <version> <acm-version>
#
# Arguments:
#   version:     Submariner Y-stream, bare minor form (e.g., 0.27). The mapping
#                is keyed by minor only, so a Z-stream suffix is rejected.
#   acm-version: ACM version confirmed with the release owner (e.g., 5.2).
#
# What it does:
#   - Inserts the new case row in scripts/lib/acm-version.sh
#   - Adds the new version to the known-good pairs in test-konflux-setup.sh
#   - Moves the "known-unmapped" probe version forward by one everywhere it's
#     asserted, so the negative-test coverage keeps pointing at an actual gap
#
# Exit codes:
#   0: Success (row and test fixtures added)
#   1: Failure (prerequisites, validation, an existing row, or a gap elsewhere)

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/platform.sh"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACM_VERSION_FILE="$SCRIPT_DIR/lib/acm-version.sh"
TEST_FILE="$SCRIPT_DIR/lib/test-konflux-setup.sh"

# shellcheck source=lib/acm-version.sh
source "$ACM_VERSION_FILE"

VERSION="${1:-}"
ACM="${2:-}"

if [ -z "$VERSION" ] || [ -z "$ACM" ]; then
  echo "❌ Error: version and ACM version required" >&2
  echo "   Usage: add-acm-mapping.sh <version> <acm-version>" >&2
  echo "   Example: add-acm-mapping.sh 0.27 5.2" >&2
  echo "   The ACM version must already be confirmed with the release owner - this script does not guess it." >&2
  exit 1
fi

if [[ ! "$VERSION" =~ ^0\.([0-9]+)$ ]]; then
  echo "❌ Error: version must be a bare Y-stream like 0.27 (no .Z - the mapping is keyed by minor only)" >&2
  exit 1
fi
MINOR=$((10#${BASH_REMATCH[1]}))

if [[ ! "$ACM" =~ ^[0-9]+\.[0-9]+$ ]]; then
  echo "❌ Error: ACM version must look like X.Y (e.g., 5.2)" >&2
  exit 1
fi

if EXISTING=$(acm_version_for "$VERSION" 2>/dev/null); then
  echo "❌ Error: $VERSION is already mapped to ACM $EXISTING" >&2
  exit 1
fi

# The test file's negative-test probe is the only version this script can safely
# move forward: every "known-unmapped" assertion names it. Require the requested
# version to be exactly that probe, so the table never gets a silent gap.
PROBE=$(grep -m1 -E '^acm_fails "0\.[0-9]+ unknown"' "$TEST_FILE" | sed -E 's/^acm_fails "0\.([0-9]+) unknown".*/\1/') || true
if [ -z "$PROBE" ]; then
  echo "❌ Error: could not find the known-unmapped probe version in $TEST_FILE" >&2
  echo "   The test file's format may have changed; update this script to match." >&2
  exit 1
fi
if [ "$MINOR" -ne "$PROBE" ]; then
  echo "❌ Error: 0.$MINOR is not the next unmapped version; the table's next gap is 0.$PROBE." >&2
  echo "   Add 0.$PROBE first - this script doesn't support leaving gaps." >&2
  exit 1
fi
NEXT=$((MINOR + 1))

# ━━━ Helpers: exact-line replace/insert, no regex-escaping needed ━━━

replace_line() {
  local old="$1" new="$2" file="$3" ln
  ln=$(grep -nxF -- "$old" "$file" | head -1 | cut -d: -f1)
  if [ -z "$ln" ]; then
    echo "❌ Error: expected line not found in $file:" >&2
    echo "   $old" >&2
    exit 1
  fi
  awk -v n="$ln" -v new="$new" 'NR==n{print new; next} {print}' "$file" > "$file.tmp"
  cat "$file.tmp" > "$file"
  rm -f "$file.tmp"
}

insert_before() {
  local anchor="$1" new="$2" file="$3" ln
  ln=$(grep -nxF -- "$anchor" "$file" | head -1 | cut -d: -f1)
  if [ -z "$ln" ]; then
    echo "❌ Error: expected anchor line not found in $file:" >&2
    echo "   $anchor" >&2
    exit 1
  fi
  awk -v n="$ln" -v new="$new" 'NR==n{print new} {print}' "$file" > "$file.tmp"
  cat "$file.tmp" > "$file"
  rm -f "$file.tmp"
}

echo "Adding Submariner 0.$MINOR -> ACM $ACM"

# ━━━ scripts/lib/acm-version.sh ━━━

insert_before '    [0-6])' "    $MINOR) echo \"$ACM\" ;;" "$ACM_VERSION_FILE"

# ━━━ scripts/lib/test-konflux-setup.sh ━━━

# Known-good pairs
OLD_PAIRS=$(grep -m1 -E '^for pair in 0\.7:2\.0' "$TEST_FILE") || {
  echo "❌ Error: could not find the ACM mapping pair list in $TEST_FILE" >&2
  exit 1
}
NEW_PAIRS="${OLD_PAIRS%; do} 0.$MINOR:$ACM; do"
replace_line "$OLD_PAIRS" "$NEW_PAIRS" "$TEST_FILE"

# Known-unmapped probe, moved from $MINOR to $NEXT
replace_line \
  "acm_fails \"0.$MINOR unknown\" \"a row for $MINOR to acm_version_for\" acm_version_for 0.$MINOR" \
  "acm_fails \"0.$NEXT unknown\" \"a row for $NEXT to acm_version_for\" acm_version_for 0.$NEXT" \
  "$TEST_FILE"

replace_line "detect $MINOR" "detect $NEXT" "$TEST_FILE"
replace_line \
  "assert_eq \"component setup: 0.$MINOR fails\" \"\$RC\" 1" \
  "assert_eq \"component setup: 0.$NEXT fails\" \"\$RC\" 1" \
  "$TEST_FILE"
replace_line \
  "assert_contains \"component setup: 0.$MINOR says what to do\" \"\$OUT\" \"a row for $MINOR to acm_version_for\"" \
  "assert_contains \"component setup: 0.$NEXT says what to do\" \"\$OUT\" \"a row for $NEXT to acm_version_for\"" \
  "$TEST_FILE"

replace_line "bundle_version 0.$MINOR" "bundle_version 0.$NEXT" "$TEST_FILE"
replace_line \
  "assert_eq \"bundle setup: 0.$MINOR fails\" \"\$RC\" 1" \
  "assert_eq \"bundle setup: 0.$NEXT fails\" \"\$RC\" 1" \
  "$TEST_FILE"
replace_line \
  "assert_contains \"bundle setup: 0.$MINOR says what to do\" \"\$OUT\" \"a row for $MINOR to acm_version_for\"" \
  "assert_contains \"bundle setup: 0.$NEXT says what to do\" \"\$OUT\" \"a row for $NEXT to acm_version_for\"" \
  "$TEST_FILE"

# Tracker form: the newly-mapped version gets its own known-good assertion;
# the "fails" probe moves to $NEXT.
TRACKER_FAIL_OLD="rc=0; calc 0.$MINOR.0 >/dev/null 2>&1 || rc=\$?"
insert_before "$TRACKER_FAIL_OLD" \
  "assert_eq \"tracker form: 0.$MINOR.0\" \"\$(calc 0.$MINOR.0)\" \"ACM $ACM.0\"" \
  "$TEST_FILE"
replace_line "$TRACKER_FAIL_OLD" "rc=0; calc 0.$NEXT.0 >/dev/null 2>&1 || rc=\$?" "$TEST_FILE"
replace_line \
  "assert_eq \"tracker form: 0.$MINOR.0 fails\" \"\$rc\" 1" \
  "assert_eq \"tracker form: 0.$NEXT.0 fails\" \"\$rc\" 1" \
  "$TEST_FILE"

replace_line \
  "rc=0; err=\$(\"\$SCRIPTS/release-notes/review-issue.sh\" ACM-1 0.$MINOR.0 stage \"\$TMP/out\" \"\$TMP/decision\" 2>&1) || rc=\$?" \
  "rc=0; err=\$(\"\$SCRIPTS/release-notes/review-issue.sh\" ACM-1 0.$NEXT.0 stage \"\$TMP/out\" \"\$TMP/decision\" 2>&1) || rc=\$?" \
  "$TEST_FILE"
replace_line \
  "assert_eq \"review-issue.sh: 0.$MINOR.0 fails\" \"\$rc\" 1" \
  "assert_eq \"review-issue.sh: 0.$NEXT.0 fails\" \"\$rc\" 1" \
  "$TEST_FILE"
replace_line \
  "assert_contains \"review-issue.sh: says what to do\" \"\$err\" \"a row for $MINOR to acm_version_for\"" \
  "assert_contains \"review-issue.sh: says what to do\" \"\$err\" \"a row for $NEXT to acm_version_for\"" \
  "$TEST_FILE"

replace_line \
  "rc=0; out=\$(HOME=\"\$TMP\" TRACKER_LIB=/nonexistent \"\$SCRIPTS/configure-downstream.sh\" 0.$MINOR 2>&1) || rc=\$?" \
  "rc=0; out=\$(HOME=\"\$TMP\" TRACKER_LIB=/nonexistent \"\$SCRIPTS/configure-downstream.sh\" 0.$NEXT 2>&1) || rc=\$?" \
  "$TEST_FILE"
replace_line \
  "assert_eq \"configure-downstream: 0.$MINOR fails\" \"\$rc\" 1" \
  "assert_eq \"configure-downstream: 0.$NEXT fails\" \"\$rc\" 1" \
  "$TEST_FILE"
replace_line \
  "assert_contains \"configure-downstream: says what to do\" \"\$out\" \"a row for $MINOR to acm_version_for\"" \
  "assert_contains \"configure-downstream: says what to do\" \"\$out\" \"a row for $NEXT to acm_version_for\"" \
  "$TEST_FILE"

echo "✅ Added 0.$MINOR -> ACM $ACM in $ACM_VERSION_FILE"
echo "✅ Updated test fixtures in $TEST_FILE (unmapped probe moved to 0.$NEXT)"
echo ""
echo "Next: ./scripts/lib/test-konflux-setup.sh"
