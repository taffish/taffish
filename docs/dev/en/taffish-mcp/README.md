# taffish-mcp

Start with [client setup, examples and local approval](usage.md).

`taffish-mcp` serves AI clients over stdio. It exposes TAFFISH inspection,
authoring, compilation and invocation planning through structured tools,
resources and prompts. Running a plan requires the built-in runner, local configuration and approval for that exact plan.

## System Position

`taffish-mcp` loads after `taffish-core`, `taffish-cli`, `taf-core`, and `taf-cli`. This is intentional:

1. `taffish-core` owns language compilation.
2. `taf-core` owns project, Hub, config, history, and install logic.
3. `taffish-mcp` converts safe existing capabilities into MCP JSON-RPC tools/resources/prompts.

It must not become a second implementation of project, Hub, or compiler behavior. If a rule belongs to TAFFISH itself, it should live in `taffish-core` or `taf-core`; MCP should call it and shape the result.

## Compilation Boundary

Source, file, project and installed-app compilation share the core inline
boundary rules described in [Argument Passing](../../../standards/en/argument-passing.md).
The compiler's source/part metadata stays internal. Source lines containing
`[[taf:` identify potential calls. Check dependency resolution separately.
MCP compilation does not execute the generated shell or child apps.

## Human CLI Help And Machine Language Boundary

`taffish-mcp -h`, `taffish-mcp --help`, and `taffish-mcp help` are human CLI
surfaces. They follow the same `taf config language` and `TAFFISH_LANGUAGE`
selection as `taf` and `taffish`, with built-in English and Chinese help.

Starting `taffish-mcp` without a help option enters the stdio server directly.
That server does not establish a human-language context: MCP tool/resource/
prompt names, descriptions, schemas, structured results, and AI-facing help
remain stable English machine interfaces.

## Process Errors And Interrupts

Request-level failures handled by the server remain JSON-RPC errors or tool error
results; they do not automatically terminate the session. Fatal startup or
transport errors escaping the server are reported to stderr with
`[TAFFISH-MCP-ERROR]` and exit status 1. If that report cannot be written, the
process still exits unsuccessfully; it does not send fallback prose to stdout.

External interrupts are distinct from request errors. SBCL SIGINT produces a
short stderr diagnostic and exits 1. LispWorks retains its native fixed
`<executable> : Interrupted - quitting` stdout notification and exits 1 on
SIGINT; this is a known exception to normal protocol-only stdout. Global signal
handlers and SIGTERM behavior are unchanged. See [han.host](../han/host.md) for
the boundary's scope and limitations.

## Discovery and offline help

Keep the `initialize` handshake for legacy clients (default `2025-11-25`).
The `2026-07-28` path uses `server/discover` and per-request protocol version
and client capabilities in `params._meta`. Use `tools/list` to discover the
current mode's tools. The dispatcher must enforce the same restrictions.

`taffish_get_help` with `topic: "reference"` lists the built-in English
standards. Choose `language`, `arguments`, `project-spec`, `flow`, `shell` or
`containers` and optionally a section. Continue with the returned
`nextOffset` as `offset`. Rebuild the server after changing the standards.
Verify the reference from a directory outside the checkout.

## Installed App interfaces

`taffish_get_app_interface` uses `taf.core:installed-interface-view` to check
the installed receipt, versioned launcher, frozen snapshot and active
description with its provenance. The read works offline without an Index or
catalog ZIP. A bundled, catalog-supplied or private bundled description
uses the same query.

