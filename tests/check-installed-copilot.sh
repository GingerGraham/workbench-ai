#!/usr/bin/env bash
# tests/check-installed-copilot.sh — workbench-ai
# installed-copilot-cli must not count the stand-in `copilot` that VS Code's
# packages link into /usr/bin.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

FAILED=0
check_no=0
ok()   { check_no=$((check_no + 1)); echo "OK:   [$check_no] $*"; }
fail() { check_no=$((check_no + 1)); echo "FAIL: [$check_no] $*"; FAILED=$((FAILED + 1)); }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-copilot.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

# The stand-in as VS Code lays it out: a link into a copilot-shim folder.
mkdir -p "${WORK}/vscode/copilot-shim" "${WORK}/standin" "${WORK}/real" "${WORK}/none"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/vscode/copilot-shim/copilot"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/real/copilot"
chmod +x "${WORK}/vscode/copilot-shim/copilot" "${WORK}/real/copilot"
ln -s "${WORK}/vscode/copilot-shim/copilot" "${WORK}/standin/copilot"

# shellcheck source=/dev/null
source "${REPO_ROOT}/shell/installers.sh"

READLINK_DIR="$(dirname "$(command -v readlink)")"

# expect <status> <label> <PATH entries...>
expect() {
    local want="$1" label="$2" rc
    shift 2
    local path="" dir
    for dir in "$@"; do
        path="${path}${dir}:"
    done
    # shellcheck disable=SC2123 # a subshell with a PATH of its own
    ( PATH="${path}${WORK}/tools"; installed-copilot-cli )
    rc=$?
    if [[ "${rc}" -eq "${want}" ]]; then
        ok "${label}: exit ${want}"
    else
        fail "${label}: expected ${want}, got ${rc}"
    fi
}

# readlink alone, so no real copilot on the host can be found.
mkdir -p "${WORK}/tools"
ln -s "${READLINK_DIR}/readlink" "${WORK}/tools/readlink"

expect 1 "VS Code's stand-in only" "${WORK}/standin"
expect 0 "the CLI only" "${WORK}/real"
expect 0 "stand-in first, CLI later on PATH" "${WORK}/standin" "${WORK}/real"
expect 1 "neither" "${WORK}/none"

echo
if [[ "${FAILED}" -eq 0 ]]; then
    echo "All ${check_no} checks passed."
    exit 0
else
    echo "${FAILED} of ${check_no} checks failed."
    exit 1
fi
