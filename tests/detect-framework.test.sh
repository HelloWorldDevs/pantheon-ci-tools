#!/usr/bin/env bash
# Tests for files/scripts/detect_framework.sh.
# Run: bash tests/detect-framework.test.sh
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/files/scripts/detect_framework.sh"
FAILURES=0

# Build a throwaway project tree from a list of relative paths. A trailing
# slash makes a directory, anything else an empty file.
make_project() {
  local dir
  dir="$(mktemp -d)"
  local p
  for p in "$@"; do
    if [[ "$p" == */ ]]; then
      mkdir -p "$dir/$p"
    else
      mkdir -p "$dir/$(dirname "$p")"
      : > "$dir/$p"
    fi
  done
  printf '%s' "$dir"
}

assert_framework() {
  local expected="$1" label="$2"
  shift 2
  local dir actual
  dir="$(make_project "$@")"
  actual="$(cd "$dir" && bash "$SCRIPT")"
  rm -rf "$dir"
  if [ "$actual" = "$expected" ]; then
    echo "ok   $label -> $actual"
  else
    echo "FAIL $label: expected '$expected', got '$actual'"
    FAILURES=$((FAILURES + 1))
  fi
}

assert_framework wordpress "wp-config.php at root" wp-config.php
assert_framework wordpress "web/wp-config.php" web/wp-config.php
# wp-config.php is often gitignored; the CI checkout still has wp-content.
assert_framework wordpress "web/wp-content only" web/wp-content/themes/
assert_framework wordpress "wp-content at root only" wp-content/plugins/
assert_framework wordpress "html/wp-content" html/wp-content/
assert_framework drupal "Drupal web/core" web/core/lib/ web/sites/default/
assert_framework drupal "Drupal html/core" html/core/ html/sites/
assert_framework drupal "nothing recognisable defaults to drupal" README.md

# FRAMEWORK env var wins, so a project can force it.
dir="$(make_project web/wp-config.php)"
actual="$(cd "$dir" && FRAMEWORK=drupal bash "$SCRIPT")"
rm -rf "$dir"
if [ "$actual" = "drupal" ]; then
  echo "ok   FRAMEWORK override -> drupal"
else
  echo "FAIL FRAMEWORK override: expected 'drupal', got '$actual'"
  FAILURES=$((FAILURES + 1))
fi

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "All tests passed"
