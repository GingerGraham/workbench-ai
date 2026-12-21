#!/usr/bin/env bash
# shell/claude-context.sh — workbench-ai
# Claude Contexts: one Claude Code config folder per git Context, chosen by
# direnv when you cd into a project. Claude Code's own logins and setup
# (/login, claude auth login, /setup-bedrock, /config) then write into the
# Context's folder. See docs/claude-contexts.md and workbench-core
# docs/decisions-log.md (Claude Contexts).
#
# Registered at tier: tools, so it is also sourced into zsh: no `local`
# inside loops (D157), no arrays, and `function claude {` (not `claude() {`)
# so an alias named claude can't break the definition while this file is
# read. Nothing here runs a tool at shell start (D150): the start-up block
# at the end only tests a folder and `command -v`.
#
# Core API: workbench_pick (1.17), workbench_table (1.16), _read_prompt,
# _wb_have_tty, _str_lower, _wb_prompt_hook_registered (1.6). Each optional
# call is guarded with `command -v`.

# Hardcoded to ${HOME}, matching files/workbench-ai-context.sh exactly (see
# the note there).
_wb_claude_contexts_root() {
    printf '%s\n' "${HOME}/.local/share/claude-contexts"
}

# True once at least one Claude Context exists. Until then workbench-ai
# changes nothing about how `claude` runs.
_wb_claude_contexts_exist() {
    [[ -n "$(command ls -A "$(_wb_claude_contexts_root)" 2>/dev/null)" ]]
}

_wb_claude_truthy() {
    case "${1:-}" in
        1|true|TRUE|True|yes) return 0 ;;
    esac
    return 1
}

# _wb_claude_env_value <config-dir> <NAME>
# A value from the "env" block of the Context's settings.json, the file
# Claude Code writes. jq when present; otherwise a pattern that fits that
# file's layout (one "NAME": "value" pair per line).
_wb_claude_env_value() {
    local settings="${1}/settings.json" name="$2"
    [[ -f "${settings}" ]] || return 0
    if command -v jq >/dev/null 2>&1; then
        jq -r --arg n "${name}" '.env[$n] // empty' "${settings}" 2>/dev/null
        return 0
    fi
    sed -n "s/.*\"${name}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "${settings}" | head -n 1
}

# _wb_claude_provider [config-dir]
# bedrock (Invoke API or Mantle), vertex, foundry, or anthropic (an
# Anthropic account, an API key, or nothing set up yet). Reads the
# environment too, since .envrc.local may set the switch.
_wb_claude_provider() {
    local dir="${1:-${CLAUDE_CONFIG_DIR:-}}"
    if _wb_claude_truthy "${CLAUDE_CODE_USE_BEDROCK:-}" \
        || _wb_claude_truthy "${CLAUDE_CODE_USE_MANTLE:-}" \
        || _wb_claude_truthy "$(_wb_claude_env_value "${dir}" CLAUDE_CODE_USE_BEDROCK)" \
        || _wb_claude_truthy "$(_wb_claude_env_value "${dir}" CLAUDE_CODE_USE_MANTLE)"; then
        echo "bedrock"
    elif _wb_claude_truthy "${CLAUDE_CODE_USE_VERTEX:-}" \
        || _wb_claude_truthy "$(_wb_claude_env_value "${dir}" CLAUDE_CODE_USE_VERTEX)"; then
        echo "vertex"
    elif _wb_claude_truthy "${CLAUDE_CODE_USE_FOUNDRY:-}" \
        || _wb_claude_truthy "$(_wb_claude_env_value "${dir}" CLAUDE_CODE_USE_FOUNDRY)"; then
        echo "foundry"
    else
        echo "anthropic"
    fi
}

_wb_claude_provider_label() {
    case "$1" in
        bedrock) echo "Amazon Bedrock" ;;
        vertex)  echo "Google Cloud Agent Platform (Vertex)" ;;
        foundry) echo "Microsoft Foundry" ;;
        *)       echo "Anthropic account or API key" ;;
    esac
}

# The AWS profile Claude Code will use in this Context: settings.json wins
# over the environment, as it does inside Claude Code.
_wb_claude_aws_profile() {
    local profile
    profile="$(_wb_claude_env_value "${CLAUDE_CONFIG_DIR:-}" AWS_PROFILE)"
    printf '%s\n' "${profile:-${AWS_PROFILE:-}}"
}

# _wb_claude_aws_region <profile>
# The region Claude Code will use and where it comes from, as "<region>|<source>".
# Claude Code's order: AWS_REGION, AWS_DEFAULT_REGION, then the active
# profile's own region. A value in the Context's settings.json "env" block
# replaces the same variable from your shell, as it does inside Claude Code.
# Calls `aws` for the profile's region, so never run it at shell start.
_wb_claude_aws_region() {
    local profile="$1" value
    value="$(_wb_claude_env_value "${CLAUDE_CONFIG_DIR:-}" AWS_REGION)"
    if [[ -n "${value}" ]]; then echo "${value}|AWS_REGION in this Context's settings.json"; return 0; fi
    if [[ -n "${AWS_REGION:-}" ]]; then echo "${AWS_REGION}|AWS_REGION in your environment"; return 0; fi
    value="$(_wb_claude_env_value "${CLAUDE_CONFIG_DIR:-}" AWS_DEFAULT_REGION)"
    if [[ -n "${value}" ]]; then echo "${value}|AWS_DEFAULT_REGION in this Context's settings.json"; return 0; fi
    if [[ -n "${AWS_DEFAULT_REGION:-}" ]]; then echo "${AWS_DEFAULT_REGION}|AWS_DEFAULT_REGION in your environment"; return 0; fi
    if [[ -n "${profile}" ]] && command -v aws >/dev/null 2>&1; then
        value="$(aws configure get region --profile "${profile}" 2>/dev/null)"
        if [[ -n "${value}" ]]; then echo "${value}|AWS profile '${profile}'"; return 0; fi
    fi
    echo "|"
}

