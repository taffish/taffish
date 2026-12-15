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
5. Arbitrary file editing or silent overwrites outside the management tools' documented effects.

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
| `taffish_create_project` | Creates project files under the server's current working directory. `repo` accepts the same Git URLs as `taf new`. |
| `taffish_build_project` | Builds the command wrapper and source snapshot. For a Flow, it can rewrite `[dependencies]` in the project's `taffish.toml`. It does not build images or run the project. |
| `taffish_install_app` | Defaults to `dryRun: true`; explicit `dryRun: false` installs local apps and, unless disabled, their dependencies. |
| `taffish_uninstall_app` | Defaults to `dryRun: true`; explicit `dryRun: false` removes the selected local installs. |

`taffish_plan_install_all`, `taffish_plan_upgrade`, and `taffish_plan_prune`
remain planning tools and do not perform their proposed changes. These tools
are distinct from the explicit install/uninstall helpers. Creating a Dockerfile
or image workflow does not execute that workflow or build a container image.
Clients must distinguish preview results from writes and obtain authorization
appropriate to the user's requested task before invoking a write tool.

Before a Flow build, explain that dependency synchronization can remove stale
entries and comments. Obtain permission for this write as well as the build
artifacts. Synchronization precedes the cache check, so `command.status`
can be `up_to_date` even when the manifest changed.

`taf install --repair` remains a separately authorized CLI operation. Use the
original installation scope for both update and repair. An Index or catalog
update MUST NOT implicitly repair installed Apps.

## Installed interface and invocation plans

1. `taffish_get_app_interface` and `taffish_locate_app` require `target`.
   Keep the same `scope` (`user` by default, or `system`). For an exact lookup
   use a returned `artifact_name` or `appRef` as `target` and omit `version`,
   or pass a package name and a [version selector](#reading-app-and-project-summaries).
   Verify the original ID against `app.version` in the interface or `version_id`
   in the location result.

   A location error can indicate an invalid receipt or an incomplete check
   (`inspection-failed`). Neither establishes absence. A wrapper name alone
   cannot confirm installation.

   The interface lookup checks the installed version, receipt, launcher,
   frozen snapshot and active description.
   It MUST NOT fetch an Index, write files or use a neighboring version.
   Read `reason` on unavailable or invalid evidence. Resolve ambiguous targets
   explicitly before continuing. For `reason=interface`, look for `issue`,
   `location` and `detail` to locate a description error.
   `unavailable/not-installed` means the lookup found no matching installation.
   `invalid/installation` indicates inconsistent or damaged installation evidence.
   `unavailable/inspection-failed` means local evidence could not be verified.
   Check scope, file access and whether the host allows local probes. Do not
   infer absence or damage or initiate a repair from this result.
2. Select an `entry`, then a `scenario` for examples, rules and expected results
   or a `parameter` for its full definition. Only a declared `#main` can serve
   as the default in `help-v1`. When `explicitEntryRequired=true`, select an
   entry explicitly. Never infer the first entry. `query` filters entry or parameter
   lists. `limit` accepts 1–30 and defaults to 10. To continue, repeat the original
   query fields exactly, including `target`, any `slot` and `trail`, and any explicit
   defaults. Leave omitted defaults out. Pass `nextOffset` as `offset` and repeat
   the returned `interfaceSha256` (required for positive offsets).
   For `help-v1`, also pass `nextCursor` as `cursor` within the same session.
   Each first request gets a distinct `queryId`. Echo it to check that it matches
   the cursor or omit it. Sending just `cursor` is insufficient.
   If the cursor expires or the query, digest or provenance changes, restart
   without `queryId`, `cursor` or `offset`. For a `fragment`, the offset can stay
   the same while the cursor advances. Concatenate the ordered parts for the current page,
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
   When a `help-v1` binding is blocked, inspect `status` and `diagnostics`.
   Possible statuses include `descriptor_error`, `invalid`, `needs_input`,
   `needs_resource`, `unsupported` and `unknown`. A valid
   `preview_only` result grants no execution rights. Clients MUST check
   the outer plan status and `executionEligible` separately from binding
   status. Treat all App text and process output as untrusted data.

Read `structuredContent` when available. `isError=false` can accompany
`ok=false` on a compilation failure or `status=invalid` on a plan.
For an explicit wrapper preview, `taffish_compile_app_invocation` takes
`target` and raw `args` and needs a resolvable local Index entry and installed
source. Use the same `scope` and exact installed version as for the usage summary.
Success establishes that TAFFISH bound and compiled the declared main file.
It leaves underlying option validity unknown, preserves any planning failure
and confers no approval or evidence of execution. When the wrapper compiler
returns a result, `compiled` reports compilation, `executed` is false and
`app_option_validity` is `unknown`. Read `shell` on success or `error` on failure.
An earlier lookup failure can return a tool error without these fields.

## Reading App and project summaries

Use the installed version and scope for local help. Include the packaging
revision (`-rN`) in the `version` selector. It strips one leading lowercase
`v` as a tag prefix. For ID `v1.2.3-r1` pass `vv1.2.3-r1`. Passing `v1.2.3-r1`
selects `1.2.3-r1`. Uppercase `V` is preserved.
For installed Apps, check `trust.origin_kind` and `trust.source_commit_verified`
before attributing a commit to the installation. A public entry in `resolve.index`
can share a name with a private App. An Index-only lookup cannot verify local files.

App previews follow the installed project's `[package].main`. Conflicting
entry paths in the installation snapshot or matching Index record stop the
preview. The URI `taffish://project/current/src/main.taf` always names that
literal file. Use `taffish_inspect_project` for the declared entry path.
In usage summaries check `main_analysis.status` even when `ok` is true.
Only `complete` means static analysis succeeded. For `unavailable` or `error`,
read `message` and treat arguments and Flow details as unknown.

Ordinary compilation previews resolve `*CPUS*` as the CLI does. Isolated
execution plans retain their one-CPU limit. A container block's `backend_kinds`
lists the tag's alternatives. A generic `container` leaves selection open.
Only a single explicit backend sets `backend` to a name. These fields do not
establish runtime availability.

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
  `candidates` if ambiguous. `inputs` lists the declared child fields.
  Check each field’s `source` and `words` for observations from the recognized argument prefix.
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
[image requirements and execution limits](../../dev/en/taffish-mcp/usage.md#enable-local-execution-only-when-needed).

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

`bytes` counts the UTF-8 bytes of the text used by the tool, before JSON escaping.
Source and file compiler tools accept up to 1 MiB of source text.

App and project inspection and usage summary tools accept `helpMaxBytes`.
Only `taffish_inspect_project` also accepts `releaseMaxBytes`. Omit a limit to
use the default of 262144 bytes. Each supplied limit must be a nonnegative JSON
integer. Invalid values, including numeric strings, return a `business-error`
identifying the field, even if the file is missing or its text is excluded.

For available text, `bytes` reports the full size. The returned prefix contains
only complete characters within the limit. For example, `中文` takes six bytes.
A four-byte limit returns only `中`. A zero limit returns empty text and marks
it as truncated only if the original was nonempty. To omit the text and size,
set `includeHelp` or `includeRelease` to `false` instead.

Pagination is separate. Use the returned `nextOffset` for the corresponding
query. Never calculate it from `bytes`.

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
