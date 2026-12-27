# agent-cli adapter

Checked 27 December 2026 against the installed agent-cli 0.1.2 (`version`, `--version` and `--help` only) and its source at commit `ea277c8`. No interactive session was started for this document: launch, activity and session file behaviour come from reading the source. Verified range: 0.1.2 only, except commit messages and readiness, which follow 0.1.3 (see below).

## How it is shaped

- One native Go binary with its own terminal UI, installed by the user (Homebrew or a local build). No server, no install script, no self-update and no approval prompts, so there is no needs-input signal.
- Sessions are JSON files, one per session: `$XDG_STATE_HOME/agent-cli/sessions/<id>.json` when that variable is an absolute path, else `~/.local/state/agent-cli/sessions/<id>.json`. The folder is not split by project; the working directory is a field in the file.
- An explicit `--session-id` writes `<id>.json` at start, before the first turn, as an empty conversation. The file is saved again after every turn. A start that fails earlier (for example on a bad config) writes nothing. Without `--session-id` nothing is written before the first turn; AgentBoard always passes the id.
- A save goes through a temporary file named `<id>.*.tmp` in the same folder, then a hard link or rename. A crash in between can leave it behind.
- The rest of the state directory (profile, tool log, review snapshots, locks) is shared or per project, not per session. When the model runs on a `claude-code` provider, Claude Code keeps its own session file under `~/.claude/projects`; its id is stored inside `<id>.json`.

## Calls

| Need | Call | Behaviour |
| --- | --- | --- |
| New session | `agent-cli --session-id <uuid> [--agent=<name>] [-- "prompt"]` | The id must be a UUID and is stored lower-cased. Fails when the id is in use. The prompt is accepted only after `--` and is always sent as a message, never read as a slash command. |
| Resume | `agent-cli --resume <id>` | Works for a session that never got a prompt. It accepts a unique prefix and continues in the current directory, so AgentBoard itself enforces "never resume a worktree session in the project root". |
| Version | `agent-cli version` | Prints `0.1.2`; a local build may print `dev`. `--version` is not a flag and exits with 2. |
| Working or idle | OSC 9;4 | `ESC ] 9;4;3 BEL` at turn start and `ESC ] 9;4;0 BEL` at the end, always on, no setting needed. |

## Decisions for the adapter

1. **Runtime.** User-installed: `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, then the login-shell `PATH`, or the path set in Settings. When `version` succeeds without a number, its first non-empty line is the version, so a `dev` build counts as installed.
2. **Session identity.** `makeSessionID` is a lowercase UUID and `prepareSession` is a no-op. The id is in SQLite before the process exists. `sessionExists` checks for the file and is unknown while the sessions folder does not exist.
3. **Sessions folder.** Resolved from the login-shell environment, the same one the child process gets.
4. **Activity.** `.ptyProgress`, read by `TerminalProgressScanner` like Pi's.
5. **Deletion.** Removes `<id>.json` and nothing else, only for a UUID id. `plannedSessionRemoval` names the file so the deletion sheet shows it. A Claude Code session file made by a `claude-code` provider stays.

## Agent selection

- Settings > agent-cli > Default Agent names an agent. The preparation and migration sheets then show "Start with agent <name>", checked by default. Empty leaves the choice to agent-cli (`default_agent` in its config, else `default`).
- A checked box adds `--agent=<name>` to a new session. Resume passes nothing: the session file stores the agent and `--resume` uses it.
- Definitions are `~/.agents/agents/*.md` and `<project>/.agents/agents/*.md`. The name is the `name` frontmatter field, or the file name without `.md` when that field is missing or empty. `default` is built in.
- An unknown name makes agent-cli exit with `agent "<name>" not found` before the session file is written. The sheet warns when it finds no definition, and still allows the start.

## Commit messages and readiness

The contract for both is agent-cli's `docs/host.md`; both need agent-cli 0.1.3 or newer. The app does not check the version: an older binary fails the commit message and shows no Setup row.

- **Commit messages.** `agent-cli run --bare [--model <ref>] -- "<prompt>"`: one model call without agent-cli's system prompt, tools, session or agent-guard. There is no system prompt flag, so the instructions lead the prompt. `--` keeps a prompt starting with `-` from being parsed as a flag. Stdout is used only when the exit code is 0.
- **Model.** Settings > agent-cli > Commit Messages; empty leaves it to `default_model`. No `--cwd` is passed, so a model profile stored for the project does not apply.
- **Readiness.** `agent-cli doctor --json [--agent=<name>]`, with the Default Agent when set, in the login-shell environment the pty gets. No `--cwd`, so an agent defined only inside a project reads as not ready. Exit codes 0 and 1 carry the report; anything else, or unreadable output, shows nothing.
- **Reasons.** Rows of kind `config`, and `provider` rows of the evaluated model's provider, whose status is not `ok`. Other providers do not decide readiness. Without such a row the tab points to `agent-cli doctor`.
- **agent-guard.** Its row is not part of `ready` and is shown only when missing or broken.

## Reading the session file

`AgentCLISessionReader` reads `<id>.json` (read-only) for the summary strip, the card, Task Details, Copy Last Reply and the migration transcript.

- **Version.** A missing `version` counts as 1. A newer one is not read and is logged in the `runtime` category.
- **Summary.** `title`, `model`, `agent` (the built-in agent is stored as `default` and is not shown as a profile), `updated` and the message counts.
- **Tokens.** `usage` holds the last request of the primary agent, not session totals. It has no cache figures.
- **Reply time.** Shown when the session file carries per-message times (the `time` field, written by agent-cli builds newer than 0.1.2), otherwise it stays empty.
- **Empty fields.** Cost stays empty: the file has none.
- **Prompts.** Messages the loop adds itself (tool images, the review gate's nudge) are never saved, so every saved user message counts as a turn. A `/skill:` call is saved, and therefore shown, in its expanded form.
- **Changed files.** The `path` argument of the `write`, `edit` and `image` tool calls. Writes by shell commands and subagents are not listed, and turns on a `claude-code` provider save no tool calls.

## Limits of the first phase

- Off by default. While off it is hidden from the pickers instead of greyed out; turn it on in Settings > agent-cli.
- No chat.
- No Install or Update button.
- `make ui-test` has no fake agent-cli binary.