# ── AWS profiles ─────────────────────────────────────────────────────────────

# _wb_aws_profile_kind <profile>
# Prints one of:
#   sso <profile>   IAM Identity Center; <profile> is the one that holds the
#                   SSO settings (itself, or the source of a role chain)
#   process         credential_process (aws-vault, granted, saml2aws, a
#                   password manager's helper ...)
#   keys            access keys in the profile
#   other           anything else (aws login sessions, credential_source,
#                   instance roles)
# Follows source_profile up to five hops, as the AWS CLI does for a role
# chain. Calls `aws`, so never run it at shell start.
_wb_aws_profile_kind() {
    local profile="$1" hops=0 next=""
    while [[ "${hops}" -lt 5 ]]; do
        if aws configure get sso_session --profile "${profile}" >/dev/null 2>&1 \
            || aws configure get sso_start_url --profile "${profile}" >/dev/null 2>&1; then
            echo "sso ${profile}"
            return 0
        fi
        if aws configure get credential_process --profile "${profile}" >/dev/null 2>&1; then
            echo "process"
            return 0
        fi
        next="$(aws configure get source_profile --profile "${profile}" 2>/dev/null)"
        if [[ -z "${next}" || "${next}" == "${profile}" ]]; then
            break
        fi
        profile="${next}"
        hops=$((hops + 1))
    done
    if aws configure get aws_access_key_id --profile "${profile}" >/dev/null 2>&1; then
        echo "keys"
    else
        echo "other"
    fi
}

# _wb_aws_check_profile <profile> <kind>
# Asks STS who the profile is. stderr is left on the terminal: for a
# credential_process profile this call runs the process, which may ask for
# input (MFA, a password manager unlock).
_wb_aws_check_profile() {
    local profile="$1" kind="$2" arn
    if arn="$(aws sts get-caller-identity --profile "${profile}" --query Arn --output text)"; then
        log_info "AWS profile '${profile}' is signed in as ${arn}"
        return 0
    fi
    log_error "AWS profile '${profile}' has no working credentials (the AWS CLI's message is above)."
    case "${kind}" in
        process) log_info "Its credential_process failed. Fix or unlock what it runs, then run claude-context-login again." ;;
        keys)    log_info "Its access keys were refused. Update them with: aws configure --profile ${profile}" ;;
        sso\ *)  log_info "The IAM Identity Center sign-in didn't give it working credentials. Check its role with your AWS administrator." ;;
        *)       log_info "Sign in to '${profile}' the way you usually do, then run claude-context-login again." ;;
    esac
    return 1
}

_wb_claude_aws_login() {
    local ctx="$1" profile kind
    profile="$(_wb_claude_aws_profile)"
    if [[ -z "${profile}" ]]; then
        log_info "Context '${ctx}' uses Amazon Bedrock without a named AWS profile (a Bedrock API key, or credentials from the environment). There is nothing to sign in to."
        return 0
    fi
    if ! command -v aws >/dev/null 2>&1; then
        log_error "Context '${ctx}' uses AWS profile '${profile}', but the AWS CLI isn't installed: wb tools install aws (with workbench-cloud), or your package manager."
        return 1
    fi
    kind="$(_wb_aws_profile_kind "${profile}")"
    case "${kind}" in
        sso\ *)
            log_info "Signing in to IAM Identity Center with profile '${kind#sso }'..."
            aws sso login --profile "${kind#sso }" || return 1
            ;;
        process)
            log_info "Profile '${profile}' gets its credentials from a credential_process. Running it now; it may ask you for input..."
            ;;
    esac
    _wb_aws_check_profile "${profile}" "${kind}" || return 1
    if [[ "${kind}" == "process" ]]; then
        log_info "Claude Code runs this credential_process itself, with no terminal, and stops waiting after 60 seconds. If it asks for input every time, let it cache credentials, or raise CLAUDE_CODE_AWS_CHAIN_RESOLVE_TIMEOUT_MS."
    fi
}

# ── settings.json seeding ────────────────────────────────────────────────────
# Claude Code and the user own the Context's settings.json (D81): workbench
# adds keys only to a file that has none of the ones it would add, and never
# changes them afterwards. /setup-bedrock and /config are how they change.

_wb_claude_json_write() {
    local settings="$1" tmp
    shift
    if ! command -v jq >/dev/null 2>&1; then
        log_error "Writing ${settings} needs jq. Install jq, or set the Context up in Claude Code itself (see claude-add-context --help)."
        return 1
    fi
    tmp="$(mktemp "${settings}.XXXXXX")" || return 1
    if { if [[ -f "${settings}" ]]; then command cat "${settings}"; else printf '{}'; fi; } \
        | jq "$@" > "${tmp}" && chmod 600 "${tmp}" && command mv "${tmp}" "${settings}"; then
        return 0
    fi
    command rm -f "${tmp}"
    log_error "Couldn't write ${settings}"
    return 1
}

