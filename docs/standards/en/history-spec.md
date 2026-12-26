# TAFFISH History Specification

This page defines the persistent format of TAFFISH history and the wrapper write contract.

## File Location

By default, native `taf` events and events from generated command wrappers
go to the same file under the active user home, even for system-installed Apps.

```text
<user-home>/logs/history.jsonl
```

Set `TAF_HISTORY_FILE` to a nonempty file path to redirect wrapper events.
Native `taf` events and `taf history` still use the default file. In particular,
`taf history --path` prints the default path and `taf history --clear` only
clears that file.

## File Format

History uses JSON Lines. Each line is a JSON object.

```json
{"id":"20260510T120000-1A2B","time":"2026-05-10T12:00:00Z","event":"exec","status":"success"}
```

Every record should be independently parseable. Append failure must not affect the main command execution.

Current wrappers and native `taf` writers prepare the complete record before acquiring an
exclusive lock on `<history-file>.lock`. They open and append to the data file while holding
that lock. `taf history --clear` uses the same lock and leaves the lock file in place.
The lock covers only history I/O. Commands can run concurrently. After five seconds of
contention the writer skips its event and the tool keeps its own exit code. Configure processes
sharing history to use the same history path on a filesystem that supports advisory locks.

Before [upgrading](../../../install/README.md#upgrade-and-removal), stop all writers
sharing each file, including background writers. Check each actual path and its adjacent
lock file. For example, `/data/team.jsonl` uses `/data/team.jsonl.lock`.

## Time And ID

`time` uses UTC:

```text
YYYY-MM-DDTHH:MM:SSZ
```

IDs written by internal Lisp code look like:

```text
<compact-time>-<pid-base36>-<process-counter-base36>
```

IDs written by wrapper shell look like:

```text
<compact-time>-<pid>
```

Both forms are intended for everyday tracing. Neither promises global uniqueness.

## Common Fields

History events may contain:

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | string | Event id. |
| `time` | string | UTC time. |
| `event` | string | Event type, for example `exec`. |
| `status` | string | `success`, `failure`, or another status. |
| `command` | string | Command or artifact name. |
| `args` | array | Argument list. |
| `cwd` | string | Current working directory. |
| `backend` | string/null | For `taf run`, the explicitly requested backend. May be absent when the environment selects it. No per-step backend choices are recorded. |
| `exit_code` | number/null | Exit code. |
| `taf_version` | string/null | TAFFISH version information. |

Null fields may be omitted. Readers must not assume that every field exists.

## Project Fields

When an event is project-related, it may contain:

| Field | Type | Source |
| --- | --- | --- |
| `project_name` | string | `[package].name`. |
| `project_kind` | string | `[package].kind`. |
| `project_version` | string | `[package].version`. |
| `project_release` | number/string | `[package].release`. |
| `project_command` | string | `[command].name`. |
| `project_root` | string | Project root or snapshot root. |
| `project_main` | string | Main TAF path. |
| `repository_url` | string/null | `[repository].url`. |
| `container_image` | string/null | `[container].image`. |

## Wrapper-Written Fields

The command wrapper produced by build writes these fields during execution:

| Field | Meaning |
| --- | --- |
| `event` | Fixed to `exec`. |
| `stage` | `compile`, `chmod`, or `run`. |
| `snapshot_root` | Project snapshot used by the wrapper. |
| `history_backend` | Fixed to `shell-wrapper`. |

The wrapper attempts to record history on compile failure, chmod failure, and after command execution.
It passes its original PID, metadata and arguments to the matching `taffish` executable through
a private pipe. After upgrading `taf` and `taffish`, run `taf build` in existing source projects
to regenerate their wrappers. Older generated scripts still use their original writer.

## Control Variables

The wrapper recognizes:

| Variable | Meaning |
| --- | --- |
| `TAF_HISTORY_MODE` | `async`, `sync`, `off`, or `0`. Defaults to `async`. |
| `TAFFISH_USER_HOME` | Default history home. |
| `TAF_HISTORY_FILE` | Overrides the wrapper's output path. An empty value selects the default. |

In `async` mode, the background writer detaches from the caller's standard streams.
Even while the writer waits for the history lock, a caller capturing stdout and stderr
can read both to EOF and receive the tool's exit status. The record can appear after
the wrapper exits. Use `sync` to wait for the write attempt before exit.

## Read Behavior

`taf history` should support:

1. Printing the history file path.
2. Reading the last N lines.
3. Matching the top-level JSON string `id` before applying `--last`. Invalid lines are skipped during filtering, and `--json` preserves each matching line.
4. Outputting raw JSONL.
5. Clearing the history file.

The human-readable summary still uses simple string matching. For reformatted records,
use `--json` to inspect the original lines. The `--id` filter parses JSON and handles
whitespace and escaped characters in IDs.

## Compatibility Requirements

History is diagnostic and traceability data. It must not become a hard dependency of the main execution path. Write failure should be swallowed as safely as possible.

The following should remain stable long-term:

1. JSONL format.
2. Basic meaning of `id`, `time`, `event`, and `status`.
3. `command`, `args`, `cwd`, and `exit_code` in `exec` events.
4. Wrapper history write failure does not affect command exit code.

