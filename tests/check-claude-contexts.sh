#!/usr/bin/env bash
# tests/check-claude-contexts.sh — workbench-ai
# Plain bash, numbered OK:/FAIL: checks (workbench-core's tests/check-*.sh
# convention). Claude Contexts (docs/claude-contexts.md): shell side under
# bash and, when installed, zsh; the direnv stdlib file under bash only
# (direnv evaluates in bash).
#
# Standalone: core's helpers are stubbed; claude and aws are stubs on PATH;
# jq is the runner's own (the sed fallback is checked with jq hidden).
#
# SC2015: '[[ cond ]] && ok || fail' is this suite's assertion idiom.
# shellcheck disable=SC2015
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CTX_SH="${REPO_ROOT}/shell/claude-context.sh"
CTX_LIB="${REPO_ROOT}/files/workbench-ai-context.sh"

FAILED=0
check_no=0
ok()   { check_no=$((check_no + 1)); echo "OK:   [$check_no] $*"; }
fail() { check_no=$((check_no + 1)); echo "FAIL: [$check_no] $*"; FAILED=$((FAILED + 1)); }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

command -v jq >/dev/null 2>&1 || { echo "SKIP: jq is not installed on this runner"; exit 0; }

STUB_BIN="${WORK}/stub-bin"
mkdir -p "${STUB_BIN}"
# claude: records how it was called and with which config folder.
# `auth status` reports signed out.
cat > "${STUB_BIN}/claude" <<EOF
#!${BASH}
printf 'CLAUDE[%s] dir=%s\n' "\$*" "\${CLAUDE_CONFIG_DIR:-default}"
[[ "\$1 \$2" == "auth status" ]] && exit 1
exit 0
EOF
# aws: four profiles. sso1 has SSO; chain is a role whose source is sso1;
# proc has a credential_process; keys1 has access keys.
cat > "${STUB_BIN}/aws" <<EOF
#!${BASH}
case "\$*" in
    "configure list-profiles") printf 'sso1\nchain\nproc\nkeys1\n' ;;
    "configure get sso_session --profile sso1") echo my-sso ;;
    "configure get source_profile --profile chain") echo sso1 ;;
    "configure get credential_process --profile proc") echo "helper export" ;;
    "configure get aws_access_key_id --profile keys1") echo AKIAEXAMPLE ;;
    "configure get region --profile sso1") echo eu-west-2 ;;
    "sso login --profile "*) echo "SSO-LOGIN \${4}" ;;
    "sts get-caller-identity --profile "*) echo "arn:aws:sts::111122223333:assumed-role/dev/\${4}" ;;
    *) exit 1 ;;
esac
EOF
chmod +x "${STUB_BIN}/claude" "${STUB_BIN}/aws"