_wb_claude_seed_bedrock() {
    local settings="$1" profile="$2" region="$3" refresh="$4"
    if [[ -f "${settings}" ]] \
        && grep -E '"(CLAUDE_CODE_USE_BEDROCK|CLAUDE_CODE_USE_MANTLE|AWS_PROFILE|AWS_BEARER_TOKEN_BEDROCK|awsAuthRefresh|awsCredentialExport)"' "${settings}" >/dev/null; then
        log_warn "${settings} already has Bedrock settings, so they're left as they are. Change them in Claude Code with /setup-bedrock."
        return 1
    fi
    # shellcheck disable=SC2016  # $profile etc. are jq variables
    _wb_claude_json_write "${settings}" \
        --arg profile "${profile}" --arg region "${region}" --arg refresh "${refresh}" '
        .env = ((.env // {})
            + {CLAUDE_CODE_USE_BEDROCK: "1", AWS_PROFILE: $profile,
               CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: "1"}
            + (if $region == "" then {} else {AWS_REGION: $region} end))
        | if $refresh == "" then . else .awsAuthRefresh = $refresh end'
}

_wb_claude_seed_org() {
    local settings="$1" org="$2"
    if [[ -f "${settings}" ]] && grep -E '"(forceLoginMethod|forceLoginOrgUUID)"' "${settings}" >/dev/null; then
        log_warn "${settings} already sets the login method or organization, so it's left as it is."
        return 1
    fi
    # shellcheck disable=SC2016  # $org is a jq variable
    _wb_claude_json_write "${settings}" --arg org "${org}" \
        '.forceLoginMethod = "claudeai" | .forceLoginOrgUUID = $org'
}

# ── commands ─────────────────────────────────────────────────────────────────

_wb_claude_add_usage() {
    command cat <<'EOF'
Usage: claude-add-context [<context>] [--anthropic [--org <uuid>]]
                          [--bedrock [--aws-profile <name>] [--region <region>]]
                          [--later]

Creates the Claude Context for a git Context: a Claude Code config folder,
~/.local/share/claude-contexts/<context>, that direnv selects in that
Context's projects. Logins, settings and session history made there stay
with the Context.

  <context>             The git Context name, as in git-add-project. Asked
                        for (from your projects folder) when left out.
  --anthropic           Sign in with an Anthropic account: claude.ai (Pro,
                        Max, Team, Enterprise) or the Claude Console.
  --org <uuid>          Pre-select this claude.ai organization at login and
                        offer claude.ai sign-in only. Claude Code enforces an
                        organization only from managed settings.
  --bedrock             Use Amazon Bedrock with an AWS CLI profile.
  --aws-profile <name>  The profile (from ~/.aws/config). Picked from a list
                        when left out.
  --region <region>     Bedrock region, when the profile doesn't set one.
  --later               Just create the folder. Claude Code asks how to
                        sign in the first time you run it in the Context.

Without a provider option, in a terminal, it asks. Everything here can
also be done in Claude Code itself: run claude in one of the Context's
projects and choose at the login prompt, or run /setup-bedrock.
EOF
}

_wb_claude_pick_git_context() {
    local base name
    command -v git-projects-base >/dev/null 2>&1 || return 0
    command -v workbench_pick >/dev/null 2>&1 || return 0
    base="$(git-projects-base)"
    [[ -d "${base}" ]] || return 0
    {
        printf 'CONTEXT\n'
        command ls -1 "${base}" 2>/dev/null | while IFS= read -r name; do
            [[ -d "${base}/${name}" ]] && printf '%s\n' "${name}"
        done
    } | workbench_pick --prompt "Git Context for Claude Code: "
}

_wb_claude_setup_bedrock() {
    local slug="$1" dir="$2" profile="$3" region="$4" kind refresh=""
    if ! command -v aws >/dev/null 2>&1; then
        log_error "The AWS CLI isn't installed: wb tools install aws (with workbench-cloud), or your package manager."
        log_info "Or run claude in one of '${slug}'s projects and choose 3rd-party platform -> Amazon Bedrock, which also takes a Bedrock API key."
        return 1
    fi
    if [[ -z "${profile}" ]]; then
        if _wb_have_tty && command -v workbench_pick >/dev/null 2>&1; then
            profile="$( { printf 'PROFILE\n'; aws configure list-profiles 2>/dev/null; } \
                | workbench_pick --prompt "AWS profile for '${slug}': ")" || return 1
        else
            log_error "Name the profile: claude-add-context ${slug} --bedrock --aws-profile <name>"
            return 2
        fi
    fi
    # grep without -q: under pipefail, -q can stop reading early and fail
    # the pipeline with SIGPIPE (tests/check-no-echo-pipe-grep-q.sh).
    if ! aws configure list-profiles 2>/dev/null | grep -x -- "${profile}" >/dev/null; then
        log_error "There's no AWS profile '${profile}' in your AWS config. List them with: aws configure list-profiles"
        return 1
    fi
    # AWS_REGION is written only when the profile sets no region of its own:
    # Claude Code reads the profile's region itself.
    if [[ -z "${region}" ]] && [[ -z "$(aws configure get region --profile "${profile}" 2>/dev/null)" ]] && _wb_have_tty; then
        _read_prompt "Bedrock region (profile '${profile}' sets none; Enter for us-east-1): " region
    fi
    kind="$(_wb_aws_profile_kind "${profile}")"
    case "${kind}" in
        sso\ *) refresh="aws sso login --profile ${kind#sso }" ;;
    esac
    _wb_claude_seed_bedrock "${dir}/settings.json" "${profile}" "${region}" "${refresh}" || return 1

    log_info "Claude Context '${slug}' sends Claude Code's requests to Amazon Bedrock with AWS profile '${profile}'."
    echo "  Sign in:     claude-context-login   (in one of the Context's projects)"
    echo "  Pin models:  run claude there, then /setup-bedrock"
    if [[ "${kind}" == "process" ]]; then
        echo "  Note:        Claude Code runs this profile's credential_process itself, with no"
        echo "               terminal, and stops waiting after 60 seconds. If it asks for input"
        echo "               every time, let it cache credentials, or raise"
        echo "               CLAUDE_CODE_AWS_CHAIN_RESOLVE_TIMEOUT_MS."
    fi
}

