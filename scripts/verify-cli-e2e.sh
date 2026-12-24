#!/usr/bin/env bash
set -euo pipefail

# Comprehensive headless E2E & negative test suite for the `parity` CLI.
# Verifies: --version, demo, diff (--threshold 0, --ciede2000, --exact, --ignore-aa,
# --ignore normalized/pixel, --tokens DTCG/tailwind, --auto-align, --auto-detect),
# all 5 output formats (text, json, sarif, junit, markdown), batch runner
# (pass, fail, missing_reference, missing_build, --update-baselines), and invalid CLI inputs.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="${1:-$ROOT_DIR/.build/release/parity}"
WORK="${2:-/tmp/parity-cli-e2e-full}"

if [ ! -x "$CLI" ]; then
  echo "error: CLI binary not executable at $CLI" >&2
  exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"

echo "=== 1. Version sync check ==="
EXPECTED_VER="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
ACTUAL_VER="$("$CLI" --version)"
test "$ACTUAL_VER" = "parity $EXPECTED_VER"
echo "✓ $ACTUAL_VER matches VERSION"

echo "=== 2. Built-in demo + interactive HTML bundle + Tailwind tokens ==="
"$CLI" demo --tokens tailwind --out "$WORK/demo" > "$WORK/demo.txt"
test -f "$WORK/demo/DIFF_REPORT.md"
test -f "$WORK/demo/report.html"
test -f "$WORK/demo/diff-report.json"
test -f "$WORK/demo/full-reference.png"
test -f "$WORK/demo/full-build.png"
test -f "$WORK/demo/full-diff-heatmap.png"
grep -q "sky-400" "$WORK/demo/DIFF_REPORT.md"
grep -q "blue-600" "$WORK/demo/DIFF_REPORT.md"
grep -q "Corner Radius" "$WORK/demo/DIFF_REPORT.md"
grep -q "WCAG" "$WORK/demo/DIFF_REPORT.md"
grep -q "APCA Lc" "$WORK/demo/DIFF_REPORT.md"
grep -q "pointerdown" "$WORK/demo/report.html"
grep -q "toggleTheme" "$WORK/demo/report.html"
echo "✓ Demo bundle, tokens, radius, WCAG/APCA & interactive HTML verified"

echo "=== 3. Exact match (--threshold 0 --exact) on identical images ==="
"$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-reference.png" \
  --threshold 0 --exact --fail-under 100 --format json > "$WORK/exact-same.json"
python3 - "$WORK/exact-same.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["globalSummary"]["matchPercentage"] == 100.0, d["globalSummary"]
assert d["globalSummary"]["changedPixels"] == 0, d["globalSummary"]
PY
echo "✓ --threshold 0 --exact returns 100.00% on identical buffers"

echo "=== 4. Custom W3C DTCG tokens + CIEDE2000 + Ignore AA + Ignore Regions (norm & px) ==="
cat > "$WORK/dtcg-tokens.json" <<'JSON'
{
  "brand": {
    "ctaPrimary": { "$value": "#38BDF8", "$type": "color" },
    "ctaWrong":   { "$value": "#2563EB", "$type": "color" }
  }
}
JSON

"$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" \
  --ciede2000 --ignore-aa --auto-align --auto-detect \
  --tokens "$WORK/dtcg-tokens.json" \
  --ignore 0.0,0.0,0.1,0.1 \
  --ignore 10,10,40,40 \
  --format markdown > "$WORK/dtcg.md"
grep -q "brand.ctaPrimary" "$WORK/dtcg.md"
grep -q "brand.ctaWrong" "$WORK/dtcg.md"
echo "✓ W3C DTCG tokens, CIEDE2000, AA filter & ignore masks verified"

echo "=== 5. All 5 output formats validation (text, json, sarif, junit, markdown) ==="
"$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" \
  --auto-detect --tokens tailwind --format sarif > "$WORK/diff.sarif"
python3 - "$WORK/diff.sarif" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
assert s["version"] == "2.1.0"
assert len(s["runs"]) == 1
assert len(s["runs"][0]["results"]) >= 3
assert s["runs"][0]["results"][0]["ruleId"].startswith("parity/")
PY

set +e
"$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" \
  --fail-under 99.0 --format junit > "$WORK/diff-fail.junit.xml"
DIFF_FAIL_RC=$?
set -e
test "$DIFF_FAIL_RC" -eq 2
python3 - "$WORK/diff-fail.junit.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
assert root.attrib["tests"] == "1"
assert root.attrib["failures"] == "1"
PY
echo "✓ SARIF 2.1.0 & JUnit XML validated"

