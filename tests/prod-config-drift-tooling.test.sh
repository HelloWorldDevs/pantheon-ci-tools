#!/usr/bin/env bash
# Tests for the "drift tooling" step of files/github/prod-config-drift.yml.
#
# The step copies .ci/scripts/config_split from the ref the run started on into
# .drift-tools. It used to be a second actions/checkout nested in the site's
# workspace, which ran `git submodule foreach` and failed on any site whose
# history has a gitlink with no .gitmodules entry (an orphan submodule).
#
# These tests pull the step's real `run:` block out of the workflow and run it
# inside a throwaway clone that stands in for the job's workspace.
#
# Run: bash tests/prod-config-drift-tooling.test.sh
# Needs: git, python3 with PyYAML.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORKFLOW="${ROOT}/files/github/prod-config-drift.yml"
STEP_ID="drift-tools"
TOOLS_PATH=".ci/scripts/config_split"
ORPHAN_PATH="html/modules/custom/field_collection"
FAILURES=0
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILURES=$((FAILURES + 1)); }

git_quiet() { git -c user.name=test -c user.email=test@example.com -c init.defaultBranch=master "$@" >/dev/null 2>&1; }

# Prints a value from the workflow: `env <NAME>` for the job env, `run` for the
# drift-tools step's script, `uses` for the action that step uses (if any).
workflow_get() {
  python3 - "${WORKFLOW}" "${STEP_ID}" "$@" <<'PY'
import sys, yaml
path, step_id, what = sys.argv[1], sys.argv[2], sys.argv[3]
job = yaml.safe_load(open(path))["jobs"]["drift"]
if what == "env":
    print(job["env"].get(sys.argv[4], ""))
    sys.exit(0)
step = next((s for s in job["steps"] if s.get("id") == step_id), None)
if step is None:
    sys.exit(f"no step with id '{step_id}'")
print(step.get(what, ""))
PY
}

# Builds a bare "origin" whose master has the drift tooling, config, and an
# orphan gitlink (a submodule entry with no .gitmodules), plus a feature branch
# with a changed drift script. Prints the origin path.
make_origin() {
  local work="${TMP}/seed"
  git_quiet init "${work}"
  mkdir -p "${work}/${TOOLS_PATH}" "${work}/config/sync"
  echo 'echo master' > "${work}/${TOOLS_PATH}/prod-config-drift.sh"
  echo 'a: 1' > "${work}/config/sync/a.yml"
  git_quiet -C "${work}" add .
  git_quiet -C "${work}" update-index --add \
    --cacheinfo "160000,1111111111111111111111111111111111111111,${ORPHAN_PATH}"
  git_quiet -C "${work}" commit -m "master with an orphan gitlink"

  git_quiet -C "${work}" checkout -b feature
  echo 'echo feature' > "${work}/${TOOLS_PATH}/prod-config-drift.sh"
  git_quiet -C "${work}" commit -am "feature drift script"

  git_quiet -C "${work}" checkout master
  git_quiet -C "${work}" checkout -b no-tools
  git_quiet -C "${work}" rm -r "${TOOLS_PATH}"
  git_quiet -C "${work}" commit -m "drop the drift tooling"

  git_quiet clone --bare "${work}" "${TMP}/origin.git"
  echo "${TMP}/origin.git"
}

# Clones origin's master like the job's first checkout (fetch-depth: 0) and
# prints the workspace path.
make_workspace() {
  local origin="$1" name="$2"
  git_quiet clone --branch master "${origin}" "${TMP}/${name}"
  echo "${TMP}/${name}"
}

# Runs the step's script in a workspace for a given ref, as Actions would.
run_step() {
  local workspace="$1" sha="$2"
  local script="${TMP}/step.sh"
  workflow_get run > "${script}"
  (
    cd "${workspace}" || exit 1
    export GITHUB_SHA="${sha}"
    export DRIFT_TOOLS_DIR DRIFT_TOOLS_PATH
    DRIFT_TOOLS_DIR="$(workflow_get env DRIFT_TOOLS_DIR)"
    DRIFT_TOOLS_PATH="$(workflow_get env DRIFT_TOOLS_PATH)"
    bash -e "${script}"
  )
}

