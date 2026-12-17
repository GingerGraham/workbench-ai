#!/usr/bin/env bash
# ~/.config/direnv/lib/workbench-ai-context.sh
# Deployed by workbench-ai — do not edit; replaced on every sync.
# Per-project additions belong in the project's .envrc.local.
#
# direnv sources every *.sh in $XDG_CONFIG_HOME/direnv/lib/ before it
# evaluates an .envrc. This file backs:
#
#   use claude_context <context-slug>   in an .envrc you write yourself
#   _wb_context_hook_claude <slug>      run by workbench-git's
#                                       `use workbench_context`, which every
#                                       generated .envrc calls
#
# See this repo's docs/claude-contexts.md and workbench-core
# docs/decisions-log.md (Claude Contexts).
#
# NOTE: this runs in direnv's own bash, not your shell. workbench-core's
# log_* helpers aren't loaded here; log_status/log_error are direnv's.

# Hardcoded to ${HOME}, matching shell/claude-context.sh exactly. direnv
# may not see an XDG_DATA_HOME that isn't exported, and the shell side and
# this side must name the same folder (the reason workbench-git hardcodes
# ${HOME}/.config/git in its own direnv file).
_wb_claude_context_dir() {
    printf '%s\n' "${HOME}/.local/share/claude-contexts/${1}"
}

use_claude_context() {
    local ctx="${1:-}" dir
    case "${ctx}" in
        ''|-*|.*|*[!a-z0-9._-]*)
            log_error "use claude_context: usage: use claude_context <context> (a-z 0-9 . _ -)"
            return 1
            ;;
    esac
    dir="$(_wb_claude_context_dir "${ctx}")"
    if [[ ! -d "${dir}" ]]; then
        # No Claude Context for this git Context. The claude wrapper reads
        # this and, once any Claude Context exists, refuses to start here.
        export WORKBENCH_CLAUDE_CONTEXT_MISSING="${ctx}"
        return 0
    fi

    export CLAUDE_CONFIG_DIR="${dir}"
    export WORKBENCH_CLAUDE_CONTEXT="${ctx}"

    # Provider switches and credentials exported outside this tree must not
    # reach Claude Code inside it. direnv puts them back when you leave.
    # The generated .envrc sources .envrc.local after this, so a value you
    # set there still applies.
    unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_PROFILE
    unset CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_MANTLE CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY
    unset AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_BASE_URL ANTHROPIC_BEDROCK_BASE_URL
}

_wb_context_hook_claude() {
    use_claude_context "$@"
}
