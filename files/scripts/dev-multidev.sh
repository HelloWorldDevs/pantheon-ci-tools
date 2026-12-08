#!/bin/bash

set -eo pipefail

# Validate required deploy variables early.
for required in TERMINUS_TOKEN TERMINUS_SITE; do
  if [[ -z "${!required:-}" ]]; then
    echo "${required} is required."
    exit 1
  fi
done

# Authenticate with Terminus
terminus -n auth:login --machine-token="$TERMINUS_TOKEN"

# Default branch check
if [[ "$CI_BRANCH" == "$DEFAULT_BRANCH" ]]; then
  TERMINUS_ENV=dev
  echo "Deploying to Dev environment..."
else
  # JIRA_TICKET_ID and PR_NUMBER are expected to be set by a previous step (e.g., setup_vars.sh)

  # Determine environment name based on JIRA_TICKET_ID or PR_NUMBER
  if [[ -n "${JIRA_TICKET_ID:-}" ]]; then
    # Sanitize JIRA_TICKET_ID to ensure it's lowercase and meets Pantheon's requirements
    TERMINUS_ENV=$(echo "$JIRA_TICKET_ID" | tr '[:upper:]' '[:lower:]' | cut -c -11)
    echo "Using Jira Ticket ID for Multidev Environment: $TERMINUS_ENV"
  elif [[ -n "${PR_NUMBER:-}" && "$PR_NUMBER" != "0" ]]; then
    # Use PR number with prefix, ensuring it's lowercase and meets Pantheon's requirements
    TERMINUS_ENV="pr-${PR_NUMBER}"
    TERMINUS_ENV=$(echo "$TERMINUS_ENV" | tr '[:upper:]' '[:lower:]' | cut -c -11)
    echo "Using PR Number for Multidev Environment: $TERMINUS_ENV"
  else
    echo "Neither Jira Ticket ID nor valid PR Number found. Cannot determine Multidev Environment name."
    exit 1
  fi
fi

# Check if the environment exists and push or create accordingly
if [[ "$TERMINUS_ENV" == "dev" ]] || terminus env:list "$TERMINUS_SITE" --field=id | grep -q "$TERMINUS_ENV"; then
  echo "Pushing to existing environment: $TERMINUS_ENV..."
  terminus -n build:env:push "$TERMINUS_SITE.$TERMINUS_ENV" --yes
else
  echo "Creating new Multidev: $TERMINUS_ENV..."
  terminus -n build:env:create "$TERMINUS_SITE.dev" "$TERMINUS_ENV" --yes
fi

# Run the CMS's database updates and cache clear on the target environment.
run_drupal_updates() {
  local target="$1"
  echo "Drush status:"
  terminus -n drush "$target" -- status -vvv
  echo "Running database updates..."
  terminus -n drush "$target" -- updatedb -y
  echo "Clearing Drupal caches..."
  terminus -n drush "$target" -- cr
}

run_wordpress_updates() {
  local target="$1"
  echo "WP-CLI info:"
  if ! terminus -n wp "$target" -- cli info; then
    echo "Failed to run WP-CLI in ${target}. Verify WordPress is installed and the environment is healthy."
    exit 1
  fi
  echo "Running database updates..."
  if ! terminus -n wp "$target" -- core update-db; then
    echo "WordPress database update failed in ${target}."
    exit 1
  fi
  echo "Clearing WordPress caches..."
  if ! terminus -n wp "$target" -- cache flush; then
    echo "WordPress cache flush failed in ${target}."
    exit 1
  fi
}

FRAMEWORK="$(bash "$(dirname "$0")/detect_framework.sh")"
echo "Detected framework: ${FRAMEWORK}"
if [ "$FRAMEWORK" == "wordpress" ]; then
  run_wordpress_updates "$TERMINUS_SITE.$TERMINUS_ENV"
else
  run_drupal_updates "$TERMINUS_SITE.$TERMINUS_ENV"
fi

# Clear Pantheon environment cache
echo "Clearing Pantheon caches..."
terminus -n env:clear-cache "$TERMINUS_SITE.$TERMINUS_ENV"

# Set secrets (if needed)
echo "Setting secrets..."
if terminus list --format=list | grep -q '^secrets:set$'; then
  terminus -n secrets:set "$TERMINUS_SITE.$TERMINUS_ENV" token "$GITHUB_TOKEN" --file='github-secrets.json' --clear --skip-if-empty
else
  echo "Terminus secrets:set is not available (plugin missing). Skipping."
fi

# Ensure connection mode is set to git
echo "Setting connection mode to git..."
terminus connection:set "$TERMINUS_SITE.$TERMINUS_ENV" git
