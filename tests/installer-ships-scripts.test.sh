#!/usr/bin/env bash
# Guards the wiring between the CI config, the deploy script and the
# Installer: a helper script that CI runs must also be copied into projects.
# Run: bash tests/installer-ships-scripts.test.sh
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAILURES=0

assert_grep() {
  local label="$1" pattern="$2" file="$3"
  if grep -qF -- "$pattern" "$file"; then
    echo "ok   $label"
  else
    echo "FAIL $label: '$pattern' not found in ${file#"$ROOT"/}"
    FAILURES=$((FAILURES + 1))
  fi
}

assert_no_grep() {
  local label="$1" pattern="$2" file="$3"
  if grep -qF -- "$pattern" "$file"; then
    echo "FAIL $label: '$pattern' still in ${file#"$ROOT"/}"
    FAILURES=$((FAILURES + 1))
  else
    echo "ok   $label"
  fi
}

INSTALLER="$ROOT/src/Installer.php"
CONFIG="$ROOT/files/.circleci/continue_config.yml"
DEPLOY="$ROOT/files/scripts/dev-multidev.sh"

for script in detect_framework.sh prepare-gitignore.sh; do
  assert_grep "Installer ships $script" "/scripts/$script'" "$INSTALLER"
done

assert_grep "deploy script uses detect_framework.sh" "detect_framework.sh" "$DEPLOY"
assert_grep "CircleCI prepares .gitignore via the script" ".ci/scripts/prepare-gitignore.sh" "$CONFIG"
assert_no_grep "CircleCI no longer cuts .gitignore with a bare sed" "sed -i '1,/^# :::::::::::::::::::::: cut" "$CONFIG"

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "All tests passed"
