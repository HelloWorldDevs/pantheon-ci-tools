#!/bin/bash
#
# Prepare the root .gitignore for the Pantheon build artifact.
#
# Build Tools projects keep dev-only rules (vendor/, web/core, contrib
# modules) above a "cut" marker so they stay out of the source repo but
# get committed into the artifact pushed to Pantheon. This removes
# everything up to and including that marker.
#
# A project without the marker is left alone. A bare
# `sed -i '1,/marker/d'` deletes the whole file when the marker is
# missing, which would commit node_modules and every other ignored path
# to Pantheon. WordPress projects that commit their plugins usually have
# no marker.
set -euo pipefail

GITIGNORE="${1:-.gitignore}"
MARKER='# :::::::::::::::::::::: cut ::::::::::::::::::::::'

if [ ! -f "${GITIGNORE}" ]; then
  echo "prepare-gitignore: no ${GITIGNORE}; nothing to do."
  exit 0
fi

if ! grep -qxF -- "${MARKER}" "${GITIGNORE}"; then
  echo "prepare-gitignore: no cut marker in ${GITIGNORE}; leaving it unchanged."
  exit 0
fi

sed -i.bak "1,/^${MARKER}\$/d" "${GITIGNORE}"
rm -f "${GITIGNORE}.bak"
echo "prepare-gitignore: removed the dev-only rules above the cut marker."
