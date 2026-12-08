#!/bin/bash
#
# Print the CMS this project runs: "wordpress" or "drupal".
#
# Run from the project root. Set FRAMEWORK to force a value.
#
# wp-config.php is often gitignored (it can hold local credentials), so a
# fresh CI checkout may not have it. A wp-content directory under the
# project root, web/ or html/ is just as clear a sign of WordPress, and
# Drupal never ships one. Anything else is treated as Drupal, which keeps
# the behaviour existing Drupal projects already rely on.
set -euo pipefail

if [ -n "${FRAMEWORK:-}" ]; then
  printf '%s\n' "${FRAMEWORK}"
  exit 0
fi

for root in . web html; do
  if [ -f "${root}/wp-config.php" ] || [ -d "${root}/wp-content" ]; then
    echo "wordpress"
    exit 0
  fi
done

echo "drupal"