claude-add-context() {
    local ctx="" provider="" profile="" region="" org="" slug dir answer
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _wb_claude_add_usage; return 0 ;;
            --anthropic) provider="anthropic"; shift ;;
            --bedrock) provider="bedrock"; shift ;;
            --later) provider="later"; shift ;;
            --aws-profile|--region|--org)
                if [[ -z "${2:-}" ]]; then
                    log_error "$1 needs a value"
                    return 2
                fi
                case "$1" in
                    --aws-profile) profile="$2"; provider="${provider:-bedrock}" ;;
                    --region) region="$2"; provider="${provider:-bedrock}" ;;
                    --org) org="$2"; provider="${provider:-anthropic}" ;;
                esac
                shift 2
                ;;
            -*)
                log_error "Unknown option: $1"
                _wb_claude_add_usage >&2
                return 2
                ;;
            *)
                if [[ -n "${ctx}" ]]; then
                    log_error "One Context at a time: '${ctx}' and '$1'"
                    return 2
                fi
                ctx="$1"
                shift
                ;;
        esac
    done

    if [[ -n "${org}" ]] && ! grep -Eix '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' <<< "${org}" >/dev/null; then
        log_error "--org takes an organization UUID (claude.ai admin settings, Organization), not '${org}'"
        return 2
    fi

    if [[ -z "${ctx}" ]]; then
        if ! _wb_have_tty; then
            log_error "Name the Context: claude-add-context <context>"
            return 2
        fi
        ctx="$(_wb_claude_pick_git_context)"
        [[ -z "${ctx}" ]] && _read_prompt "Git Context (as in git-add-project): " ctx
    fi
    # The same slug workbench-git writes into the .envrc.
    slug="$(_str_lower "${ctx}" | tr ' ' '-')"
    case "${slug}" in
        ''|-*|.*|*[!a-z0-9._-]*)
            log_error "A Context name may only use letters, digits, space, '.', '_' and '-', and not start with '-' or '.': '${ctx}'"
            return 2
            ;;
    esac

    dir="$(_wb_claude_contexts_root)/${slug}"
    if [[ -d "${dir}" && -z "${provider}" ]]; then
        log_info "Claude Context '${slug}' already exists: ${dir}"
        log_info "Change how it signs in from Claude Code (/login, /setup-bedrock) in one of its projects."
        return 0
    fi

    if [[ -z "${provider}" ]]; then
        if _wb_have_tty && command -v workbench_pick >/dev/null 2>&1; then
            provider="$(printf 'VALUE\tHOW CLAUDE CODE IS REACHED\nanthropic\tAnthropic account: claude.ai or the Claude Console\nbedrock\tAmazon Bedrock, with an AWS CLI profile\nlater\tDecide later: Claude Code asks on its first run\n' \
                | workbench_pick --prompt "Provider for '${slug}': " --hide-value)" || return 1
        else
            provider="later"
        fi
    fi

    if [[ ! -d "${dir}" ]]; then
        # umask 077: the folder holds logins and session transcripts.
        if ! ( umask 077 && mkdir -p "${dir}" ); then
            log_error "Couldn't create ${dir}"
            return 1
        fi
        log_info "Created Claude Context '${slug}': ${dir}"
    fi
    chmod 700 "${dir}"

    case "${provider}" in
        bedrock)
            _wb_claude_setup_bedrock "${slug}" "${dir}" "${profile}" "${region}" || return 1
            ;;
        anthropic)
            if [[ -n "${org}" ]]; then
                _wb_claude_seed_org "${dir}/settings.json" "${org}" \
                    && log_info "Claude Context '${slug}' signs in with claude.ai and pre-selects organization ${org}. Claude Code doesn't check the organization of a login unless managed settings require it."
            fi
            answer="n"
            _wb_have_tty && _read_prompt "Sign in to an Anthropic account for '${slug}' now? [Y/n]: " answer
            if [[ "$(_str_lower "${answer:-y}")" == "y" ]]; then
                CLAUDE_CONFIG_DIR="${dir}" command claude auth login
            else
                log_info "Sign in later from one of its projects: claude-context-login (or claude auth login, or /login)"
            fi
            ;;
        later)
            log_info "Run claude in one of '${slug}'s projects: it asks how to sign in, and keeps the answer in this Context."
            ;;
    esac

    # direnv doesn't watch for the folder appearing; re-evaluate if this
    # shell is already in the Context.
    if [[ "${WORKBENCH_CONTEXT:-}" == "${slug}" ]] && command -v direnv >/dev/null 2>&1; then
        direnv reload >/dev/null 2>&1
    fi
}

_wb_claude_login_usage() {
    command cat <<'EOF'
Usage: claude-context-login

Signs in the way this folder's Claude Context needs:
  Anthropic account      claude auth login (same options), unless already
                         signed in
  Bedrock, SSO profile   aws sso login for the profile that holds the SSO
                         settings (itself, or the source of a role chain)
  Bedrock, credential_process
                         runs the process through aws sts get-caller-identity,
                         so it can ask for input
  Bedrock, other profile checks the profile's credentials
  Bedrock, no profile    nothing to do (Bedrock API key or environment
                         credentials)

`claude auth login` in a Bedrock Context runs this instead. To store an
Anthropic login there anyway: command claude auth login
EOF
}

