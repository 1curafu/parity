#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  echo "Usage:"
  echo "  ./scripts/bump-version.sh --check          Verify all version declarations match VERSION"
  echo "  ./scripts/bump-version.sh <MAJOR.MINOR.PATCH>  Bump version across all project files"
}

if [ $# -ne 1 ]; then
  usage >&2
  exit 1
fi

extract_version() {
  local file="$1"
  local pattern="$2"
  python3 - "$file" "$pattern" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(sys.argv[2], text)
if not m:
    sys.exit(2)
print(m.group(1))
PY
}

if [ "$1" = "--check" ]; then
  EXPECTED="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
  if ! [[ "$EXPECTED" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "error: VERSION ('$EXPECTED') is not valid SemVer" >&2
    exit 1
  fi

  V_PROJECT="$(extract_version "$ROOT_DIR/project.yml" 'MARKETING_VERSION:\s*"([^"]+)"')"
  V_CLI="$(extract_version "$ROOT_DIR/Sources/ParityCLI/main.swift" 'parityCLIVersion\s*=\s*"([^"]+)"')"
  V_EXPORTER="$(extract_version "$ROOT_DIR/Sources/ParityCore/Export/AIPromptExporter.swift" '"version":\s*"([^"]+)"\s*//\s*x-release-please-version')"
  V_MANIFEST="$(extract_version "$ROOT_DIR/.release-please-manifest.json" '"\."\s*:\s*"([^"]+)"')"

  FAIL=0
  for pair in \
    "project.yml:$V_PROJECT" \
    "Sources/ParityCLI/main.swift:$V_CLI" \
    "Sources/ParityCore/Export/AIPromptExporter.swift:$V_EXPORTER" \
    ".release-please-manifest.json:$V_MANIFEST"; do
    NAME="${pair%%:*}"
    VAL="${pair#*:}"
    if [ "$VAL" != "$EXPECTED" ]; then
      echo "error: version drift in $NAME: found '$VAL', expected '$EXPECTED' (from VERSION)" >&2
      FAIL=1
    fi
  done

  if [ "$FAIL" -ne 0 ]; then
    exit 1
  fi
  echo "✓ All version declarations match SemVer $EXPECTED"
  exit 0
fi

NEW_VERSION="$1"
if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "error: '$NEW_VERSION' is not valid SemVer (expected X.Y.Z)" >&2
  exit 1
fi

printf '%s\n' "$NEW_VERSION" > "$ROOT_DIR/VERSION"

python3 - "$ROOT_DIR" "$NEW_VERSION" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
ver = sys.argv[2]

updates = [
    (root / "project.yml", r'(MARKETING_VERSION:\s*)"[^"]+"', rf'\1"{ver}"'),
    (root / "Sources/ParityCLI/main.swift", r'(parityCLIVersion\s*=\s*)"[^"]+"', rf'\1"{ver}"'),
    (root / "Sources/ParityCore/Export/AIPromptExporter.swift", r'("version":\s*)"[^"]+"(\s*//\s*x-release-please-version)', rf'\1"{ver}"\2'),
    (root / ".release-please-manifest.json", r'("\."\s*:\s*)"[^"]+"', rf'\1"{ver}"'),
]

for path, pattern, repl in updates:
    content = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, repl, content, count=1)
    if count != 1:
        raise SystemExit(f"error: failed to update version in {path}")
    path.write_text(updated, encoding="utf-8")
PY

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate >/dev/null
fi

echo "✓ Bumped Parity to SemVer $NEW_VERSION"