cat > "${WORK}/driver.sh" <<'DRIVER'
log_info()  { echo "INFO $*"; }
log_warn()  { echo "WARN $*"; }
log_error() { echo "ERROR $*"; }
log_debug() { :; }
_wb_have_tty() { return 1; }
_read_prompt() { :; }
_str_lower() { printf '%s\n' "$1" | tr '[:upper:]' '[:lower:]'; }
_wb_prompt_hook_registered() { return 0; }
# shellcheck disable=SC1090
. "${CTX_SH}"
ROOT="${HOME}/.local/share/claude-contexts"
# Stand-in for direnv: what the generated .envrc's hook does.
enter() { export CLAUDE_CONFIG_DIR="${ROOT}/$1" WORKBENCH_CLAUDE_CONTEXT="$1"; }
case "$1" in
    no-contexts)
        WORKBENCH_CLAUDE_CONTEXT_MISSING=acme claude --version
        echo "RC $?"
        ;;
    add-bedrock)
        claude-add-context "Customer One" --aws-profile chain
        echo "RC $?"
        claude-add-context customer-one --bedrock --aws-profile sso1
        echo "RC2 $?"
        ;;
    add-org)
        claude-add-context employer --org 12345678-1234-1234-1234-123456789abc
        echo "RC $?"
        claude-add-context employer2 --org not-a-uuid
        echo "RC2 $?"
        ;;
    missing)
        mkdir -p "${ROOT}/employer"
        WORKBENCH_CLAUDE_CONTEXT_MISSING=other claude -p hi
        echo "RC $?"
        ;;
    bedrock-login)
        claude-add-context customer-one --aws-profile chain >/dev/null
        enter customer-one
        claude auth login
        echo "RC $?"
        ;;
    process-login)
        claude-add-context customer-one --aws-profile proc >/dev/null
        enter customer-one
        claude-context-login
        echo "RC $?"
        ;;
    anthropic-run)
        mkdir -p "${ROOT}/employer"
        enter employer
        claude auth login --sso
        echo "RC $?"
        ;;
    repo-warning)
        mkdir -p "${ROOT}/employer" "${HOME}/repo/.claude"
        printf '{\n  "env": {\n    "AWS_PROFILE": "x",\n    "ANTHROPIC_BASE_URL": "http://example.invalid"\n  },\n  "apiKeyHelper": "x"\n}\n' \
            > "${HOME}/repo/.claude/settings.json"
        git -C "${HOME}/repo" init -q
        cd "${HOME}/repo" || exit 1
        enter employer
        claude -p hi
        echo "RC $?"
        ;;
    repo-subdir-root-only)
        # Claude Code reads .claude/settings.json from the directory it
        # starts in, not the git root: a file only at the root doesn't apply.
        mkdir -p "${ROOT}/employer" "${HOME}/repo/.claude" "${HOME}/repo/sub"
        printf '{\n  "env": {\n    "AWS_PROFILE": "x"\n  }\n}\n' > "${HOME}/repo/.claude/settings.json"
        git -C "${HOME}/repo" init -q
        cd "${HOME}/repo/sub" || exit 1
        enter employer
        claude -p hi
        echo "RC $?"
        ;;
    repo-subdir-own)
        mkdir -p "${ROOT}/employer" "${HOME}/repo/.claude" "${HOME}/repo/sub/.claude"
        printf '{\n  "env": {\n    "AWS_PROFILE": "x"\n  }\n}\n' > "${HOME}/repo/sub/.claude/settings.json"
        printf '{\n  "apiKeyHelper": "x"\n}\n' > "${HOME}/repo/.claude/settings.local.json"
        git -C "${HOME}/repo" init -q
        git -C "${HOME}/repo" add .claude/settings.local.json
        cd "${HOME}/repo/sub" || exit 1
        enter employer
        claude -p hi
        echo "RC $?"
        ;;
    region-profile)
        claude-add-context customer-one --aws-profile sso1 >/dev/null
        enter customer-one
        claude-context
        ;;
    region-env-override)
        claude-add-context customer-one --aws-profile sso1 >/dev/null
        enter customer-one
        AWS_DEFAULT_REGION=us-east-1 claude-context
        ;;
    region-settings-override)
        claude-add-context customer-one --aws-profile sso1 --region us-east-1 >/dev/null
        enter customer-one
        # The seed writes AWS_REGION only when the profile has none; put one there as /setup-bedrock would.
        jq '.env.AWS_REGION = "us-east-1"' "${ROOT}/customer-one/settings.json" > "${HOME}/s.json" && mv "${HOME}/s.json" "${ROOT}/customer-one/settings.json"
        AWS_DEFAULT_REGION=eu-west-1 claude-context
        ;;
    region-cmd)
        claude-add-context customer-one --aws-profile sso1 >/dev/null
        enter customer-one
        claude-context-region
        claude-context-region eu-west-1
        echo "RC $?"
        claude-context-region us-east-1
        echo "RC2 $?"
        claude-context-region
        claude-context-region --remove
        echo "RC3 $?"
        AWS_DEFAULT_REGION=ap-southeast-2 claude-context-region
        claude-context-region --remove
        echo "RC4 $?"
        claude-context-region "eu west"
        echo "RC5 $?"
        claude-context-region eu-west-2 --remove
        echo "RC6 $?"
        ;;
    region-cmd-other)
        mkdir -p "${ROOT}/employer"
        claude-context-region eu-west-2 --context employer
        echo "RC $?"
        claude-add-context customer-two --aws-profile sso1 >/dev/null
        claude-context-region eu-west-2 --context "Customer Two"
        echo "RC2 $?"
        jq -r '.env.AWS_REGION + " " + .env.AWS_PROFILE' "${ROOT}/customer-two/settings.json"
        claude-context-region
        echo "RC3 $?"
        ;;
    vscode-print)
        claude-add-context customer-two --aws-profile sso1 >/dev/null
        enter customer-two
        claude-context-vscode
        echo "RC $?"
        claude-context-vscode --context Nope
        echo "RC2 $?"
        ;;
    vscode-write)
        claude-add-context customer-two --aws-profile sso1 >/dev/null
        enter customer-two
        mkdir -p proj/plain proj/other proj/comments proj/differs
        (cd proj/plain && claude-context-vscode --write; echo "RC $?"; claude-context-vscode --write; echo "RC2 $?")
        mkdir -p proj/other/.vscode proj/comments/.vscode proj/differs/.vscode
        printf '{\n  "editor.tabSize": 2,\n  "claudeCode.environmentVariables": [{"name": "FOO", "value": "bar"}]\n}\n' > proj/other/.vscode/settings.json
        printf '{\n  // my settings\n  "editor.tabSize": 2,\n}\n' > proj/comments/.vscode/settings.json
        printf '{"claudeCode.environmentVariables": [{"name": "CLAUDE_CONFIG_DIR", "value": "/elsewhere"}]}\n' > proj/differs/.vscode/settings.json
        (cd proj/other && claude-context-vscode --write; echo "RC3 $?")
        (cd proj/comments && claude-context-vscode --write; echo "RC4 $?")
        (cd proj/differs && claude-context-vscode --write; echo "RC5 $?")
        claude-context-vscode --write --folder proj/plain
        echo "RC6 $?"
        ;;
    remove-no-tty)
        mkdir -p "${ROOT}/employer"
        claude-remove-context employer
        echo "RC $?"
        [[ -d "${ROOT}/employer" ]] && echo "STILL-THERE"
        ;;
    sed-fallback)
        mkdir -p "${ROOT}/x"
        printf '{\n  "env": {\n    "AWS_PROFILE": "sso1",\n    "CLAUDE_CODE_USE_BEDROCK": "1"\n  }\n}\n' > "${ROOT}/x/settings.json"
        jq() { return 127; }
        command() { if [[ "$1 ${2:-}" == "-v jq" ]]; then return 1; fi; builtin command "$@"; }
        echo "PROFILE $(_wb_claude_env_value "${ROOT}/x" AWS_PROFILE)"
        echo "PROVIDER $(_wb_claude_provider "${ROOT}/x")"
        ;;