# shellcheck disable=SC2120  # arguments are passed on to claude auth login
claude-context-login() {
    local ctx="${WORKBENCH_CLAUDE_CONTEXT:-}" provider
    case "${1:-}" in
        -h|--help) _wb_claude_login_usage; return 0 ;;
    esac
    if [[ -z "${ctx}" ]]; then
        log_error "There's no Claude Context in this folder. cd into a project, or create one: claude-add-context <context>"
        return 1
    fi
    provider="$(_wb_claude_provider)"
    case "${provider}" in
        bedrock)
            _wb_claude_aws_login "${ctx}"
            ;;
        vertex|foundry)
            log_info "Context '${ctx}' uses $(_wb_claude_provider_label "${provider}"). Sign in with that provider's own CLI; Claude Code reads its credentials."
            ;;
        *)
            if command claude auth status >/dev/null 2>&1; then
                log_info "Context '${ctx}' is already signed in:"
                command claude auth status --text
                return 0
            fi
            if [[ ! -f "${CLAUDE_CONFIG_DIR}/settings.json" && $# -eq 0 ]]; then
                echo "Claude Context '${ctx}' isn't set up yet. Choose how it reaches Claude:"
                echo "  Anthropic account (claude.ai or Console):  claude auth login"
                echo "  Amazon Bedrock with an AWS profile:        claude-add-context ${ctx} --bedrock"
                echo "                                             (or: claude, then 3rd-party platform -> Amazon Bedrock)"
                return 0
            fi
            command claude auth login "$@"
            ;;
    esac
}

claude-context() {
    local provider profile region resolved region_src own
    case "${1:-}" in
        -h|--help)
            echo "Usage: claude-context   Shows the Claude Context for this folder and how it signs in."
            return 0
            ;;
    esac
    if [[ -z "${WORKBENCH_CLAUDE_CONTEXT:-}" ]]; then
        if [[ -n "${WORKBENCH_CLAUDE_CONTEXT_MISSING:-}" ]]; then
            echo "Git Context '${WORKBENCH_CLAUDE_CONTEXT_MISSING}' has no Claude Context. Create one: claude-add-context ${WORKBENCH_CLAUDE_CONTEXT_MISSING}"
        else
            echo "No Claude Context here: Claude Code uses ${CLAUDE_CONFIG_DIR:-~/.claude}."
        fi
        return 0
    fi
    provider="$(_wb_claude_provider)"
    printf '%-15s %s\n' "Claude Context" "${WORKBENCH_CLAUDE_CONTEXT}"
    printf '%-15s %s\n' "Config folder" "${CLAUDE_CONFIG_DIR}"
    printf '%-15s %s\n' "Provider" "$(_wb_claude_provider_label "${provider}")"
    if [[ "${provider}" == "bedrock" ]]; then
        profile="$(_wb_claude_aws_profile)"
        resolved="$(_wb_claude_aws_region "${profile}")"
        region="${resolved%%|*}"
        region_src="${resolved#*|}"
        printf '%-15s %s\n' "AWS profile" "${profile:-(none: a Bedrock API key or environment credentials)}"
        if [[ -n "${region}" ]]; then
            printf '%-15s %s\n' "Region" "${region} (${region_src})"
        else
            printf '%-15s %s\n' "Region" "(none set: Claude Code uses its default)"
        fi
        # A region from the environment or settings that differs from the
        # profile's own is the usual reason Claude Code uses a region you
        # didn't expect.
        if [[ -n "${profile}" && "${region_src}" != "AWS profile "* ]] && command -v aws >/dev/null 2>&1; then
            own="$(aws configure get region --profile "${profile}" 2>/dev/null)"
            if [[ -n "${own}" && "${own}" != "${region}" ]]; then
                printf '%-15s %s\n' "" "Note: profile '${profile}' sets ${own}, but ${region_src} takes priority. Set it for this Context: claude-context-region <region>"
            fi
        fi
        printf '%-15s %s\n' "Sign in" "claude-context-login"
    elif command claude auth status >/dev/null 2>&1; then
        printf '%-15s %s\n' "Login" "signed in (claude auth status --text for the account)"
    else
        printf '%-15s %s\n' "Login" "not signed in: claude-context-login"
    fi
}

_wb_claude_region_usage() {
    command cat <<'EOF'
Usage: claude-context-region [<region>] [--remove] [--context <context>]

Sets the AWS region Claude Code uses in a Bedrock Claude Context, by writing
AWS_REGION into the "env" block of the Context's settings.json. AWS_REGION
outranks AWS_DEFAULT_REGION and the AWS profile's own region, so it holds
however Claude Code is started. Run it inside one of the Context's projects,
or name the Context with --context.

  <region>      e.g. eu-west-2. Changes an AWS_REGION already there.
  --remove      Takes AWS_REGION out again, so the environment or the AWS
                profile's region applies.
  --context     The Claude Context to change, instead of this folder's.

With no region, shows the region in use and where it comes from. Restart
Claude Code afterwards. Model pins made with /setup-bedrock keep their own
region prefix: re-run /setup-bedrock, or set ANTHROPIC_BEDROCK_REGION_PREFIX.
Needs jq to write the file.
EOF
}

