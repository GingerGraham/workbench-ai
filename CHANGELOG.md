# Changelog

All notable changes to `workbench-ai` are documented here.

## [Unreleased]

## [0.5.1] - 2026-12-28

### Fixed

- With VS Code installed, Copilot CLI is no longer reported as installed because of the stand-in `copilot` command that VS Code's packages add, so `wb tools upgrade` no longer installs a CLI you never asked for.

## [0.5.0] - 2026-12-21

### Added

- **`claude-context-vscode`** points the Claude Code extension for VS Code at a
  project's Claude Context. The extension doesn't read direnv, so it ignored
  the Context unless VS Code was launched from the project's terminal. The
  command prints the `claudeCode.environmentVariables` workspace setting that
  carries `CLAUDE_CONFIG_DIR`, or with `--write` creates `.vscode/settings.json`
  or adds the setting to a plain-JSON one. A file with comments, or one that
  already sets `CLAUDE_CONFIG_DIR`, is left as it is.

## [0.4.0] - 2026-12-17

### Added

- **Claude Contexts: Claude Code keeps a separate login, settings and session
  history per git Context.** direnv points `CLAUDE_CONFIG_DIR` at
  `~/.local/share/claude-contexts/<context>/` when you `cd` into a project, so
  `/login`, `claude auth login`, `/setup-bedrock` and `/config` work as usual
  and land in that Context's folder. New commands: `claude-add-context`,
  `claude-context-login`, `claude-context`, `claude-list-contexts` and
  `claude-remove-context`. Bedrock Contexts work with AWS CLI profiles of every
  kind (SSO, role chains, `credential_process`, keys), and every credential
  method Claude Code supports works. Nothing changes until the first Claude
  Context exists. With workbench-git 1.9 or newer a project's Context is picked
  up automatically; otherwise add `use claude_context <context>` to the
  project's `.envrc`. Needs direnv, and `jq` to seed settings.
- **`claude-context-region`** sets or removes the AWS region of a Bedrock
  Context (`AWS_REGION` in its `settings.json`), so a region exported in your
  shell, such as a machine-wide `AWS_DEFAULT_REGION`, doesn't override the one
  a client's profile needs. `claude-context` now reports the region in use, where
  it comes from, and when it overrides the profile's own.
- **A `claude` wrapper** (left alone if you have your own `claude` alias or
  function). In a git Context without a Claude Context it refuses to start and
  names the command to create one; in a Bedrock Context `claude auth login`
  signs in to AWS instead of storing an unused Anthropic login; and it names
  any provider or credential keys in the project's own `.claude` settings,
  which Claude Code ranks above the Context. `command claude` bypasses it.

### Changed

- **Needs workbench-core Core API 1.17 or newer** (for the numbered picker).

## [0.3.2] - 2026-12-08

### Changed

- Updating documentation

## [0.3.1] - 2026-11-21

### Fixed

- **Installing the Copilot CLI no longer `sudo`-installs an older Node.js
  first.** `install-copilot-cli` needs Node.js 22+. With no npm and no
  `nvm`, the shared npm helper installed the distro's `nodejs` with `sudo`
  whatever its version, and the Node.js 22 check then failed with the old
  Node.js already on the machine. The installer now tells the helper the
  minimum it needs, so nothing is installed unless the distro's Node.js
  is new enough. Otherwise it stops and points to
  `wb tools install nvm`. The npm fallback of `install-claude-code` does
  the same with a minimum of Node.js 18. Needs a `workbench-core` with
  Core API 1.9; `core_api` is now `>=1.9 <2.0`.

### Changed

- **Bug report template asks for OS family and environment separately.**
  The single "Platform" dropdown is replaced by an "Operating system"
  dropdown (Fedora/RHEL, Debian/Ubuntu, Arch, SUSE, other Linux, macOS),
  an optional distribution and version field, and an "Environment"
  dropdown (directly on the OS, container, or WSL2), so a report says
  which distro it ran on and whether that was WSL2 or a container.
- **Agent and contributor guidance covers the stale-base CHANGELOG trap
  (workbench-core D115).** `AGENTS.md`, `.github/copilot-instructions.md`,
  `CONTRIBUTING.md`, the PR template and the conventional-commits skill
  checklist now say to check, before opening a PR and before any later
  push, that a release which landed on `main` since you branched hasn't
  left your `[Unreleased]` entry inside the released section, and to look
  at the Release run after merging.