ORIGIN="$(make_origin)"
sha_of() { git -C "${ORIGIN}" rev-parse "$1"; }

# --- Structure -------------------------------------------------------------

if ! workflow_get run >/dev/null 2>&1; then
  fail "workflow has no step with id '${STEP_ID}'"
  echo "1 failure(s)"
  exit 1
fi

DIR="$(workflow_get env DRIFT_TOOLS_DIR)"
PTH="$(workflow_get env DRIFT_TOOLS_PATH)"
SCRIPT="$(workflow_get env DRIFT_SCRIPT)"

if [ "$(workflow_get uses)" = "" ]; then
  pass "drift tooling step does not use a nested actions/checkout"
else
  fail "drift tooling step still uses '$(workflow_get uses)'"
fi

if [ "${SCRIPT}" = "${DIR}/${PTH}/prod-config-drift.sh" ]; then
  pass "DRIFT_SCRIPT lives under DRIFT_TOOLS_DIR/DRIFT_TOOLS_PATH"
else
  fail "DRIFT_SCRIPT '${SCRIPT}' is not '${DIR}/${PTH}/prod-config-drift.sh'"
fi

# --- Behaviour -------------------------------------------------------------

# The Wave failure: a repo with an orphan gitlink.
WS="$(make_workspace "${ORIGIN}" ws-master)"
if git -C "${WS}" submodule foreach --quiet true >/dev/null 2>&1; then
  fail "fixture: expected 'git submodule foreach' to fail on the orphan gitlink"
else
  pass "fixture reproduces the orphan gitlink failure"
fi
if run_step "${WS}" "$(sha_of master)" >"${TMP}/out" 2>&1; then
  pass "step succeeds in a repo with an orphan gitlink"
else
  fail "step failed in a repo with an orphan gitlink: $(cat "${TMP}/out")"
fi
if [ "$(cat "${WS}/${SCRIPT}" 2>/dev/null)" = "echo master" ]; then
  pass "step copies the drift script from the run's ref"
else
  fail "drift script missing or wrong at ${SCRIPT}"
fi
if [ -z "$(git -C "${WS}" status --porcelain -- config)" ] && [ ! -e "${WS}/${DIR}/.git" ]; then
  pass "step leaves the workspace's config untouched and adds no nested repo"
else
  fail "step changed the workspace: $(git -C "${WS}" status --porcelain)"
fi

# `gh workflow run --ref feature`: scripts come from the branch, config from master.
WS="$(make_workspace "${ORIGIN}" ws-feature)"
if run_step "${WS}" "$(sha_of feature)" >"${TMP}/out" 2>&1 \
   && [ "$(cat "${WS}/${SCRIPT}" 2>/dev/null)" = "echo feature" ] \
   && [ "$(git -C "${WS}" rev-parse --abbrev-ref HEAD)" = "master" ]; then
  pass "dispatch from a branch uses that branch's drift script on master's checkout"
else
  fail "dispatch from a branch: $(cat "${TMP}/out")"
fi

# A re-run must not keep a stale script from an earlier extraction.
if run_step "${WS}" "$(sha_of master)" >"${TMP}/out" 2>&1 \
   && [ "$(cat "${WS}/${SCRIPT}" 2>/dev/null)" = "echo master" ]; then
  pass "step replaces tooling left by an earlier run"
else
  fail "stale tooling survived a re-run: $(cat "${TMP}/out")"
fi

# A ref without the tooling: succeed quietly so the gate step can skip.
WS="$(make_workspace "${ORIGIN}" ws-no-tools)"
if run_step "${WS}" "$(sha_of no-tools)" >"${TMP}/out" 2>&1 && [ ! -e "${WS}/${SCRIPT}" ]; then
  pass "ref without drift tooling succeeds and leaves no script for the gate"
else
  fail "ref without drift tooling: $(cat "${TMP}/out")"
fi

if [ "${FAILURES}" -ne 0 ]; then
  echo "${FAILURES} failure(s)"
  exit 1
fi
echo "All tests passed"