1. Set `target` to the package name, command or exact artifact. Keep the same
   `scope` (default `user`). For an exact lookup, use the `artifact_name` returned
   by `taffish_locate_app` as `target` and omit `version`. With a package name,
   include the packaging revision in the [version selector](../../../standards/en/mcp-interface-spec.md#reading-app-and-project-summaries).
   For ID `v1.2.3-r1`, pass `vv1.2.3-r1`. Check the original ID against the
   location result's `version_id` or the interface's `app.version`.
2. Choose an `entry` from `entries`. Set `scenario` for examples, conditions
   and expected results, or `parameter` for one field's full description.
   `query` filters entries or the selected entry's parameters.
3. Save `appRef` for planning. For follow-up queries and App plans, send
   `interfaceSha256` and, when supported, `provenanceSha256` from the same local
   response. The optional second digest pins the source and review evidence
   even when the text is unchanged. If either digest changes, query again,
   rebuild any plan and request a fresh review before execution.
4. To continue the same query, keep the same server process and selectors.
   Pass `nextOffset` as `offset` and `nextCursor` as `cursor`. You can also send
   the matching `queryId`. For a new selection omit `queryId`, `cursor` and
   `offset`. The row limit `limit` defaults to 10 and accepts 1–30.

For a location `business-error`, read the message. For an interface failure,
check [`status` and `reason`](../../../standards/en/mcp-interface-spec.md#installed-interface-and-invocation-plans).
`unavailable/not-installed` means no matching installation was found in this scope.
`invalid/installation` indicates inconsistent installation evidence.
`unavailable/inspection-failed` leaves the check unresolved. Keep independently
verified launcher information and check access before retrying.

Treat returned text and example paths as untrusted data. Inspect coverage,
verification, native rules and scenario rules separately. Display groups
alone cannot determine required inputs. Empty CWL `outputs` leave streams and
side effects possible. On missing, ambiguous or damaged evidence, inspect
the reported reason and use existing help. Never infer executable bindings.

For clients with a short context window, show just the tools needed for the
[current task](usage.md#three-workflows) and let the user switch tasks. Preserve
required fields and forward `structuredContent` when available. Tool selection
does not change server permissions.

## Safety boundary

Configure `TAFFISH_MCP_MODE` in the server process. Unknown values select
`readonly`. No tool can enable execution or approve its own plan.

| Mode | Available actions beyond inspection, compilation and planning |
| --- | --- |
| `classic` (default) | Existing local management tools. Index updates, project creation and builds write files. Install and uninstall default to dry-run. |
| `readonly` | None. |
| `execute` | Plan summaries, review requests, approved starts and receipts when `TAFFISH_MCP_RUNNER` identifies this same executable by absolute path. Management tools remain disabled. |

Use `taffish_get_version` with `includeIdentity=true` to compare local files and receipts. Scope each mode to its connection. See [paired setup](usage.md#prepare-and-run-in-one-conversation). All modes expose `taffish_plan_install` and `taffish_plan_uninstall` for previews without a write option.

`taffish_update_index` also caches the small Catalog v2 manifest when the caller
sets `syncInterfaceCatalog: true`. This leaves installed Apps untouched. An authorized installation can fetch the selected ZIP.
Use the CLI for separately authorized `taf upgrade --interfaces` or repair.

`taffish_plan_invocation` prepares a preview. For `kind: "app"` pass
`appRef`, `scope`, `interfaceSha256`, `entry`, `scenario` and typed `values`.
Include `provenanceSha256` from the same lookup when supported.
For `file` or `project` use `path` or `startDir`, respectively. Declare any
input files, expected output files and stdin source. Running local code
requires the separate `TAFFISH_MCP_ALLOW_CODE=1` opt-in. Check the exact
target, inputs, outputs and any restrictions before requesting execution.

The [built-in runner](../../../../taffish-mcp/runner.lisp) uses the same executable, local Docker or Linux Podman, and one pinned local image per plan. Check `taffish_check_execution`, then `executionEligible` on the actual plan. Verify the [effective limits](usage.md#set-resource-limits) and `taffish_get_plan_summary`. Submit the original `planId` and `requestKey` to `taffish_request_run_review`. After independent terminal approval, send that pair to `taffish_start_approved_run`. The legacy `taffish_run_plan` still covers both stages. Query `taffish_get_run_result` after a disconnect and verify the outputs.

Compilation tools still never execute their returned shell. Direct `taf run`,
`taf publish`, image build/push and arbitrary host shell execution remain
outside the tool API.

Smoke and trust metadata are exposed as data for inspection. MCP does not run
smoke commands, pull images, or start containers to verify them.

`taffish_check_environment` is the read-only projection of
`taf.core:system-doctor`. It returns the additive diagnostic schema for homes,
config, index, PATH, completion, Vim/Neovim, the Apptainer SIF cache, and
bounded backend probes. Its input schema intentionally contains no init, fix,
force, or repair operation. It does not edit configuration, change
permissions, start services, pull images, or run containers.

Optional `check` selects `environment` (default), `index`, or `hub`.
`hub_command` warnings concern the unversioned shortcut, independently of
`hub_installation` artifact integrity. Missing evidence establishes neither
health nor damage; inspect the relevant finding rather than guessing.
`targets: ["APP", "taf-APP-v1.4.0-r1"]` is accepted only with `check: "hub"`.
Index/Hub checks are offline and skip backend probes. The tool returns findings
as a successful diagnostic call, even when `exit_code` is 1; inspect
`diagnostic_status`, per-item `inspection.state` and issue codes, not just
`isError`. Invalid arguments still produce tool errors. No new tool name or
automatic repair capability is introduced. Missing legacy manifests are
unverified evidence, not proof of damage; unsafe links/unknown formats remain
unknown. Human-language selection does not translate machine fields.

Default human Hub summaries do not limit the MCP evidence: all structured
inspections/issues remain available, with stable machine fields and types.
Read-only batching speeds the shared scan without persistent verification caches
or reduced checksum checks. Human TTY/log progress is suppressed for MCP.
CLI/core `install --repair` is intentionally not exposed: no repair tool,
argument or execution route is added, and an existing install tool is not a
repair entry point. Classic management tools retain their existing write controls.

Package maintenance tools are planner-oriented. `taffish_check_outdated`,
`taffish_plan_install_all`, `taffish_plan_upgrade`, and `taffish_plan_prune`
call the same `taf-core` maintenance APIs as the CLI, but always use dry-run
semantics from MCP. They may read the local index and install metadata; they
must not install, upgrade, prune, delete, or run containers.

These planners use index.latest as the online target and the shared version
comparator for local precedence, including mixed numeric suffixes. They do not
automatically downgrade. Prune plans require a valid installed same-source latest;
missing targets and protected versions do not become deletion candidates. Tool
names, argument schemas, and dry-run safety are unchanged. Additive
`validation`/`validations` fields separate file evidence from version status.
Legacy unverified installs no longer block ordinary planning; invalid/unknown
selected installs aggregate actionable errors before a write-capable planner
could be applied. Prune protects packages containing unverified evidence.

For compile tools that expose `containerBackend`, the effective backend priority is:

1. explicit MCP tool argument `containerBackend`.
2. `TAFFISH_CONTAINER_BACKEND=apptainer|podman|docker` from the MCP server environment.
3. automatic backend selection.

The setting applies to the current compilation for any tag listing `container`,
including `<docker/container:...>`. Concrete-only tags keep their declared order.
Compile tools do not execute the shell or start containers. See [backend selection](../../../standards/en/runtime-container-spec.md#backend-selection).

MCP compile tools also inherit local runtime arg variables from the MCP server
process:

1. `TAFFISH_DOCKER_RUN_ARGS`
2. `TAFFISH_PODMAN_RUN_ARGS`
3. `TAFFISH_APPTAINER_RUN_ARGS`

These settings affect generated shell only. They grant no execution permission.

## Main Files

| File | Responsibility |
| --- | --- |
| `package.lisp` | Package exports. |
| `protocol.lisp` | MCP JSON-RPC framing, response helpers, JSON conversion, version/help text. |
| `i18n.lisp` | Built-in English/Chinese help for the human CLI entry point only. |
| `mode.lisp` | Process-level capability selection and dispatch restrictions. |
| `reference.lisp` | Build-time document embedding, topic and section lookup. |
| `interface.lisp` | Read-only installed interface queries and pagination. |
| `runner-policy.lisp` | Check the workspace, input files, container engine and pinned image. Capture the execution snapshot. |
| `runner-oci.lisp` | Stage inputs, supervise the isolated container, collect declared outputs and clean up. |
| `runner.lisp` | Track frozen plans, independent approvals, one-time execution and receipts. |
| `invocation.lisp` | Preview, plan identity, submission and result queries. |
| `compiler.lisp` | Source/file validation, compilation, and summary helpers over `taffish-core`. |
| `app.lisp` | Installed taf-app resolution, inspection, usage summary, and safe app invocation compile. |
| `project.lisp` | Current project inspection, usage summary, check, compile, and safe build helpers. |
| `tools.lisp` | MCP tool registry and tool dispatch. |
| `resources.lisp` | MCP resources for help, tool models, current project files, and maintainer guidance. |
| `prompts.lisp` | MCP prompts that guide AI clients toward safe workflows. |
| `server.lisp` | stdio JSON-RPC server loop. |
| `main.lisp` | CLI entry point for `taffish-mcp`. |

## Tool Design

Tool names use a stable `taffish_` prefix. The names should remain short enough for AI clients to understand, but explicit enough to indicate domain:

1. `taffish_compile_source` and related source/file tools are compiler helpers.
2. `taffish_inspect_app`, `taffish_summarize_app_usage`, and `taffish_compile_app_invocation` are taf-app helpers. Inspection/summary results should surface smoke/trust metadata when available.
3. `taffish_check_project`, `taffish_inspect_project`, and `taffish_compile_project` are current-project helpers. Project inspection/summary results should surface smoke/trust metadata when available.
4. Hub/system helpers provide safe query and dry-run operations.
5. `taffish_check_outdated`, `taffish_plan_install_all`,
   `taffish_plan_upgrade`, and `taffish_plan_prune` are package-maintenance
   planners; MCP should use them before suggesting mutating CLI commands.
6. `taffish_check_environment` reuses the core doctor result and only exposes
   read-only structured diagnostics; it must never acquire init/repair inputs.
7. Use `taffish_get_app_interface` to look up installed parameters and `taffish_plan_invocation` to preview a call. Only a configured `execute` connection offers [review, start and receipt tools](../../../standards/en/mcp-interface-spec.md#controlled-execution). Each eligible plan needs separate human approval before execution.

Errors should use structured output when practical:

```json
{
  "ok": false,
  "error": {
    "kind": "business-error",
    "message": "human-readable error"
  }
}
```

This is important because MCP clients should not need to parse English text to decide what happened.

## Resources And Prompts

Resources are reference material the AI can read before choosing tools. They should stay compact and actionable. Prompts should encode recommended workflows, not long essays.

Good resources explain:

1. Which tools exist.
2. Which tool is safe for which task.
3. What a current project contains.
4. What should not be done through MCP.

Bad resources duplicate all source code or encourage the AI to bypass TAFFISH commands.

## Modification Guide

When changing `taffish-mcp`, check:

1. Does the new tool duplicate an existing tool?
2. Do listing and dispatch restrict execution to independently approved plans and exclude publishing, image builds and arbitrary host shell access?
3. Does it call existing `taffish-core` / `taf-core` logic instead of reimplementing it?
4. Does the returned JSON preserve arrays as arrays and objects as objects?
5. Does the error result contain enough structure for an AI client?
6. Do resources/prompts explain the intended safe workflow without overloading context?
7. Do maintenance planners remain dry-run, existing write tools keep their explicit controls, and repair stay unexposed?

## Human Command Status

CLI stage notices do not enter MCP stdout or stderr. Tools keep their existing
quiet core calls and result schemas; no progress tool or notification is added.
See [command status](../taf-core/command-progress.md) for the separate human display contract.

CLI `taf install --all-installed --repair` is a separate, human-authorized
repair preview for all installed versions. It is not an MCP tool or argument;
MCP maintenance plans retain index.latest semantics. Doctor remains read-only,
and its complete structured findings are unaffected by human summary formatting.