## [0.3.0] - 2026-10-27

### Added

- **Manual `workflow_dispatch` release override.** `release.yml` now
  accepts a `bump_type` (patch/minor/major) input to force a release
  through `workbench-core`'s reusable `module-release.yml`, regardless of
  what Conventional Commits since the last tag would compute — a floor,
  never a downgrade of a higher severity already pending. Manual dispatch
  only runs from `main`. See `workbench-core`'s `docs/decisions-log.md` D67.
- **README: "What these installers verify".** States that every installer
  here runs a vendor install script or an npm/uv latest version, with no
  checksum or signature check (accepted, 2026-10 decision).

### Changed

- **`core_api` requirement raised to `>=1.8 <2.0`**, the floor every
  workbench module now declares (workbench-core Core API 1.8). Hosts on an
  older workbench-core hold this release until `wb update core`.

### Fixed

- **README no longer points at `wb tools update`**, which `workbench-core`
  removed (D43). It now says `wb tools install <name>` to install a tool and
  `wb tools upgrade <name>` to update one already installed.
- **Installer messages name `wb tools install`, not `install-*`.** The
  hints to get Node or uv now say `wb tools install nvm` / `wb tools install
  uv` (both from `workbench-devtools`), and the "re-run" hints say
  `wb tools install copilot-cli` / `wb tools install claude-code`.

## [0.2.1] - 2026-09-15

### Added

- **Agent-instruction files** (`AGENTS.md`, `CLAUDE.md`,
  `.github/copilot-instructions.md`,
  `.claude/skills/conventional-commits/SKILL.md`) — ports
  `workbench-core`'s D32 agent-instruction topology to this repo. See
  `workbench-core`'s `docs/decisions-log.md` D58.
- **Repo governance files** (`.github/PULL_REQUEST_TEMPLATE.md`,
  `.github/ISSUE_TEMPLATE/{bug_report,feature_request,config}.yml`,
  `.github/CODEOWNERS`, `CONTRIBUTING.md`, `SECURITY.md`) — ports
  `workbench-core`'s D31 governance-file topology to this repo,
  piloted on `workbench-git` first. See `workbench-core`'s
  `docs/decisions-log.md` D60.

### Fixed

- **`install-claude-code` and `install-antigravity` no longer pipe their
  vendor install scripts straight into `bash`** — each now downloads to a
  temp file via `_download_file_robust`, verifies the download landed and
  is non-empty, then executes the file. Closes a `scan-patterns` CI
  finding (remote-script-execution pattern); the download-then-execute
  shape also replaces `install-antigravity`'s prior reliance on
  re-checking whether `agy` landed after an untrusted pipe.

## [0.2.0] - 2026-09-09

### Added

- Added `installed-copilot-cli`, `installed-claude-code`,
  `installed-antigravity`, `installed-gemini-cli`, `installed-specify` —
  report install status to `wb tools upgrade`/`wb tools list --status`
  (workbench-core §12 D43).

## [0.1.0] - 2026-09-09

### Added

- Initial decomposition from `workbench-precursor` (Wave C):
  `install-copilot-cli`, `install-claude-code`, `install-antigravity`,
  `install-gemini-cli`, `install-specify`.

### Fixed

- `install-gemini-cli` was a shell `alias` to `install-antigravity`, not a
  function — `wb tools`' discovery (`_extract_function_names`) matches
  `install-<name>()` function definitions only, so the alias form was
  invisible to `wb tools list`/`wb tools update`. Converted to a real
  one-line wrapper function.
- `install-antigravity` trusted `curl -fsSL … | bash`'s own exit status. In
  an interactive shell (no `pipefail`), that's `bash`'s status, not
  `curl`'s — a 404 or network failure leaves `curl -f` non-zero but `bash`
  sees empty input and exits 0, so the function could report success on a
  failed install. Now re-checks that `agy` actually landed, matching
  `install-claude-code`'s pattern.

### Changed

- `install-antigravity` drops the precursor's `_restore_managed_shell_files`
  call — that workaround reset git-tracked rc-file symlinks after the
  upstream installer script appended PATH lines to them; `workbench-core`'s
  rc files are plain stubs, never a live git working tree, so the problem
  it solved doesn't exist here.
- `WORKBENCH_OS` replaces `DOTFILES_OS`.