claude-context-region() {
    local ctx="${WORKBENCH_CLAUDE_CONTEXT:-}" region="" remove="" dir settings provider current profile resolved
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _wb_claude_region_usage; return 0 ;;
            --remove) remove=1; shift ;;
            -c|--context)
                if [[ -z "${2:-}" ]]; then
                    log_error "$1 needs a value"
                    return 2
                fi
                ctx="$(_str_lower "$2" | tr ' ' '-')"
                shift 2
                ;;
            -*)
                log_error "Unknown option: $1"
                _wb_claude_region_usage >&2
                return 2
                ;;
            *)
                if [[ -n "${region}" ]]; then
                    log_error "One region at a time: '${region}' and '$1'"
                    return 2
                fi
                region="$1"
                shift
                ;;
        esac
    done

    case "${ctx}" in
        '')
            log_error "There's no Claude Context in this folder. cd into a project, or name one: claude-context-region <region> --context <context>"
            return 1
            ;;
        -*|.*|*[!a-z0-9._-]*)
            log_error "Not a Context name: '${ctx}'"
            return 2
            ;;
    esac
    dir="$(_wb_claude_contexts_root)/${ctx}"
    settings="${dir}/settings.json"
    if [[ ! -d "${dir}" ]]; then
        log_error "There's no Claude Context '${ctx}'. List them: claude-list-contexts"
        return 1
    fi
    provider="$(CLAUDE_CODE_USE_BEDROCK='' CLAUDE_CODE_USE_MANTLE='' CLAUDE_CODE_USE_VERTEX='' CLAUDE_CODE_USE_FOUNDRY='' \
        _wb_claude_provider "${dir}")"
    if [[ "${provider}" != "bedrock" ]]; then
        log_error "Context '${ctx}' uses $(_wb_claude_provider_label "${provider}"). An AWS region only applies to Amazon Bedrock."
        return 1
    fi

    if [[ -z "${region}" && -z "${remove}" ]]; then
        profile="$(CLAUDE_CONFIG_DIR="${dir}" _wb_claude_aws_profile)"
        resolved="$(CLAUDE_CONFIG_DIR="${dir}" _wb_claude_aws_region "${profile}")"
        if [[ -n "${resolved%%|*}" ]]; then
            echo "Context '${ctx}' uses region ${resolved%%|*} (${resolved#*|})."
        else
            echo "Context '${ctx}' has no region set: Claude Code uses its default."
        fi
        echo "Set one: claude-context-region <region>      Remove the one in settings.json: claude-context-region --remove"
        return 0
    fi
    if [[ -n "${region}" && -n "${remove}" ]]; then
        log_error "Give a region or --remove, not both."
        return 2
    fi

    current="$(_wb_claude_env_value "${dir}" AWS_REGION)"
    if [[ -n "${remove}" ]]; then
        if [[ -z "${current}" ]]; then
            log_info "${settings} has no AWS_REGION, so there is nothing to remove."
            return 0
        fi
        # shellcheck disable=SC2016  # jq program
        _wb_claude_json_write "${settings}" 'del(.env.AWS_REGION)' || return 1
        log_info "Removed AWS_REGION (${current}) from Context '${ctx}'. Restart Claude Code to pick it up."
        return 0
    fi

    # The shape Claude Code accepts: no slash, dot or space (eu-west-2,
    # us-gov-west-1, ap-southeast-1).
    if ! grep -Ex '[a-z]{2}(-[a-z]+)+-[0-9]+' <<< "${region}" >/dev/null; then
        log_error "'${region}' doesn't look like an AWS region (for example eu-west-2)."
        return 2
    fi
    # shellcheck disable=SC2016  # $r is a jq variable
    _wb_claude_json_write "${settings}" --arg r "${region}" '.env = ((.env // {}) + {AWS_REGION: $r})' || return 1
    if [[ -n "${current}" && "${current}" != "${region}" ]]; then
        log_info "Context '${ctx}' now uses region ${region} (was ${current}). Restart Claude Code to pick it up."
    else
        log_info "Context '${ctx}' now uses region ${region}. Restart Claude Code to pick it up."
    fi
    echo "Model pins from /setup-bedrock keep their own region prefix: re-run /setup-bedrock, or set ANTHROPIC_BEDROCK_REGION_PREFIX."
}

_wb_claude_vscode_usage() {
    command cat <<'EOF'
Usage: claude-context-vscode [--write] [--context <context>] [--folder <dir>]

The Claude Code extension for VS Code doesn't read direnv: it starts Claude
Code with VS Code's own environment, so a project's Claude Context is only
used if VS Code was launched from inside it. This gives the extension the
Context directly, with a workspace setting that points CLAUDE_CONFIG_DIR at the
Context's folder.

  (no option)   Prints the setting for this folder's Context, to paste into
                the project's .vscode/settings.json.
  --write       Writes it for you: creates .vscode/settings.json in the project
                (the git root, or this folder), or adds the setting to one
                that is plain JSON. A file with comments, or one that already
                sets CLAUDE_CONFIG_DIR to something else, is left as it is and
                the setting is printed instead.
  --context     The Claude Context to use, instead of this folder's.
  --folder      The project folder to write into, instead of the git root.

The setting holds an absolute path under your home folder, so keep
.vscode/settings.json out of the project's commits (a workspace setting is
read per project, so other editors and colleagues don't need it). Reload the
VS Code window afterwards.
EOF
}

claude-context-vscode() {
    local ctx="${WORKBENCH_CLAUDE_CONTEXT:-}" write="" folder="" dir target existing tmp
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _wb_claude_vscode_usage; return 0 ;;
            --write) write=1; shift ;;
            -c|--context)
                if [[ -z "${2:-}" ]]; then
                    log_error "$1 needs a value"
                    return 2
                fi
                ctx="$(_str_lower "$2" | tr ' ' '-')"
                shift 2
                ;;
            --folder)
                if [[ -z "${2:-}" ]]; then
                    log_error "$1 needs a value"
                    return 2
                fi
                folder="$2"
                shift 2
                ;;
            *)
                log_error "Unknown option: $1"
                _wb_claude_vscode_usage >&2
                return 2
                ;;
        esac
    done

    case "${ctx}" in
        '')
            log_error "There's no Claude Context in this folder. cd into a project, or name one: claude-context-vscode --context <context>"
            return 1
            ;;
        -*|.*|*[!a-z0-9._-]*)
            log_error "Not a Context name: '${ctx}'"
            return 2
            ;;
    esac
    dir="$(_wb_claude_contexts_root)/${ctx}"
    if [[ ! -d "${dir}" ]]; then
        log_error "There's no Claude Context '${ctx}'. List them: claude-list-contexts"
        return 1
    fi
    case "${dir}" in
        *\"*|*\\*)
            log_error "The Context folder's path has a quote or backslash in it, which this command won't put in JSON: ${dir}"
            return 1
            ;;
    esac

    if [[ -z "${write}" ]]; then
        echo "Add this to the project's .vscode/settings.json (Context '${ctx}'):"
        echo
        _wb_claude_vscode_snippet "${dir}"
        echo
        echo "Or have it written: claude-context-vscode --write. Then reload the VS Code window."
        _wb_claude_vscode_provider_note "${dir}"
        return 0
    fi

    if [[ -z "${folder}" ]]; then
        if command -v git >/dev/null 2>&1; then
            folder="$(git rev-parse --show-toplevel 2>/dev/null)"
        fi
        folder="${folder:-${PWD}}"
    fi
    if [[ ! -d "${folder}" ]]; then
        log_error "There's no folder ${folder}"
        return 1
    fi
    target="${folder}/.vscode/settings.json"

    if [[ ! -f "${target}" ]]; then
        command mkdir -p "${folder}/.vscode" || return 1
        _wb_claude_vscode_snippet "${dir}" > "${target}" || return 1
        log_info "Wrote ${target}: VS Code's Claude Code uses Context '${ctx}'. Reload the VS Code window."
        log_info "It holds an absolute path under your home folder: keep it out of the project's commits."
        _wb_claude_vscode_provider_note "${dir}"
        return 0
    fi

    if ! command -v jq >/dev/null 2>&1 || ! jq -e 'type == "object"' "${target}" >/dev/null 2>&1; then
        log_warn "${target} has comments or isn't plain JSON (or jq is missing), so it's left as it is. Add this yourself:"
        echo
        _wb_claude_vscode_snippet "${dir}"
        return 1
    fi
    existing="$(jq -r '(.["claudeCode.environmentVariables"] // []) | map(select(.name == "CLAUDE_CONFIG_DIR")) | .[0].value // ""' "${target}" 2>/dev/null)"
    if [[ "${existing}" == "${dir}" ]]; then
        log_info "${target} already points VS Code's Claude Code at Context '${ctx}'."
        return 0
    elif [[ -n "${existing}" ]]; then
        log_warn "${target} already sets CLAUDE_CONFIG_DIR to ${existing}, so it's left as it is. Change it to ${dir} if that's what you want."
        return 1
    fi
    tmp="$(mktemp "${target}.XXXXXX")" || return 1
    # shellcheck disable=SC2016  # $d is a jq variable
    if jq --arg d "${dir}" '.["claudeCode.environmentVariables"] = ((.["claudeCode.environmentVariables"] // []) + [{name: "CLAUDE_CONFIG_DIR", value: $d}])' \
        "${target}" > "${tmp}" && command cat "${tmp}" > "${target}"; then
        command rm -f "${tmp}"
        log_info "Added CLAUDE_CONFIG_DIR to ${target}: VS Code's Claude Code uses Context '${ctx}'. Reload the VS Code window."
        log_info "It holds an absolute path under your home folder: keep it out of the project's commits."
        _wb_claude_vscode_provider_note "${dir}"
        return 0
    fi
    command rm -f "${tmp}"
    log_error "Couldn't write ${target}"
    return 1
}

