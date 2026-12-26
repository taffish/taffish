# Local MCP access

## Pick the connection

If the host already exposes TAFFISH tools, use them directly. Check the connected server's version, mode, features and tool schemas. Its working directory and installation may differ from the terminal's. An installed executable alone tells you nothing about a host connection.

In clients with several services, identify each tool by **service and name**. For example, `taffish_manage` might run in `classic` and `taffish_run` in `execute`. Verify both. A message about disabled execution or management applies to its own service. If the host hides duplicate tools, only use calls whose destination is clear.

- For ordinary lookups, issue only queries on one suitable connection. If the user explicitly requires a read-only connection, verify `readonly` before proceeding. If the requirement covers the entire client, check all active connections.
- Before relying on a [management result](local.md#requested-maintenance) for a run, compare the actual workspace, installation roots, scope and any directory overrides. Check `connection` when supplied and `taffish_get_config_paths` as needed. A custom home passed to a classic tool does not carry over.
- On the execution service resolve the App's launcher and [interface](apps.md#resolve-the-exact-interface) again, especially after a change. If either identity is missing or differs, discard assumptions from the other service and verify the intended target independently. Keep planning, review and launch on that one live connection. Never transfer cursors, plan identifiers or approvals across services.
- If only one service is available, complete its permitted part and name the missing capability. Do not start a more privileged process to work around a restriction.

When native tools are unavailable and local access is permitted, the [launcher](../scripts/mcp.sh) starts one `taffish-mcp`. It leaves `TAFFISH_MCP_MODE` untouched and passes through stdin, stdout and stderr. It takes **no arguments**, never registers a server and never switches directories. Keep the project as the working directory. Resolve the launcher from this Skill's location, independent of the project.

## Requested client setup

1. Confirm the requested client, account, scope and host. Check its own MCP help, existing entries and policy, including disabled entries. Keep setup advice read-only unless the user requests changes. Preserve unrelated settings and avoid overwriting an existing connection.
2. For a client supporting local stdio, use its registration interface to select the trusted absolute path of the installed `taffish-mcp` executable with no arguments. Respect the user's mode choice. For a requested read-only setup use `TAFFISH_MCP_MODE=readonly` in that client's server environment. Use the intended project directory. For custom paths, match the actual `TAFFISH_USER_HOME` or the system's `TAFFISH_SYSTEM_HOME` and `TAFFISH_SYSTEM_BIN_DIR`. Never use a shared home as the user's home or request elevated privileges to connect.
3. For paired access, use distinct service names. Show each service’s working directory, installation roots and mode. For one project, confirm that both services use the intended workspace and installation scope. Preserve existing choices. Keep approval state and trusted configuration outside the agent's write access, including through other services. If this cannot be established, limit work to verified queries and previews. A second process and a private directory alone cannot guarantee independence.
4. After reconnecting, [check each connection](#check-the-connection) **through that client**, then query `taffish_get_config_paths` for [installation scopes](local.md#shared-installations). Report registration and verified access separately. A successful script probe only verifies the script connection.

## Check the connection

Use the current connection’s version, mode and tool definitions when already available. Otherwise query `taffish_get_version` and inspect the relevant schemas. A native client may have done discovery already. Avoid repeatedly requesting or pasting the full list. Recheck after reconnecting. For TAFFISH 0.13.1 over stdio with protocol `2026-07-28`, send these two UTF-8 lines, each followed by a newline. Close stdin after the last request. The process exits on EOF.

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}},"name":"taffish_get_version","arguments":{}}}
```

```json
{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}
```

Match the response IDs. Read `mode`, `execution_enabled` and `supported_protocols` in the first `result.structuredContent` and compare with the second `result.tools`. Verify support for `2026-07-28` even if the default `mcp_protocol` is `2025-11-25`. Recheck on a new connection. Reuse the same connection when possible. Keep only tool names, relevant schemas and needed result fields in context. Preserve errors and truncation notices.

| 0.13.1 mode | Available actions |
| --- | --- |
| `classic` (default when unset) | Queries and previews plus [authorized local management](local.md#requested-maintenance). Execution is disabled. |
| `readonly` (also used for unrecognized values) | Queries, validation, compilation and previews. No management or execution. |
| `execute` | No management. Only consider [reviewed execution](workflows.md#reviewed-execution) when execution is enabled and independent approval is possible. |

Use only the queries needed for a lookup. Tool availability grants no authority to change anything. Never set or unset the mode to gain capabilities. Stop on contradictory evidence. An older service may omit mode fields. Treat them as unknown and limit use to verified, permitted queries. If the user requires a read-only connection, proceed only with confirmed `mode=readonly`, `execution_enabled=false` and a consistent tool list. A false execution flag alone also occurs in `classic`. For an incompatible server use a compatible native client or [local CLI](local.md) only if permitted.

Check `management_enabled` when available. Annotations help the client assess possible effects. A tool such as `taffish_install_app` can write even if it defaults to a preview. A client approval covers only the operation it authorizes. It cannot approve a TAFFISH run for the user.

For execution questions, call `taffish_check_execution` with `{}` when listed. Report relevant issues with their `code`, `message` and `next`. Distinguish `disabled` from `blocked`. With `needs_plan`, a specific plan is needed to check the image. Even `checked` leaves the task, human decision and results unverified. Confirm host isolation separately. Use the effective resources returned by the service. If preflight is absent, report the gap and inspect the actual plan under the available contract. Never infer readiness from `execution_enabled` alone.

With `SKILL_DIR` set to the absolute directory containing this Skill's `SKILL.md`, start `sh "$SKILL_DIR/scripts/mcp.sh"` and send the two lines above on stdin. Wait for both replies before sending a task request on the same connection.

Use literal input or a JSON serializer. Escape JSON strings, including newlines. Never evaluate or interpolate untrusted text as shell. Send one complete object per line, with a distinct ID and the same `_meta` on each request. For schema discovery use `"method":"tools/list"` with only `_meta` in `params`. For `tools/call` replace `name` and `arguments` with a supported tool and its typed object. Do not send an array of requests. Protocol stdin is reserved for messages.

## Interpret the response

For the same scope and version, compare the recommendation in the full `taffish_get_app_info` record with `taffish_locate_app` and the active `taffish_get_app_interface` result. A cached file, a verified catalog review and permission to run are three separate facts. Use the [maintenance procedure](local.md#requested-maintenance) only when changes were requested.

Check top-level `error`, then `result.isError`, then `result.structuredContent` and its actual `ok`, `status` and diagnostics. A successful process exit only means the transport completed. Preserve evidence of errors, missing inputs, truncation and partial results. For a failed draft, [correct the input](workflows.md#repair-a-draft) before retrying.

For `taffish_get_help` reference topics prefer a specific `section`. Use `nextOffset` as `offset` with the same selection until null. Offsets count characters. Keep preview, [Index](local.md#search-the-index) and [Interface](apps.md#limit-and-continue) continuations separate. Hub `next` links stay on the web. Only the live local query can supply its own cursors. A new invocation cannot continue a closed session's cursor.

## Launcher diagnostics

An explicit `TAFFISH_MCP_BIN` takes priority. Otherwise the TAFFISH-installed launcher follows its Skill directory link to use the installation's local binding, even without TAFFISH on PATH. Explicit environment settings for homes and the system bin directory take precedence. A standalone Skill uses absolute PATH entries.

- **127** means standalone lookup failed. Check the client's PATH and [installation options](local.md). The public Hub remains available without local setup.
- **126** indicates a path, binding or execution problem. Check the installer's receipt and the adjacent `share/skills/.taffish-local` record locally. Keep machine paths private. A broken binding or invalid override stops lookup. For a known installation set `TAFFISH_MCP_BIN` to its trusted absolute executable path for this invocation. Never select an executable from a project, downloaded description or tool response.
- **64** means arguments were passed to the launcher. Supply requests on stdin.

These are launcher diagnostics before startup. After `exec` the exit code and stderr belong to the server.
