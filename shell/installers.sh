#!/usr/bin/env bash
# shell/installers.sh — workbench-ai
# install-copilot-cli, install-claude-code, install-antigravity,
# install-gemini-cli, install-specify. Ported from workbench-precursor's
# lazy/installers-ai.sh and the Specify slice of lazy/installers-python.sh
# (grouped here as an AI-agentic-coding tool rather than generic Python
# tooling, per the module map §3).
#
# WORKBENCH_OS is a workbench-core Core API platform fact
# (contracts/core-api.md), replacing the precursor's DOTFILES_OS.
# _ensure_npm/_npm_global_install/_node_version_at_least come from
# workbench-core's Core API (lib/core/installers-common.sh) — not
# duplicated here. _ensure_npm's minimum-Node-version argument needs
# Core API 1.9 (see core_api in workbench.yml).

# ── GitHub Copilot CLI install ────────────────────────────────────────────────
# npm package @github/copilot — requires Node.js 22+.
install-copilot-cli() {
    log_info "Installing or updating GitHub Copilot CLI (@github/copilot)..."
    # 22 is passed so _ensure_npm won't sudo-install an older distro Node.js
    # just for the version check below to fail.
    _ensure_npm 22 || { log_error "Copilot CLI needs npm with Node.js 22+, and none could be set up. Install Node first with: wb tools install nvm (workbench-devtools), then re-run: wb tools install copilot-cli"; return 1; }

    if ! _node_version_at_least 22; then
        log_warn "Copilot CLI requires Node.js 22+. Detected: $(node --version 2>/dev/null || echo none)."
        log_warn "Get a current Node with: wb tools install nvm (workbench-devtools), then re-run: wb tools install copilot-cli"
        return 1
    fi

    _npm_global_install "@github/copilot" || { log_error "Copilot CLI install failed"; return 1; }

    if command -v copilot &>/dev/null; then
        log_info "Copilot CLI installed: $(copilot --version 2>/dev/null | head -1)"
        echo
        echo "  Launch and authenticate with your GitHub account:"
        echo "    copilot"
        echo "  Requires an active GitHub Copilot subscription."
    else
        log_warn "copilot not found in PATH after install. Restart your shell or check ~/.local/bin."
    fi
}

installed-copilot-cli() {
    local found
    while IFS= read -r found; do
        [[ -n "${found}" ]] || continue
        # VS Code's packages link /usr/bin/copilot to a stand-in that offers
        # to install the CLI. It is not the CLI.
        case "$(readlink "${found}" 2>/dev/null)" in
            */copilot-shim/copilot) continue ;;
        esac
        return 0
    done <<< "$(type -aP copilot 2>/dev/null)"
    return 1
}

# ── Claude Code install ───────────────────────────────────────────────────────
# Native installer preferred (no Node dependency, self-updating); npm fallback.
_claude_post_install() {
    if command -v claude &>/dev/null; then
        log_info "Claude Code installed: $(claude --version 2>/dev/null | head -1)"
    else
        log_info "Claude Code installed to ~/.local/bin/claude"
        log_warn "Restart your shell or add ~/.local/bin to PATH if 'claude' is not found."
    fi
    echo
    echo "  Launch and authenticate (opens a browser on first run):"
    echo "    claude"
    echo "  Requires a Claude Pro/Max plan or an Anthropic Console (API) account."
}

install-claude-code() {
    log_info "Installing or updating Claude Code..."

    case "${WORKBENCH_OS}" in
        Linux|Mac)
            if command -v curl &>/dev/null; then
                log_info "Using the native installer (no Node.js required, self-updating)..."
                local tmp_script
                if ! tmp_script="$(mktemp)"; then
                    log_warn "Claude Code: mktemp failed — skipping the native installer, falling back to npm..."
                elif _download_file_robust "https://claude.ai/install.sh" "${tmp_script}" \
                    && [[ -s "${tmp_script}" ]] \
                    && bash "${tmp_script}"; then
                    rm -f "${tmp_script}"
                    if command -v claude &>/dev/null || [[ -x "${HOME}/.local/bin/claude" ]]; then
                        _claude_post_install
                        return 0
                    fi
                    log_warn "Native installer ran but 'claude' is not on PATH yet — trying npm..."
                else
                    rm -f "${tmp_script}"
                    log_warn "Native installer failed — falling back to npm..."
                fi
            fi
            ;;
        *)
            log_warn "Unrecognised OS — attempting npm install..."
            ;;
    esac

    # 18 is passed so _ensure_npm won't sudo-install an older distro Node.js
    # just for the version check below to fail.
    _ensure_npm 18 || { log_error "Native install failed and npm with Node.js 18+ could not be set up. Install Node with: wb tools install nvm (workbench-devtools), then re-run: wb tools install claude-code"; return 1; }
    if ! _node_version_at_least 18; then
        log_warn "Claude Code (npm) requires Node.js 18+. Detected: $(node --version 2>/dev/null || echo none)."
        log_warn "Get a current Node with: wb tools install nvm (workbench-devtools), then re-run: wb tools install claude-code"
        return 1
    fi
    _npm_global_install "@anthropic-ai/claude-code" || { log_error "Claude Code npm install failed"; return 1; }
    _claude_post_install
}