# A Bedrock Context signs in through AWS, so the extension's own sign-in
# screen has to be switched off (a documented setting for third-party providers).
_wb_claude_vscode_provider_note() {
    local provider
    provider="$(CLAUDE_CODE_USE_BEDROCK='' CLAUDE_CODE_USE_MANTLE='' CLAUDE_CODE_USE_VERTEX='' CLAUDE_CODE_USE_FOUNDRY='' \
        _wb_claude_provider "$1")"
    if [[ "${provider}" == "bedrock" ]]; then
        echo "This is a Bedrock Context: also turn on the extension's \"Disable Login Prompt\" setting (claudeCode.disableLoginPrompt), so it doesn't ask for an Anthropic sign-in."
    fi
}

# The workspace setting, as the file's whole content: VS Code reads it with
# JSON-with-comments rules, and the value must be an absolute path.
_wb_claude_vscode_snippet() {
    printf '{\n    "claudeCode.environmentVariables": [\n        { "name": "CLAUDE_CONFIG_DIR", "value": "%s" }\n    ]\n}\n' "$1"
}

claude-list-contexts() {
    local root name provider profile rows
    root="$(_wb_claude_contexts_root)"
    if ! _wb_claude_contexts_exist; then
        log_info "No Claude Contexts yet. Create one: claude-add-context <context>"
        return 0
    fi
    rows="$(
        printf 'CONTEXT\tPROVIDER\tAWS PROFILE\tFOLDER\n'
        command ls -1 "${root}" | while IFS= read -r name; do
            [[ -d "${root}/${name}" ]] || continue
            provider="$(CLAUDE_CODE_USE_BEDROCK='' CLAUDE_CODE_USE_MANTLE='' CLAUDE_CODE_USE_VERTEX='' CLAUDE_CODE_USE_FOUNDRY='' \
                _wb_claude_provider "${root}/${name}")"
            profile="-"
            [[ "${provider}" == "bedrock" ]] && profile="$(_wb_claude_env_value "${root}/${name}" AWS_PROFILE)"
            printf '%s\t%s\t%s\t%s\n' "${name}" "$(_wb_claude_provider_label "${provider}")" "${profile:--}" "${root}/${name}"
        done
    )"
    if command -v workbench_table >/dev/null 2>&1; then
        printf '%s\n' "${rows}" | workbench_table
    elif command -v column >/dev/null 2>&1; then
        printf '%s\n' "${rows}" | column -t -s "$(printf '\t')"
    else
        printf '%s\n' "${rows}"
    fi
}

claude-remove-context() {
    local ctx="${1:-}" dir answer=""
    case "${ctx}" in
        -h|--help)
            echo "Usage: claude-remove-context <context>   Deletes a Claude Context's folder: its login, settings and session history."
            return 0
            ;;
        '')
            log_error "Name the Context: claude-remove-context <context>   (list them: claude-list-contexts)"
            return 2
            ;;
    esac
    dir="$(_wb_claude_contexts_root)/${ctx}"
    if [[ ! -d "${dir}" ]]; then
        log_error "There's no Claude Context '${ctx}'. List them: claude-list-contexts"
        return 1
    fi
    if ! _wb_have_tty; then
        log_error "claude-remove-context asks you to confirm, so it needs a terminal."
        return 1
    fi
    echo "This deletes ${dir}: Claude Context '${ctx}'s login, settings and session history."
    _read_prompt "Type the Context name to confirm: " answer
    if [[ "${answer}" != "${ctx}" ]]; then
        echo "Aborted."
        return 0
    fi
    # Signs out first, so the macOS Keychain entry tied to this folder goes
    # too. Fails harmlessly for a Bedrock Context.
    CLAUDE_CONFIG_DIR="${dir}" command claude auth logout >/dev/null 2>&1
    command rm -rf "${dir}"
    log_info "Removed Claude Context '${ctx}'."
}

