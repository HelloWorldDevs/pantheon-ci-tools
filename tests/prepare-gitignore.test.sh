#!/usr/bin/env bash
# Tests for files/scripts/prepare-gitignore.sh.
# Run: bash tests/prepare-gitignore.test.sh
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/files/scripts/prepare-gitignore.sh"
FAILURES=0
MARKER='# :::::::::::::::::::::: cut ::::::::::::::::::::::'

check() {
  local label="$1" expected="$2" actual="$3"
  if [ "$actual" = "$expected" ]; then
    echo "ok   $label"
  else
    echo "FAIL $label"
    echo "  expected: $(printf '%q' "$expected")"
    echo "  actual:   $(printf '%q' "$actual")"
    FAILURES=$((FAILURES + 1))
  fi
}

# With the marker: everything up to and including it is removed.
dir="$(mktemp -d)"
printf '/vendor/\nweb/core\n%s\n/node_modules/\n*.log\n' "$MARKER" > "$dir/.gitignore"
(cd "$dir" && bash "$SCRIPT" >/dev/null)
check "cuts above the marker" "$(printf '/node_modules/\n*.log')" "$(cat "$dir/.gitignore")"
rm -rf "$dir"

# Without the marker: the file must be left exactly as it was. A bare
# `sed '1,/marker/d'` deletes the whole file here, which then commits
# node_modules and every other ignored path to Pantheon.
dir="$(mktemp -d)"
printf 'wp-config-local.php\n/vendor/\nnode_modules/\n' > "$dir/.gitignore"
before="$(cat "$dir/.gitignore")"
(cd "$dir" && bash "$SCRIPT" >/dev/null)
check "leaves a marker-less .gitignore untouched" "$before" "$(cat "$dir/.gitignore")"
rm -rf "$dir"

# No .gitignore at all: succeed and create nothing.
dir="$(mktemp -d)"
(cd "$dir" && bash "$SCRIPT" >/dev/null)
check "exit 0 with no .gitignore" "0" "$?"
check "does not create a .gitignore" "no" "$([ -e "$dir/.gitignore" ] && echo yes || echo no)"
rm -rf "$dir"

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "All tests passed"
