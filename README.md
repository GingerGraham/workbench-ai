# workbench-ai

Installs the command-line AI coding tools you use in a terminal, Claude Code, GitHub Copilot CLI, Antigravity and Specify, with one command each, and updates them the same way. It can also give Claude Code a separate login and settings folder for each of your git Contexts, so employer and client work stay apart.

## Why use it

- You want each tool installed and updated with the same two commands, `wb tools install <name>` and `wb tools upgrade <name>`, instead of four vendors' instructions.
- Some of these tools need Node.js or `uv`. The installers check first, and say which command gets you the missing one, instead of failing halfway.
- You use Claude Code for more than one employer or client, and want each project to use its own login, whether that is a claude.ai account or Amazon Bedrock with an AWS profile. See [Claude Contexts](#claude-contexts).
- You want to know what each installer runs before you run it. The list is below, and it says plainly that none of it is checked.

## Install

Needs [workbench-core](https://github.com/GingerGraham/workbench-core) only. Only the `full` bundle includes it, so most people add it with `wb add`.

```sh
wb add ai
```

New to workbench? Start with [Getting started](https://github.com/GingerGraham/workbench-core/blob/main/docs/guide/getting-started.md).

## Quick start

```sh
wb tools install claude-code     # Anthropic's Claude Code
wb tools install copilot-cli     # GitHub Copilot CLI
wb tools install antigravity     # Google's Antigravity CLI
wb tools install specify         # GitHub's Specify CLI
wb tools upgrade claude-code     # later: update one you already have
wb tools list --status           # which are installed
```

Each tool starts under its own command: `claude`, `copilot`, `agy` and `specify`. Running the install command again updates a tool, the same as `wb tools upgrade`.

## What it does

This module has two parts: installers for the tools below, and Claude Contexts, which keeps a Claude Code login and settings folder per git Context. The installers define no aliases and no shell functions.

### Claude Code

`wb tools install claude-code` installs Claude Code, Anthropic's coding agent for the terminal, and starts it as `claude`. It runs Anthropic's own install script, which needs no Node.js and updates itself. If the script fails, or `claude` is not on your `PATH` afterwards, or `curl` is missing, it falls back to `npm install -g @anthropic-ai/claude-code`, which needs Node.js 18 or newer. The first run of `claude` opens a browser to sign in. It needs a Claude Pro or Max plan, or an Anthropic Console account.

### GitHub Copilot CLI

`wb tools install copilot-cli` installs GitHub's Copilot in the terminal, from the npm package `@github/copilot`, and starts it as `copilot`. It needs Node.js 22 or newer and an active GitHub Copilot subscription. Run `copilot` to sign in with your GitHub account.

### Antigravity CLI

`wb tools install antigravity` installs Google's Antigravity CLI, the successor to Gemini CLI, and starts it as `agy`. It runs Google's install script, which puts `agy` in `~/.local/bin`. Its settings and conversation history are in `~/.gemini/`. Google's script can also add a line to your shell profiles that puts `~/.local/bin` on your `PATH`; the module does not control that. `wb tools install gemini-cli` is the old name and installs the same tool. This is for Linux and macOS, and `curl` is required.

### Specify CLI

`wb tools install specify` installs GitHub's Specify CLI (spec-kit), a tool for spec-driven development, and starts it as `specify`. It is installed with `uv`, straight from the `github/spec-kit` repository, and needs `uv`. Run `specify init` to scaffold a project, and `specify self check` to see whether a newer release exists.

## Claude Contexts

Claude Code keeps its login, settings and history in one folder, `~/.claude`. Claude Contexts give each [git Context](https://github.com/GingerGraham/workbench-git/blob/main/docs/projects.md) its own folder. direnv picks it when you `cd` into a project, so you log in exactly as you normally would and Claude Code keeps that login for the project's Context. Nothing changes until you create the first one.

| Command | What it does |
|---|---|
| `claude` | Wrapper, defined only when you have no `claude` alias or function of your own. Unchanged until a Context exists. In a git Context without a Claude Context it refuses and names `claude-add-context <context>` (bypass: `command claude`). In a Bedrock Context, `claude auth login` runs `claude-context-login`. Otherwise it warns about project settings that override the Context, then runs Claude Code. |
| `claude-add-context [<context>] [--anthropic [--org <uuid>]] [--bedrock [--aws-profile <name>] [--region <r>]] [--later]` | Creates the folder. In a terminal, a missing Context or provider is picked from a list. |
| `claude-context-login` | Signs in the way the Context needs: `claude auth login`, `aws sso login`, or a check of the AWS profile. |
| `claude-context` | Shows this folder's Claude Context, provider, AWS profile and login state. |
| `claude-context-region [<region>] [--remove]` | Sets (or removes) `AWS_REGION` in a Bedrock Context's `settings.json`; with no region, shows the region in use and where it comes from. |
| `claude-context-vscode [--write]` | Points the Claude Code extension for VS Code at a project's Claude Context (a workspace setting), since the extension doesn't read direnv. Prints the setting, or writes `.vscode/settings.json`. |
| `claude-list-contexts` | A table of Contexts. |
| `claude-remove-context <context>` | Asks you to type the name, signs out, then deletes the folder. Needs a terminal. |

[Claude Contexts](docs/claude-contexts.md) covers setup, every credential option and the limits.

## Requirements

- direnv, for Claude Contexts. Any install works; `wb tools install direnv` with [workbench-shell](https://github.com/GingerGraham/workbench-shell) installs it.
- `jq`, to let `claude-add-context` seed a Context's settings. Optional: without it, set the Context up in Claude Code itself.
- The AWS CLI, for Bedrock Contexts. `wb tools install aws` with [workbench-cloud](https://github.com/GingerGraham/workbench-cloud) installs it.
- Linux or macOS. Claude Code also has an npm route for other systems, and Antigravity does not.
- `curl` for the install scripts.
- Node.js, when npm is used. `wb tools install nvm` from [workbench-devtools](https://github.com/GingerGraham/workbench-devtools) installs a current one. See [Languages](https://github.com/GingerGraham/workbench-devtools/blob/main/docs/languages.md).
- `uv`, for Specify. `wb tools install uv` from workbench-devtools installs it. See [Languages](https://github.com/GingerGraham/workbench-devtools/blob/main/docs/languages.md).
- `sudo`, or `run0` where `sudo` is not available to you, only when there is no npm and the installer has to add Node.js from your package manager. It does that only when the package manager's own Node.js is new enough (22 for Copilot CLI, 18 for Claude Code's npm route). Otherwise it stops and points you to nvm. Nothing else here runs as root.

How npm is found, for the two npm routes: an `npm` on your `PATH` is used as it is. If there is none, nvm is loaded and a current LTS installed if it has no Node yet. Only then does the package manager come in. A package installed with `npm install -g` goes where npm's prefix points. When that is under `/usr` or `/opt`, it goes into `~/.local` instead, so no root is needed, and you may need `~/.local/bin` on your `PATH`.

If an installed Node.js is too old, the installer says so and stops. It does not replace it.

## What the installers check

**Nothing beyond "the download arrived and is not empty."** Each installer runs the vendor's own current install path, unpinned and without a checksum or signature check. Installers in other workbench modules pin a key or check a SHA-256. These do not, and the choice to accept that was made deliberately.

| Installer | What runs |
|---|---|
| `claude-code` | Anthropic's install script, `https://claude.ai/install.sh`, downloaded to a temporary file and run with `bash`. On failure, npm `@anthropic-ai/claude-code`, at its latest version. |
| `antigravity`, `gemini-cli` | Google's install script, `https://antigravity.google/cli/install.sh`, downloaded to a temporary file and run with `bash`. |
| `copilot-cli` | npm `@github/copilot`, at its latest version. |
| `specify` | `uv tool install` from the head of the `github/spec-kit` git repository, reinstalled every time you run it. |

If that is not acceptable on a machine, do not run these installers there. Install the tool yourself from a release you have checked.

## Files and undoing it

The install scripts and npm put each tool where their vendors choose, usually in `~/.local/bin`, and Antigravity keeps its data in `~/.gemini/`. Remove a tool the way it was installed: `npm uninstall -g <package>` for an npm install, `uv tool uninstall specify-cli` for Specify, or delete the file in `~/.local/bin` for a script install. `wb remove ai` does not uninstall any of them.

## Works with

- [workbench-git](https://github.com/GingerGraham/workbench-git): its generated `.envrc` names each project's git Context, which Claude Contexts follow. Without it, a hand-written `use claude_context <context>` in an `.envrc` does the same.
- [workbench-devtools](https://github.com/GingerGraham/workbench-devtools): installs Node.js through nvm, and `uv`, which the tools above use. See [Languages](https://github.com/GingerGraham/workbench-devtools/blob/main/docs/languages.md).

## Working on this module

See [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md) and [SECURITY.md](SECURITY.md).