# ── the claude wrapper ───────────────────────────────────────────────────────

# Keys in a repo's settings that would override the Context. Claude Code
# gives project settings priority over the Context's user settings, so the
# wrapper says so before it starts (and then starts: the repo's values apply).
_WB_CLAUDE_GUARDED_KEYS='CLAUDE_CODE_USE_[A-Z]+|ANTHROPIC_BASE_URL|ANTHROPIC_BEDROCK_BASE_URL|ANTHROPIC_BEDROCK_MANTLE_BASE_URL|ANTHROPIC_API_KEY|ANTHROPIC_AUTH_TOKEN|ANTHROPIC_PROFILE|CLAUDE_CODE_OAUTH_TOKEN|AWS_PROFILE|AWS_REGION|AWS_BEARER_TOKEN_BEDROCK|AWS_ACCESS_KEY_ID|apiKeyHelper|awsAuthRefresh|awsCredentialExport|forceLoginMethod|forceLoginOrgUUID'

_wb_claude_repo_check() {
    local root file keys seen=""
    # Claude Code reads the shared .claude/settings.json from the directory it
    # starts in, and .claude/settings.local.json from the git root (and, for
    # a file an older version left there, the starting directory too).
    root=""
    if command -v git >/dev/null 2>&1; then
        root="$(git rev-parse --show-toplevel 2>/dev/null)"
    fi
    for file in "${PWD}/.claude/settings.json" "${PWD}/.claude/settings.local.json" \
        ${root:+"${root}/.claude/settings.local.json"}; do
        [[ -f "${file}" ]] || continue
        case "${seen}" in *"|${file}|"*) continue ;; esac
        seen="${seen}|${file}|"
        # settings.local.json is normally your own, uncommitted file. Only a
        # committed one came from someone else.
        if [[ "${file}" == *.local.json ]]; then
            [[ -n "${root}" ]] || continue
            git -C "${root}" ls-files --error-unmatch "${file}" >/dev/null 2>&1 || continue
        fi
        keys="$(grep -oE "\"(${_WB_CLAUDE_GUARDED_KEYS})\"[[:space:]]*:" "${file}" \
            | tr -d '":[:blank:]' | sort -u | tr '\n' ' ')"
        [[ -n "${keys}" ]] || continue
        log_warn "${file#"${PWD}"/} is part of this project and sets: ${keys% }"
        log_warn "Claude Code gives a project's settings priority over Claude Context '${WORKBENCH_CLAUDE_CONTEXT}', so these apply in this session. claude-context shows what the Context itself uses."
    done
}

_wb_claude_run() {
    if ! _wb_claude_contexts_exist; then
        command claude "$@"
        return $?
    fi
    if [[ -z "${WORKBENCH_CLAUDE_CONTEXT:-}" && -n "${WORKBENCH_CLAUDE_CONTEXT_MISSING:-}" ]]; then
        log_error "Git Context '${WORKBENCH_CLAUDE_CONTEXT_MISSING}' has no Claude Context, so Claude Code would use your default login here."
        log_info "Create one: claude-add-context ${WORKBENCH_CLAUDE_CONTEXT_MISSING}   Run anyway: command claude"
        return 1
    fi
    if [[ -n "${WORKBENCH_CLAUDE_CONTEXT:-}" ]]; then
        if [[ "${1:-}" == "auth" && "${2:-}" == "login" ]] && [[ "$(_wb_claude_provider)" == "bedrock" ]]; then
            log_warn "Claude Context '${WORKBENCH_CLAUDE_CONTEXT}' uses Amazon Bedrock. An Anthropic login here would never be used, and would take over if the Bedrock settings were removed."
            log_info "Signing in to AWS for this Context instead. For an Anthropic login anyway: command claude auth login"
            # shellcheck disable=SC2119  # no arguments: the AWS sign-in takes none
            claude-context-login
            return $?
        fi
        _wb_claude_repo_check
    fi
    command claude "$@"
}

# A `claude` alias or function of your own is left in place (D124).
_wb_claude_clash=""
if alias claude >/dev/null 2>&1; then
    _wb_claude_clash="alias"
else
    case "$(typeset -f claude 2>/dev/null)" in
        ''|*_wb_claude_run*) ;;
        *) _wb_claude_clash="function" ;;
    esac
fi
if [[ -z "${_wb_claude_clash}" ]]; then
    function claude { _wb_claude_run "$@"; }
elif [[ -z "${_WB_CLAUDE_CLASH_WARNED:-}" ]]; then
    log_warn "ai: you already have a 'claude' ${_wb_claude_clash}, so it's left as it is: Claude Contexts still select the folder, but claude won't check the Context before it starts"
    _WB_CLAUDE_CLASH_WARNED=1
fi
unset _wb_claude_clash

# ── direnv hook ──────────────────────────────────────────────────────────────
# Claude Contexts rely on direnv. Once one exists, hook direnv into this
# shell if nothing else has (your rc file, workbench-shell, workbench-git),
# so this module works with only core installed (D83). A folder test and
# `command -v` only: nothing runs at shell start (D150).
if [[ -d "$(_wb_claude_contexts_root)" ]]; then
    if ! command -v direnv >/dev/null 2>&1; then
        log_warn "ai: Claude Contexts exist but direnv isn't installed, so Claude Code won't follow the project you're in. Install direnv with your package manager (or 'wb tools install direnv' with workbench-shell)."
    elif ! _wb_prompt_hook_registered _direnv_hook; then
        case "${WORKBENCH_SHELL:-}" in
            bash|zsh) eval "$(direnv hook "${WORKBENCH_SHELL}")" ;;
        esac
    fi
fi