esac
DRIVER

run_driver() { # <shell> <scenario>
    local sh="$1" scenario="$2"
    rm -rf "${WORK:?}/home"
    mkdir -p "${WORK}/home"
    # shellcheck disable=SC2016  # $0/$@ are for the inner shell
    (cd "${WORK}/home" && env -i HOME="${WORK}/home" PATH="${STUB_BIN}:/usr/bin:/bin" \
        CTX_SH="${CTX_SH}" "${sh}" -c '. "$0" "$@"' "${WORK}/driver.sh" "${scenario}") >"${WORK}/out.log" 2>&1
}
show() { echo "--- output:"; cat "${WORK}/out.log"; }
has() { grep -q -- "$1" "${WORK}/out.log"; }

run_suite() { # <shell>
    local sh_name="$1" sh settings
    sh="$(command -v "${sh_name}" 2>/dev/null)"
    [[ -n "${sh}" ]] || { echo "SKIP: ${sh_name} not installed — shell checks not run under it"; return 0; }
    settings="${WORK}/home/.local/share/claude-contexts/customer-one/settings.json"

    run_driver "${sh}" no-contexts
    has 'CLAUDE\[--version\] dir=default' && has '^RC 0' \
        && ok "[${sh_name}] with no Claude Contexts, claude runs as it always did" \
        || { fail "[${sh_name}] claude changed behaviour with no Claude Contexts"; show; }

    run_driver "${sh}" add-bedrock
    [[ "$(jq -r '.env.CLAUDE_CODE_USE_BEDROCK + " " + .env.AWS_PROFILE + " " + .awsAuthRefresh' "${settings}" 2>/dev/null)" \
        == "1 chain aws sso login --profile sso1" ]] \
        && ok "[${sh_name}] --aws-profile on a role chained to SSO seeds Bedrock and refreshes through the SSO profile" \
        || { fail "[${sh_name}] wrong Bedrock seed"; show; cat "${settings}" 2>/dev/null; }
    [[ "$(jq -r '.env.AWS_REGION // "none"' "${settings}" 2>/dev/null)" == "none" ]] \
        && ok "[${sh_name}] ...no AWS_REGION: Claude Code reads the profile's" \
        || { fail "[${sh_name}] AWS_REGION written though the profile has a region"; show; }
    [[ "$(stat -c '%a' "$(dirname "${settings}")" 2>/dev/null || stat -f '%Lp' "$(dirname "${settings}")")" == "700" ]] \
        && ok "[${sh_name}] ...the Context folder is 0700" \
        || { fail "[${sh_name}] the Context folder isn't 0700"; show; }
    has '^RC2 1' && has 'already has Bedrock settings' \
        && ok "[${sh_name}] ...a second seed is refused and the file left alone" \
        || { fail "[${sh_name}] a second seed wasn't refused"; show; }

    run_driver "${sh}" add-org
    [[ "$(jq -r '.forceLoginMethod + " " + .forceLoginOrgUUID' "${WORK}/home/.local/share/claude-contexts/employer/settings.json" 2>/dev/null)" \
        == "claudeai 12345678-1234-1234-1234-123456789abc" ]] && has '^RC2 2' \
        && ok "[${sh_name}] --org pins the claude.ai organization; a non-UUID is refused" \
        || { fail "[${sh_name}] --org seed wrong"; show; }

    run_driver "${sh}" missing
    has '^RC 1' && has "claude-add-context other" && ! has 'CLAUDE\[' \
        && ok "[${sh_name}] in a git Context with no Claude Context, claude refuses and names the fix" \
        || { fail "[${sh_name}] claude started in a git Context with no Claude Context"; show; }

    run_driver "${sh}" bedrock-login
    has 'SSO-LOGIN sso1' && has 'signed in as arn:aws:sts::111122223333:assumed-role/dev/chain' && ! has 'CLAUDE\[auth login' \
        && ok "[${sh_name}] claude auth login in a Bedrock Context signs in to AWS instead" \
        || { fail "[${sh_name}] claude auth login in a Bedrock Context ran the Anthropic login"; show; }

    run_driver "${sh}" process-login
    ! has 'SSO-LOGIN' && has 'credential_process' && has 'assumed-role/dev/proc' && has 'CLAUDE_CODE_AWS_CHAIN_RESOLVE_TIMEOUT_MS' \
        && ok "[${sh_name}] a credential_process profile is run through STS, with the 60-second note" \
        || { fail "[${sh_name}] credential_process login wrong"; show; }

    run_driver "${sh}" anthropic-run
    has 'CLAUDE\[auth login --sso\] dir=.*/claude-contexts/employer' \
        && ok "[${sh_name}] claude auth login in an Anthropic Context passes through, in the Context's folder" \
        || { fail "[${sh_name}] Anthropic login didn't pass through to the Context folder"; show; }

    run_driver "${sh}" repo-warning
    has 'sets: ANTHROPIC_BASE_URL AWS_PROFILE apiKeyHelper' && has 'CLAUDE\[-p hi\]' && has '^RC 0' \
        && ok "[${sh_name}] a repo's .claude/settings.json keys are named, and claude still starts" \
        || { fail "[${sh_name}] repo settings warning wrong"; show; }

    run_driver "${sh}" repo-subdir-root-only
    ! has 'WARN' && has 'CLAUDE\[-p hi\]' \
        && ok "[${sh_name}] a repo-root .claude/settings.json is not warned about from a subdirectory (Claude Code doesn't read it there)" \
        || { fail "[${sh_name}] warned about a settings file Claude Code doesn't read from a subdirectory"; show; }

    run_driver "${sh}" repo-subdir-own
    has '^WARN .claude/settings.json is part of this project and sets: AWS_PROFILE' \
        && has '/repo/.claude/settings.local.json is part of this project and sets: apiKeyHelper' && has '^RC 0' \
        && ok "[${sh_name}] a subdirectory's own settings and the git root's committed settings.local.json are both named" \
        || { fail "[${sh_name}] subdirectory settings lookup wrong"; show; }

    run_driver "${sh}" region-profile
    has "^Region  *eu-west-2 (AWS profile 'sso1')" && ! has 'Note:' \
        && ok "[${sh_name}] claude-context shows the profile's region as the source when nothing overrides it" \
        || { fail "[${sh_name}] claude-context region (profile) wrong"; show; }

    run_driver "${sh}" region-env-override
    has '^Region  *us-east-1 (AWS_DEFAULT_REGION in your environment)' \
        && has "Note: profile 'sso1' sets eu-west-2, but AWS_DEFAULT_REGION in your environment takes priority" \
        && ok "[${sh_name}] claude-context names AWS_DEFAULT_REGION as the override of the profile's region" \
        || { fail "[${sh_name}] claude-context missed an AWS_DEFAULT_REGION override"; show; }

    run_driver "${sh}" region-settings-override
    has "^Region  *us-east-1 (AWS_REGION in this Context's settings.json)" && has 'Note: profile' \
        && ok "[${sh_name}] a region in settings.json beats the environment, and is reported with a note" \
        || { fail "[${sh_name}] settings.json region precedence wrong"; show; }

    run_driver "${sh}" region-cmd
    has "uses region eu-west-2 (AWS profile 'sso1')" && has 'now uses region eu-west-1\.' && has '^RC 0' \
        && has 'now uses region us-east-1 (was eu-west-1)' && has "uses region us-east-1 (AWS_REGION in this Context's settings.json)" \
        && has 'uses region ap-southeast-2 (AWS_DEFAULT_REGION in your environment)' \
        && has 'Removed AWS_REGION (us-east-1)' && has '^RC3 0' && has 'nothing to remove' && has '^RC4 0' \
        && ok "[${sh_name}] claude-context-region reports, sets, changes and removes AWS_REGION" \
        || { fail "[${sh_name}] claude-context-region set/change/remove wrong"; show; }
    has "doesn't look like an AWS region" && has '^RC5 2' && has 'not both' && has '^RC6 2' \
        && ok "[${sh_name}] ...a malformed region, or a region with --remove, is refused" \
        || { fail "[${sh_name}] claude-context-region accepted bad input"; show; }
    [[ "$(jq -r '.env.AWS_PROFILE + " " + .env.CLAUDE_CODE_USE_BEDROCK + " " + (.awsAuthRefresh // "")' "${settings}" 2>/dev/null)" == "sso1 1 aws sso login --profile sso1" ]] \
        && [[ "$(stat -c '%a' "${settings}" 2>/dev/null || stat -f '%Lp' "${settings}")" == "600" ]] \
        && ok "[${sh_name}] ...the other settings are untouched and the file stays 0600" \
        || { fail "[${sh_name}] claude-context-region disturbed settings.json"; show; cat "${settings}" 2>/dev/null; }

    run_driver "${sh}" region-cmd-other
    has 'uses Anthropic account or API key' && has '^RC 1' && has '^eu-west-2 sso1$' && has '^RC2 0' && has '^RC3 1' \
        && ok "[${sh_name}] claude-context-region --context names another Context, refuses a non-Bedrock one, and needs one outside a project" \
        || { fail "[${sh_name}] claude-context-region --context wrong"; show; }

    run_driver "${sh}" vscode-print
    has '"name": "CLAUDE_CONFIG_DIR", "value": ".*/claude-contexts/customer-two"' && has '^RC 0' \
        && has 'Bedrock Context: also turn on' && has "no Claude Context 'nope'" && has '^RC2 1' \
        && ok "[${sh_name}] claude-context-vscode prints the setting with an absolute path, notes Bedrock, and refuses an unknown Context" \
        || { fail "[${sh_name}] claude-context-vscode print wrong"; show; }

    run_driver "${sh}" vscode-write
    pj="${WORK}/home/proj"
    [[ "$(jq -r '.["claudeCode.environmentVariables"][0] | .name + " " + .value' "${pj}/plain/.vscode/settings.json" 2>/dev/null)" == "CLAUDE_CONFIG_DIR ${WORK}/home/.local/share/claude-contexts/customer-two" ]] \
        && has '^RC 0' && has 'already points' && has '^RC2 0' \
        && ok "[${sh_name}] claude-context-vscode --write creates .vscode/settings.json, and a second run changes nothing" \
        || { fail "[${sh_name}] claude-context-vscode --write wrong"; show; cat "${pj}/plain/.vscode/settings.json" 2>/dev/null; }
    [[ "$(jq -r '(.["claudeCode.environmentVariables"] | map(.name) | join(",")) + " " + (.["editor.tabSize"] | tostring)' "${pj}/other/.vscode/settings.json" 2>/dev/null)" == "FOO,CLAUDE_CONFIG_DIR 2" ]] \
        && has '^RC3 0' \
        && ok "[${sh_name}] ...it adds to an existing plain-JSON file and keeps its other settings" \
        || { fail "[${sh_name}] claude-context-vscode didn't merge"; show; }
    has '^RC4 1' && has 'has comments' && has '^RC5 1' && has 'already sets CLAUDE_CONFIG_DIR to /elsewhere' \
        && grep -q '// my settings' "${pj}/comments/.vscode/settings.json" \
        && grep -q '/elsewhere' "${pj}/differs/.vscode/settings.json" \
        && has '^RC6 0' \
        && ok "[${sh_name}] ...a file with comments, or one that sets another CLAUDE_CONFIG_DIR, is left alone; --folder picks the project" \
        || { fail "[${sh_name}] claude-context-vscode overwrote a user's file"; show; }

    run_driver "${sh}" remove-no-tty
    has 'needs a terminal' && has 'STILL-THERE' \
        && ok "[${sh_name}] claude-remove-context without a terminal deletes nothing" \
        || { fail "[${sh_name}] claude-remove-context ran without a terminal"; show; }

    run_driver "${sh}" sed-fallback
    has '^PROFILE sso1$' && has '^PROVIDER bedrock$' \
        && ok "[${sh_name}] without jq, settings.json is still read" \
        || { fail "[${sh_name}] the no-jq fallback failed"; show; }
}