installed-claude-code() {
    type -P claude &>/dev/null
}

# ── Antigravity CLI install ───────────────────────────────────────────────────
# Google's successor to Gemini CLI. Native curl-to-bash installer places the
# binary (agy) in ~/.local/bin. Config lives in ~/.gemini/ (retained from the
# Gemini CLI path for backwards compatibility).
#
# The upstream installer appends `export PATH="~/.local/bin:$PATH"` to every
# shell profile it finds — harmless here: workbench-core's rc files are
# plain stubs written once by `wb install`/`wb apply` (ARCHITECTURE.md D19),
# never a git-tracked working copy, so an appended line doesn't dirty
# anything or block the sync timer the way it would have under
# workbench-precursor's model. ~/.local/bin is already guaranteed on PATH
# by lib/loader.sh regardless (D19).

_agy_post_install() {
    if command -v agy &>/dev/null; then
        log_info "Antigravity CLI installed: $(agy --version 2>/dev/null | head -1)"
    else
        log_info "Antigravity CLI installed to ~/.local/bin/agy"
        log_warn "Restart your shell or ensure ~/.local/bin is on PATH if 'agy' is not found."
    fi
    echo
    echo "  Launch and authenticate (opens a browser on first run):"
    echo "    agy"
    echo "  Config and conversation history are stored in ~/.gemini/"
}

install-antigravity() {
    log_info "Installing or updating Antigravity CLI..."

    case "${WORKBENCH_OS}" in
        Linux|Mac)
            if ! command -v curl &>/dev/null; then
                log_error "curl is required to install Antigravity CLI. Install it via your package manager."
                return 1
            fi
            log_info "Running the upstream Antigravity CLI installer..."
            local tmp_script
            if ! tmp_script="$(mktemp)"; then
                log_error "Antigravity CLI: mktemp failed — cannot create a temp file for the install script"
                return 1
            fi
            if _download_file_robust "https://antigravity.google/cli/install.sh" "${tmp_script}" \
                && [[ -s "${tmp_script}" ]] \
                && bash "${tmp_script}"; then
                rm -f "${tmp_script}"
                if command -v agy &>/dev/null || [[ -x "${HOME}/.local/bin/agy" ]]; then
                    _agy_post_install
                    return 0
                else
                    log_error "Antigravity CLI installer script failed."
                    return 1
                fi
            else
                rm -f "${tmp_script}"
                log_error "Antigravity CLI: install script download failed or execution failed."
                return 1
            fi
            ;;
        *)
            log_error "Antigravity CLI install is only supported on Linux and macOS."
            return 1
            ;;
    esac
}

# Antigravity CLI's binary is agy.
installed-antigravity() {
    type -P agy &>/dev/null
}

# Google is deprecating Gemini CLI in favour of Antigravity CLI.
# install-gemini-cli is a real function, not an alias, so `wb tools`
# discovers it — its introspection (_extract_function_names) matches
# `install-<name>()` function definitions, never shell aliases.
install-gemini-cli() {
    install-antigravity
}

# install-gemini-cli is a thin real-function wrapper around
# install-antigravity (Google deprecated Gemini CLI in its favour) — same
# binary, same check.
installed-gemini-cli() {
    type -P agy &>/dev/null
}

# ── Specify CLI (spec-kit) install ────────────────────────────────────────────
# GitHub's spec-driven-development CLI. It ships only as a uv tool (no
# package-manager or binary release), installed straight from the spec-kit
# git repo — identical on every distro and macOS, so no branching is needed.
install-specify() {
    command -v uv &>/dev/null || { log_error "uv is required for Specify CLI. Install it first with: wb tools install uv (workbench-devtools)"; return 1; }

    log_info "Installing or updating Specify CLI (specify-cli)..."
    uv tool install specify-cli --force --from git+https://github.com/github/spec-kit.git \
        || { log_error "Specify CLI install failed"; return 1; }

    if command -v specify &>/dev/null; then
        log_info "Specify CLI installed."
        echo
        echo "  Common commands:"
        echo "    specify init          # scaffold a new Spec Kit project"
        echo "    specify self check    # check whether a newer release is available"
        echo "    specify self upgrade  # upgrade in place"
    else
        log_warn "specify not found on PATH after install. Restart your shell or check uv's tool bin dir (~/.local/bin)."
    fi
}

installed-specify() {
    type -P specify &>/dev/null
}