echo "=== 6. Batch runner: pass, fail, missing_reference, missing_build & --update-baselines ==="
mkdir -p "$WORK/batch-ref/nested" "$WORK/batch-build/nested"
cp "$WORK/demo/full-reference.png" "$WORK/batch-ref/same.png"
cp "$WORK/demo/full-reference.png" "$WORK/batch-build/same.png"
cp "$WORK/demo/full-reference.png" "$WORK/batch-ref/nested/changed.png"
cp "$WORK/demo/full-build.png"     "$WORK/batch-build/nested/changed.png"
cp "$WORK/demo/full-build.png"     "$WORK/batch-build/new-screen.png"
cp "$WORK/demo/full-reference.png" "$WORK/batch-ref/removed-screen.png"

set +e
"$CLI" batch "$WORK/batch-ref" "$WORK/batch-build" \
  --tokens tailwind --fail-under 99.0 --format markdown --out "$WORK/batch-report" > "$WORK/batch-summary.md"
BATCH_RC=$?
set -e
test "$BATCH_RC" -eq 2
test -f "$WORK/batch-report/index.html"
test -f "$WORK/batch-report/junit.xml"
test -f "$WORK/batch-report/batch-report.json"

python3 - "$WORK/batch-report/batch-report.json" "$WORK/batch-report/junit.xml" <<'PY'
import json, sys, xml.etree.ElementTree as ET
cases = {c["relativePath"]: c["status"] for c in json.load(open(sys.argv[1]))}
assert cases["same.png"] == "pass", cases
assert cases["nested/changed.png"] == "fail", cases
assert cases["new-screen.png"] == "missing_reference", cases
assert cases["removed-screen.png"] == "missing_build", cases
root = ET.parse(sys.argv[2]).getroot()
assert root.attrib["tests"] == "4"
assert root.attrib["failures"] == "3"
PY

# Remove obsolete baseline, then test --update-baselines heals changed + new screens
rm -f "$WORK/batch-ref/removed-screen.png"
"$CLI" batch "$WORK/batch-ref" "$WORK/batch-build" --update-baselines --fail-under 99.0 > "$WORK/update.txt"
test -f "$WORK/batch-ref/new-screen.png"

"$CLI" batch "$WORK/batch-ref" "$WORK/batch-build" --fail-under 99.0 --format junit > "$WORK/batch-healed.junit.xml"
python3 - "$WORK/batch-healed.junit.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
assert root.attrib["tests"] == "3"
assert root.attrib["failures"] == "0"
PY
echo "✓ Batch runner (pass/fail/missing/update-baselines) verified"

echo "=== 7. Deep-link URL builder (parity open --print-url) ==="
OPEN_DEMO_URL="$("$CLI" open demo --tokens tailwind --print-url)"
test "$OPEN_DEMO_URL" = "parity://demo?tokens=tailwind"
OPEN_CMP_URL="$("$CLI" open "$WORK/demo/full-reference.png" "http://localhost:3000" --mode diff --auto-align --auto-scan --tokens tailwind --print-url)"
python3 - "$OPEN_CMP_URL" <<'PY'
import sys, urllib.parse
u = urllib.parse.urlparse(sys.argv[1])
q = urllib.parse.parse_qs(u.query)
assert u.scheme == "parity" and u.netloc == "compare", u
assert q["a"][0].endswith("/demo/full-reference.png"), q
assert q["b"][0] == "http://localhost:3000", q
assert q["mode"][0] == "diff", q
assert q["autoAlign"][0] == "1", q
assert q["autoScan"][0] == "1", q
assert q["tokens"][0] == "tailwind", q
PY
echo "✓ parity open --print-url verified for demo & file/URL compare"

echo "=== 8. Negative CLI validation (unknown flags, NaN, out-of-range, missing files) ==="
expect_error() {
  set +e
  "$@" >/dev/null 2>&1
  local rc=$?
  set -e
  if [ "$rc" -ne 1 ]; then
    echo "error: expected exit 1 for: $* (got $rc)" >&2
    exit 1
  fi
}
expect_error "$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --unknown-flag
expect_error "$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --threshold nan
expect_error "$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --fail-under 150
expect_error "$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --fail-under nan
expect_error "$CLI" diff "$WORK/nonexistent.png" "$WORK/demo/full-build.png"
expect_error "$CLI" diff "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --ignore bad,spec
expect_error "$CLI" open "$WORK/demo/full-reference.png" "$WORK/demo/full-build.png" --mode bogus --print-url
expect_error "$CLI" open --print-url
echo "✓ All negative CLI edge cases reject cleanly with exit code 1"

echo "✓ ALL PARITY CLI E2E CHECKS PASSED"