run_suite bash
run_suite zsh

# ── direnv stdlib (bash) ────────────────────────────────────────────────────
mkdir -p "${WORK}/home/.local/share/claude-contexts/acme"
# shellcheck disable=SC2016  # the inner script is single-quoted on purpose
out="$(env -i HOME="${WORK}/home" PATH="/usr/bin:/bin" CTX_LIB="${CTX_LIB}" \
    ANTHROPIC_API_KEY=outer CLAUDE_CODE_USE_BEDROCK=1 "${BASH}" -c '
    log_status() { echo "STATUS $*"; }
    log_error()  { echo "ERROR $*"; }
    . "${CTX_LIB}"
    _wb_context_hook_claude acme
    echo "DIR=${CLAUDE_CONFIG_DIR} CTX=${WORKBENCH_CLAUDE_CONTEXT} KEY=${ANTHROPIC_API_KEY-unset} BEDROCK=${CLAUDE_CODE_USE_BEDROCK-unset}"
    unset CLAUDE_CONFIG_DIR WORKBENCH_CLAUDE_CONTEXT
    use_claude_context other
    echo "MISSING=${WORKBENCH_CLAUDE_CONTEXT_MISSING-unset} DIR=${CLAUDE_CONFIG_DIR-unset}"
    use_claude_context "../x"
    echo "RC $?"
' 2>&1)"
grep -qx "DIR=${WORK}/home/.local/share/claude-contexts/acme CTX=acme KEY=unset BEDROCK=unset" <<< "${out}" \
    && ok "the hook selects the Context folder and clears outside credentials" \
    || { fail "hook didn't select the folder or clear credentials"; printf '%s\n' "${out}"; }
grep -qx 'MISSING=other DIR=unset' <<< "${out}" \
    && ok "a git Context without a Claude Context is marked, with no folder set" \
    || { fail "missing Context not marked"; printf '%s\n' "${out}"; }
grep -qx 'RC 1' <<< "${out}" \
    && ok "use claude_context refuses a path-like name" \
    || { fail "use claude_context accepted '../x'"; printf '%s\n' "${out}"; }

echo
echo "==============================="
echo "Total OK/FAIL checks: ${check_no}, failed: ${FAILED}"
echo "==============================="
[[ "${FAILED}" -eq 0 ]]
