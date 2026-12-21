# Claude Contexts

Log in exactly as you normally would. Inside a project, Claude Code keeps that login for the project's Context.

If you use Claude Code for more than one employer or client, one `~/.claude` means one login, one set of settings and one session history for all of them. Switching by hand works until you forget, and then one client's code goes to another's account. Claude Contexts give each [git Context](https://github.com/GingerGraham/workbench-git/blob/main/docs/projects.md) its own Claude Code folder, chosen for you by the project you are in.

## What a Claude Context is

Claude Code keeps its login, settings, session history, MCP servers and plugins in one folder, `~/.claude` unless `CLAUDE_CONFIG_DIR` says otherwise. A Claude Context is such a folder for one git Context, at `~/.local/share/claude-contexts/<context>/`, readable only by you. When you `cd` into a project, [direnv](https://direnv.net) points `CLAUDE_CONFIG_DIR` at the folder for that project's Context, and puts it back when you leave.

Nothing else is needed. Claude Code's own `/login`, `claude auth login`, `/setup-bedrock` and `/config` write into whichever folder is set, so they write into the Context's folder. A Claude Context exists when its folder does. There is no separate list.

The Context name is the one you gave [`git-add-project`](https://github.com/GingerGraham/workbench-git/blob/main/docs/projects.md), in lower case with spaces turned into `-`. [workbench-git](https://github.com/GingerGraham/workbench-git) writes `use workbench_context <context>` into every project's `.envrc` ([how](https://github.com/GingerGraham/workbench-git/blob/main/docs/cli-contexts.md#use-workbench-context)), and this module answers it. workbench-git is not required: in an `.envrc` you write yourself, `use claude_context <context>` does the same.

Until the first Claude Context exists, nothing changes. `claude` runs as it always did.

## Setting one up

```sh
claude-add-context employer --anthropic
claude-add-context customer1 --bedrock
claude-add-context customer2 --later
```

- **`--anthropic`** is for a claude.ai (Pro, Max, Team, Enterprise) or Claude Console sign-in. In a terminal it offers to run `claude auth login` for you. `--org <uuid>` also seeds `forceLoginMethod: "claudeai"` and `forceLoginOrgUUID`, which makes Claude Code offer claude.ai sign-in only and pre-select that organization. Claude Code does not check which organization a login belongs to unless managed settings require it, so this is a convenience, not a lock.
- **`--bedrock`** is for Amazon Bedrock with an AWS CLI profile. `--aws-profile <name>` and `--region <region>` skip the questions. It seeds `CLAUDE_CODE_USE_BEDROCK`, `AWS_PROFILE` and `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` in the `env` block of the Context's `settings.json`, `AWS_REGION` only when the profile sets no region, and `awsAuthRefresh` only for SSO profiles. Seeding needs `jq`.
- **`--later`** only creates the folder. Claude Code asks how to sign in the first time you run it in the Context, including its "3rd-party platform, Amazon Bedrock" choice, and keeps the answer there.

With no option, in a terminal, it asks. With no Context name, it offers the folders in your projects folder.

`/setup-bedrock` inside Claude Code changes the profile, region and model pins afterwards.

Other commands:

| Command | What it does |
|---|---|
| `claude-context` | Shows this folder's Claude Context, provider, AWS profile and login state. |
| `claude-context-region [<region>] [--remove] [--context <context>]` | Sets the AWS region of a Bedrock Context: writes `AWS_REGION` into the `env` block of its `settings.json`. `--remove` takes it out again. With no region, shows the region in use and where it comes from. |
| `claude-context-vscode [--write] [--context <context>] [--folder <dir>]` | Gives the Claude Code extension for VS Code the project's Context, which direnv can't do for it. Prints the `claudeCode.environmentVariables` workspace setting, or with `--write` creates or extends `.vscode/settings.json`. A file with comments, or one that already sets `CLAUDE_CONFIG_DIR`, is left as it is. |
| `claude-list-contexts` | A table of every Claude Context and how it reaches Claude. |
| `claude-context-login` | Signs in the way the Context needs. See below. |
| `claude-remove-context <context>` | Asks you to type the name, signs out (which clears the macOS Keychain entry for that folder), then deletes the folder. Needs a terminal. |

## Signing in

In an Anthropic Context, `/login` and `claude auth login` work as usual, and the login is kept in the Context's folder.

In a Bedrock Context, `claude auth login` would store an Anthropic login that is never used, and that login would take over if the Bedrock settings were ever removed. So there, `claude auth login` runs `claude-context-login`, which signs in to AWS the way the profile needs. To store an Anthropic login anyway, run `command claude auth login`.

| The Context uses | `claude-context-login` does |
|---|---|
| An Anthropic account | `claude auth login`, unless already signed in |
| Bedrock, an SSO profile | `aws sso login` for the profile that holds the SSO settings: the profile itself, or the source of a role chained from one |
| Bedrock, a `credential_process` profile | Runs the process through `aws sts get-caller-identity`, in your terminal, so it can ask for input |
| Bedrock, any other profile | Checks the profile's credentials with `aws sts get-caller-identity` |
| Bedrock without a profile | Nothing: a Bedrock API key or credentials from the environment need no sign-in |
| Vertex or Foundry | Points you to that provider's own CLI |

The `claude` command is a small wrapper, defined only when you have no `claude` alias or function of your own. In a git Context that has no Claude Context, it refuses to start and names `claude-add-context <context>`, because Claude Code would otherwise use your default login. `command claude` bypasses the wrapper.

## Credential options

Every credential method Claude Code supports works in a Context. Two places hold Context-wide values: the `env` block of the Context's `settings.json` (read by Claude Code, mode 600), and `.envrc.local` in the project folder, which belongs to one Context and Provider.

Anything exported in your shell outside the project tree is removed inside it: `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_PROFILE`, the `CLAUDE_CODE_USE_*` switches, `AWS_BEARER_TOKEN_BEDROCK` and the base-URL variables. direnv puts them back when you leave. A value you set in `.envrc.local` still applies, because it is loaded after.

### Anthropic

| Credential | Where it lives | Recommended |
|---|---|---|
| claude.ai login (`/login`) | The Context's folder (the macOS Keychain, keyed to that folder) | Yes |
| Console login that creates an API key | The Context's folder | Yes |
| Console sign-in without an API key | Outside the folder, in `~/.config/anthropic`, so two Contexts do not keep theirs apart | Only with `ANTHROPIC_PROFILE`, below |
| `ANTHROPIC_API_KEY` | The `env` block of `settings.json`, or `.envrc.local` | Only from a password manager |
| `apiKeyHelper` | `settings.json`: a command that prints the key | Yes, with a password manager |

A Console sign-in without an API key is stored once for the machine. For two Contexts to use different ones, set `ANTHROPIC_PROFILE` to a profile name in the `env` block of the Context's `settings.json`, then check that `/status` shows that profile. Otherwise use the Console's "Create an API key" option, which stores the key in the Context's folder.

### Amazon Bedrock

| Credential | Where it lives | Recommended |
|---|---|---|
| An AWS profile using IAM Identity Center (SSO) | `~/.aws/config`, token cache in `~/.aws/sso/cache` | Yes |
| A profile using `credential_process` | `~/.aws/config`; the process holds the secret (aws-vault, granted, saml2aws, a password manager's helper) | Yes |
| A profile with access keys | `~/.aws/credentials` | When nothing better is available |
| `AWS_BEARER_TOKEN_BEDROCK` (a Bedrock API key) | The `env` block of `settings.json`, or `.envrc.local` | Only from a password manager |
| `awsCredentialExport` | `settings.json`: a command that prints credentials | Yes, with a password manager |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | The `env` block of `settings.json`, or `.envrc.local` | No: they sit in a file in plain text |

A password-manager helper is recommended wherever it is listed, and never required.

## AWS profiles

Profiles come from `~/.aws/config` and `~/.aws/credentials`, honouring `AWS_CONFIG_FILE` and `AWS_SHARED_CREDENTIALS_FILE`. Profile names are the whole interface: this module does not depend on any tool that manages them. [awsconfd](https://github.com/GingerGraham/awsconfd) is one way to keep per-client profile files; you do not need it.

- **SSO.** A profile with `sso_session` (or `sso_start_url`) signs in with `aws sso login`. A role profile whose `source_profile` is an SSO profile signs in through that profile; the lookup follows up to five hops.
- **`credential_process`.** Claude Code runs the process itself, with no terminal, and stops waiting after 60 seconds. If it asks for input every time, let it cache credentials, or raise `CLAUDE_CODE_AWS_CHAIN_RESOLVE_TIMEOUT_MS`. `claude-context-login` runs it in your terminal, so it can ask once.
- **Region.** Claude Code uses `AWS_REGION`, then `AWS_DEFAULT_REGION`, then the `region` on the active profile. A region from your shell or from the Context's `settings.json` therefore overrides the profile, and `/setup-bedrock` saves the region you give it as `AWS_REGION` there. A profile chained from another one needs its own `region`: the source profile's is not inherited. `claude-context` shows the region in use, where it comes from, and a note when it differs from the profile's own. To pin a Context to one region whatever your shell exports, run `claude-context-region eu-west-2` in one of its projects; `claude-context-region --remove` hands the choice back to the environment and the profile. Editing `settings.json` by hand does the same. This module leaves `AWS_REGION` and `AWS_DEFAULT_REGION` alone when you enter a project, so a value exported in your shell rc applies in every Context.
- **Keys.** Checked with `aws sts get-caller-identity`. Update them with `aws configure --profile <name>`.

## What workbench writes, and never changes afterwards

`claude-add-context` writes `settings.json` in the Context's folder only when the file has none of the keys it would add, and never changes them later. The one command that changes a key afterwards is `claude-context-region`, and only `AWS_REGION`, when you run it. Claude Code and you own the file from then on: use `/setup-bedrock` and `/config`. A second `claude-add-context` for a Context that already has Bedrock settings leaves them as they are and says so.

`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` is seeded in a Bedrock Context, so telemetry, error reports and feedback from a customer's Context do not go to Anthropic. It also stops auto-updates in that Context. The Claude Code binary is shared, so your other Contexts still update it. Remove the key if you want it otherwise.

## Limits

- **A project's own settings outrank the Context.** If `.claude/settings.json` in the folder you start Claude Code in, or a committed `.claude/settings.local.json` in the git root, sets a provider or credential key, Claude Code uses it. The `claude` wrapper names those keys before it starts, and then starts. It does not block.
- **Editors and GUI launches.** A launcher, or `command claude`, gets the Context only if it inherited `CLAUDE_CONFIG_DIR`. The Claude Code extension for VS Code doesn't read direnv: it starts Claude Code with VS Code's own environment. Run `claude-context-vscode --write` in the project to give it the Context through its `claudeCode.environmentVariables` setting (an absolute path: the extension doesn't expand `~`), then reload the window. The file holds a path under your home folder, so keep it out of the project's commits. For a Bedrock Context also turn on `claudeCode.disableLoginPrompt`, so the extension doesn't ask for an Anthropic sign-in; the provider settings themselves come from the Context's `settings.json`, which the extension reads. Alternatively open VS Code from a terminal inside the project (`direnv exec . code .`), which works only if no VS Code window is already running. The Claude Code docs don't say whether this setting can be set per workspace or whether terminal mode (`claudeCode.useTerminal`) inherits it: in terminal mode the integrated terminal's own direnv hook applies, as in any terminal.
- **Background sessions.** Claude Code's background supervisor runs once per config folder, so each Context has its own, with its own sessions.
- **direnv must be installed and hooked into your shell.** Once a Context exists, this module hooks it in if nothing else has, and warns if direnv is missing.

## Files and undoing it

| What | Owner | Notes |
|---|---|---|
| `~/.local/share/claude-contexts/<context>/` | You and Claude Code | The login, settings and session history. Remove with `claude-remove-context`. |
| `~/.config/direnv/lib/workbench-ai-context.sh` | workbench-ai | Replaced on every sync. |
| `<projects base>/<context>/<provider>/.envrc.local` | You | Never touched. |

`wb remove ai` stops the commands and the wrapper loading, and leaves the direnv file where it is. The Context folders stay in every case: they hold logins and history, so only `claude-remove-context` deletes them.

## Works with

- [workbench-git](https://github.com/GingerGraham/workbench-git): the git Contexts and the generated `.envrc` that names each project's Context. [Projects](https://github.com/GingerGraham/workbench-git/blob/main/docs/projects.md), [CLI contexts](https://github.com/GingerGraham/workbench-git/blob/main/docs/cli-contexts.md).
- [workbench-shell](https://github.com/GingerGraham/workbench-shell): installs direnv.
- [workbench-cloud](https://github.com/GingerGraham/workbench-cloud): installs the AWS CLI, with `wb tools install aws`.
