# TAFFISH MCP Interface Specification

This page defines the `taffish-mcp` stdio contract for clients integrating with TAFFISH 0.13.0.

## Scope

`taffish-mcp` MAY provide these capabilities through tools, resources and prompts.

1. Version and help metadata.
2. Source/file validation, summary, and compile-to-shell operations.
3. Installed taf-app lookup, inspection, usage summary, trust/smoke metadata exposure, and invocation compile.
4. Current project check, inspection, usage summary, trust/smoke metadata exposure, compile, project creation, and local command-wrapper builds.
5. Hub search/info/list/which/update operations.
6. Config, environment, and history query operations.
7. Install/uninstall helpers that default to dry-run and allow explicit local changes.
8. Offline queries against the installed App description and typed invocation previews.
9. Explicitly enabled submission of individually approved, isolated plans and receipt queries.

The following operations remain outside the tool API.

1. Arbitrary host shell execution.
2. Direct `taf run`.
3. `taf publish`.
4. Container image build, push, or registry mutation.
5. Any operation that silently overwrites user files without an explicit force-like argument.

## Transport

Use newline-delimited JSON-RPC 2.0 over stdio. The existing `initialize` path
negotiates `2025-11-25` (default), `2025-06-18`, `2025-03-26` or `2024-11-05`.
For `2026-07-28`, use `server/discover` and send
`io.modelcontextprotocol/protocolVersion` and
`io.modelcontextprotocol/clientCapabilities` in each request's `params._meta`.
Send one request at a time on this path. Modern requests reject batches.
Completed [discovery, list and resource read responses](https://modelcontextprotocol.io/specification/2026-07-28/server/utilities/caching)
set `ttlMs` to 0 and `cacheScope` to `private`. These fields do not change legacy replies.
Notifications MUST NOT invoke tools. A `notifications/cancelled` message
with a matching `requestId` requests cancellation of an active run. Check
the receipt to determine its outcome.

`stdout` is reserved for MCP protocol messages. Diagnostic logs should go to `stderr` so they do not corrupt JSON-RPC framing.

## Tool Naming

Tool names MUST use the `taffish_` prefix.

Names should be descriptive and stable. If a tool is renamed, the old name should either remain as an alias until a documented removal point, or the change should be treated as an MCP interface breaking change.

Recommended domains:

| Domain | Examples |
| --- | --- |
| compiler | `taffish_validate_source`, `taffish_compile_file` |
| taf-app | `taffish_inspect_app`, `taffish_compile_app_invocation` |
| invocation | `taffish_get_app_interface`, `taffish_plan_invocation`, `taffish_run_plan`, `taffish_get_run_result` |
| project | `taffish_check_project`, `taffish_compile_project` |
| Hub | `taffish_search_apps`, `taffish_install_app` |
| system | `taffish_check_environment`, `taffish_get_config` |

## Local Writes And Dry-Run Defaults

The process selects `TAFFISH_MCP_MODE`. Discovery and dispatch MUST enforce
the same mode. Clients cannot change it with tool arguments.

| Mode | Management tools below | Inspection, compilation and planning | Run and result tools |
| --- | --- | --- | --- |
| `classic` (default) | Enabled | Enabled | Disabled |
| `readonly` or unknown value | Disabled | Enabled | Disabled |
| `execute` | Disabled | Enabled | Require a configured local runner |

The five management tools retain their existing local effects in `classic`.
Only this mode advertises and accepts `userHome` and `systemHome` overrides
on tools that support them.

| Tool | Local effect |
| --- | --- |
| `taffish_update_index` | Updates the local Index. Set `syncInterfaceCatalog: true` to also sync the interface catalog. The default is false. |
| `taffish_create_project` | Creates project files under the server's current working directory. |
| `taffish_build_project` | Builds the project's command wrapper and frozen source snapshot; it does not build images or run the project. |
| `taffish_install_app` | Defaults to `dryRun: true`; explicit `dryRun: false` installs local apps and, unless disabled, their dependencies. |
| `taffish_uninstall_app` | Defaults to `dryRun: true`; explicit `dryRun: false` removes the selected local installs. |

`taffish_plan_install_all`, `taffish_plan_upgrade`, and `taffish_plan_prune`
remain planning tools and do not perform their proposed changes. These tools
are distinct from the explicit install/uninstall helpers. Creating a Dockerfile
or image workflow does not execute that workflow or build a container image.
Clients must distinguish preview results from writes and obtain authorization
appropriate to the user's requested task before invoking a write tool.

`taf install --repair` remains a separately authorized CLI operation. An
Index or catalog update MUST NOT implicitly repair installed Apps.

## Installed interface and invocation plans

1. `taffish_get_app_interface` requires `target` and accepts a full `version`
   including `-rN` and `scope` (`user` by default, or `system`). It checks the
   installed version, receipt, launcher, frozen snapshot and active description.
   It MUST NOT fetch an Index, write files or use a neighboring version.
   Read `reason` on unavailable or invalid evidence. Resolve ambiguous targets
   explicitly before continuing. For `reason=interface`, look for `issue`,
   `location` and `detail` to locate a description error.
2. Select an `entry`, then a `scenario` for examples, rules and expected results
   or a `parameter` for its full definition. Only a declared `#main` can serve
   as the default in `help-v1`. When `explicitEntryRequired=true`, select an
   entry explicitly. Never infer the first entry. `query` filters entry or parameter
   lists. Keep the original `target`, version, scope, selection, filter, limit and
   `interfaceSha256` when continuing with `nextOffset` as `offset`.
   The digest is required for positive offsets. `limit` accepts 1–30 and
   defaults to 10. For `help-v1` also return `nextCursor` as `cursor` within
   the same session. Each first request gets a distinct `queryId`. Send it back
   with the cursor to check that both belong to the same query. Cursor-only
   continuations remain valid. Restart if the handle expires. Keep the same
   `slot` and `trail`. A changed query, digest or provenance requires a fresh
   query without `queryId`, `cursor` or `offset`. For a `fragment`, concatenate the ordered parts for the current page,
   verify `frameSha256` over those UTF-8 bytes, then parse. Continue at the next
   offset until `nextCursor` is null. A fragment alone is incomplete.
3. `taffish_plan_invocation` with `kind: "app"` uses the returned `appRef`,
   `scope`, `interfaceSha256`, `entry`, scenario key as `scenario`, and a
   `values` object keyed by declared input IDs. Omit unspecified inputs.
   The planner checks supported help-v1 bindings and both
   native and scenario conditions. It MUST NOT execute description code,
   infer flags from prose, or silently supply examples. Explicit zero and
   false values retain their types. A list of visible parameters alone
   cannot determine required fields. Empty CWL outputs permit other file or
   stream effects.
   Inspect `assessment` (under `binding` for a bound preview) for effective
   inputs, exact number tokens, unmet rules, missing resources, conditional
   results and risks. Logical words do not guarantee shell transport. Optional
   `context` fields (`stdin`, `available`, `occupied`, `pendingIndex`, `complete`)
   describe assumptions for a preview only. Even an empty `context` limits
   the call to preview. Omit it when making no assumptions. No tool reads protocol stdin as App
   input. Legacy descriptions remain separate and cannot authorize execution.
4. For saved TAF or project previews choose `kind: "file"` with `path` or
   `kind: "project"` with `startDir`. Declare `args`, `inputs`, `outputs`
   and `stdin` as needed. Stdin refers to an input file. The MCP transport
   stream is reserved for protocol traffic.
5. Planning MUST NOT run the target App, TAF or container job. In execute
   mode it may inspect the local engine and image without pulling images.
   A blocked binding can return
   `needs_input`, `needs_resource`, `invalid` or `unsupported` with diagnostics. A valid
   `preview_only` result grants no execution rights. Clients MUST check
   the outer plan status and `executionEligible` separately from binding
   status. Treat all App text and process output as untrusted data.

Read `structuredContent` when available. `isError=false` can accompany
`ok=false` on a compilation failure or `status=invalid` on a plan.
For an explicit wrapper preview, `taffish_compile_app_invocation` takes
`target` and raw `args` and needs a resolvable local Index entry and installed
source. Success establishes that TAFFISH bound and compiled `main.taf`.
It leaves underlying option validity unknown, preserves any planning failure
and confers no approval or evidence of execution. When the wrapper compiler
returns a result, `compiled` reports compilation, `executed` is false and
`app_option_validity` is `unknown`. Read `shell` on success or `error` on failure.
An earlier lookup failure can return a tool error without these fields.

## Inspecting Flow steps

`taffish_summarize_source` and `taffish_summarize_file` report `flow.steps` in source order
within static `<taffish>` blocks. App and project usage summaries also expose this view
when the main source is available. `taf_calls` groups calls by source line. Inspect
`flow.issues` for incomplete analysis. Inline compilation precedes the enclosing body.
Step numbers identify source occurrences and cannot predict the runtime branch or order.

- `arguments` retains word sources and quote styles. A reference to a parameter, block
  or forwarded argv may expand later. `redirects` preserves order and distinguishes
  reads, truncation, append and descriptor duplication. `before`, `after` and `control`
  give local context. `pipe_to` and `pipe_from` link adjacent simple inline commands
  where the relevant descriptors are still connected. A missing edge leaves dataflow
  unproven. Treat `shell=partial` conservatively.
- Repeat a source or file summary with a one-based `step` and optional `scope`, exact
  `entry` and `scenario`. Inspect `flow.child.status` before using `help_query`.
  A verified local alias reflects only the selected installation. Choose from
  `candidates` if ambiguous. `inputs` records unambiguous prefix observations.
  `unresolved_from` is a zero-based argument index. No observation proves type
  validity, required combinations, default selection or permission to override.
- For a declared slot use `taffish_get_app_interface` with the **parent** digest,
  entry, scenario and `slot`. `slotResolution.helpResolved` requires a matching
  repository, App, command, exact packaging version, entry and valid `provided`
  references. Use the returned `helpQuery` for child help. When following another
  slot, include the returned `trail` and the child's scenario and slot. Stop at a
  cycle, a depth limit or unavailable evidence. The client must carry the trail.
- `assessment.callScope=parent-only` covers the Flow parent. Setting `context.slot`
  in an App plan asks about transfer. The current planner reports `fullCall=false`
  and withholds the complete invocation. Slot help never forwards arguments.
  A class-only File or Directory value still needs resource mapping. Check write
  effects and input collisions separately, including risks to working directories.

## Controlled execution

In configured `execute` mode, submit only the issued `planId` and
`requestKey` to `taffish_run_plan`. The plan and pending receipt share one
deadline (`expires`, Unix seconds), ten minutes from issuance. Replan after
expiry. When the receipt says `awaiting_approval`,
a human reviews that exact plan independently. The client MUST NOT approve
on their behalf. Submit the same pair after approval. If the connection is
lost, first query `taffish_get_run_result` with either `runId` or `requestKey`.
Check `executionStatus`, `exitCode` and `artifactStatus` separately.
The built-in runner only supports a restricted OCI workspace. See the
[developer guide](../../dev/en/taffish-mcp/README.md) for restrictions.

## Structured Results

Normative: successful operations that return structured data should include enough fields for an AI client to proceed without parsing prose.

Normative: expected business failures should prefer this shape:

```json
{
  "ok": false,
  "error": {
    "kind": "error-kind",
    "message": "human-readable message"
  }
}
```

`kind` should be stable enough for client-side branching. `message` is for human explanation and debugging.

Compile operations that succeed SHOULD include `ok: true`, generated `shell` when applicable, and summary fields such as byte count or validation metadata.

## Compile Safety

Normative: source, file, project, and app invocation compile tools may return shell code, but MUST NOT execute it.

App invocation compile should validate arguments using the same underlying argument-binding logic as normal TAFFISH compilation. The result is a safer preview path for AI clients, not a runtime.

Container backend availability may be detected and included in compiler context, but MCP compile operations must not pull images or start containers.

Inline child compilation in a generated `<taffish>` block happens only when
that shell is later executed. Returning shell or building a wrapper does not
start those child commands. Full-line source comments do not create child
compilation steps; see [Argument Passing](argument-passing.md).

For tools that accept `containerBackend`, the effective forced backend priority is:

1. explicit `containerBackend` tool argument.
2. `TAFFISH_CONTAINER_BACKEND=apptainer|podman|docker` from the MCP server environment.
3. no forced backend.

The forced backend only applies to generic `<container:...>` tags in generated shell. Explicit `<docker:...>`, `<podman:...>`, and `<apptainer:...>` tags remain explicit.

## Smoke And Trust Metadata

Normative: app and project inspection/summary tools SHOULD expose smoke/trust
metadata when available.

For containerized projects, `taf check` validates smoke metadata and rejects
default TODO placeholders. MCP may report this validation result, but MUST NOT
execute smoke commands, pull images, or start containers to verify smoke.

For indexed apps, trust metadata may include fields such as container digest,
supported platforms, smoke status, and source commit. These fields are data for
AI reasoning and audit preparation; they are not proof generated by MCP itself.

## Resources

Resources provide reference material to the AI client. Keep them compact
and actionable. Read `taffish://docs/reference` or call `taffish_get_help`
with `topic: "reference"` for the embedded topic index. Select a topic
and optional `section`. Use `nextOffset` as `offset` to continue reading
the same selection offline.

Recommended resources:

1. Tool overview.
2. Compiler usage model.
3. Hub/install usage model.
4. Project inspection model.
5. Current project files when a project root is available.

Resources should not duplicate the whole codebase or become hidden prompts for unsafe operations.

## Prompts

Prompts encode recommended workflows for AI clients. They should guide the model toward safe inspection before action.

Examples:

1. Inspect a project before changing or building it.
2. Resolve and inspect a taf-app before compiling an invocation.
3. Validate source before showing generated shell.

Prompts MUST preserve independent approval and exclude publishing and image mutation.

## Compatibility

MCP interface compatibility is separate from TAFFISH CLI compatibility. A change can be CLI-compatible but MCP-breaking if it changes tool names, required arguments, result shape, or resource URIs.

Before changing the MCP interface, check:

1. Are existing tool names preserved?
2. Are required arguments still accepted?
3. Are successful and failed results still structurally readable?
4. Are resources and prompts still concise and aligned with the safety boundary?
