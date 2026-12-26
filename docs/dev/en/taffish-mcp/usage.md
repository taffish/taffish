# Use AI to inspect, author and run TAFFISH

## Use the bundled Skill without client setup

The [Reproducible Bioinformatics Skill](../../../../skills/reproducible-bioinformatics/SKILL.md) helps a compatible assistant choose tools, compare results and [record what others need to repeat the work](../../../../skills/reproducible-bioinformatics/assets/handoff.md). Once the assistant has the Skill, it can use public documentation or records you supply without a local TAFFISH installation or MCP registration.

- **Public documentation.** “Use only the Hub. How do I specify the output directory for FastQC 0.12.1-r1? Cite the source for that release.”
- **Local installation.** “Check my personal and shared installations for that version. Report where you found it without running FastQC.”

**Find the Skill.** Check for `share/skills/reproducible-bioinformatics/SKILL.md` under your TAFFISH data directory (by default `~/.local/share/taffish` for personal installs or `/opt/taffish` for system installs). Standard installations create [personal or shared links](../../../../install/README.md#agent-skill). Refresh the Skill list or restart the client on the assistant’s machine. Check which copy the client actually loads. The installer leaves native MCP settings unchanged.

For a standalone copy, use your client's Skill import process with the [complete `reproducible-bioinformatics` directory](../../../../skills/reproducible-bioinformatics/). Keep the scripts and reference files alongside `SKILL.md`. The TAFFISH installer leaves independent copies unchanged.

**Check local evidence.** With permission, the assistant can query an existing MCP connection or the [local CLI](../../../../skills/reproducible-bioinformatics/references/local.md#shared-installations). With shell access it can also use [`scripts/mcp.sh`](../../../../skills/reproducible-bioinformatics/scripts/mcp.sh) to start `taffish-mcp` over stdio without registration. The script takes no arguments and passes messages through unchanged.

**Check each connection.** The Skill launcher inherits `TAFFISH_MCP_MODE` from its environment. A separately registered service may use a different mode. The default, `classic`, allows management changes and disables execution. An assistant can use that connection for queries alone. It needs permission before making changes and must never switch modes or approve a plan on your behalf.

[Check the server](../../../../skills/reproducible-bioinformatics/references/mcp.md#check-the-connection) with `taffish_get_version` and `tools/list`. Reuse the client’s results for the current connection. Check again after reconnecting or rolling back. If you require a **read-only connection**, confirm `mode=readonly`, `execution_enabled=false` and a matching tool list. Older servers such as 0.12.0 may omit the mode and still expose management tools. If you cannot confirm the requested mode, stop using that connection.

The launcher uses a trusted absolute `TAFFISH_MCP_BIN` override first, then the installed binding in `<TAFFISH_HOME>/share/skills/.taffish-local`. A standalone copy searches absolute `PATH` entries. If an override or binding is invalid, fix it before retrying.

Even on a shared installation the server runs as the caller. App lookups default to `scope: "user"`. Check `scope: "system"` separately for shared Apps. A Hub listing alone cannot confirm a local installation.

## Connect in read-only mode first

To require a read-only connection through the Skill, set `TAFFISH_MCP_MODE=readonly` in the environment that launches the script. The example below configures a separate native client connection.

Choose a client that supports local MCP over stdio. Use the absolute path to your installed `taffish-mcp` executable with no arguments. Start it in the project directory. Here is an example for clients that use `mcpServers`. Replace the path and reconnect.

```json
{
  "mcpServers": {
    "taffish": {
      "command": "/absolute/path/to/taffish-mcp",
      "args": [],
      "env": {"TAFFISH_MCP_MODE": "readonly"}
    }
  }
}
```

On this connection, use `taffish_get_version` and `tools/list` to [verify read-only access](../../../../skills/reproducible-bioinformatics/references/mcp.md#check-the-connection). Then call `taffish_check_environment` and `taffish_get_config_paths` to check the backend and installation scope. Keep credentials out of parameters. Read-only tools can still read local information. Use an appropriate OS account. See [installation, upgrades and runtime terms](../../../../install/README.md).

| Mode | Permissions |
| --- | --- |
| `readonly` | Inspect, look up documentation, compile and preview. No management writes or execution. |
| `classic` (default when unset) | Also create and build projects, update the index and manage installations under existing controls. Install and uninstall default to a preview. Execution is off. |
| `execute` | Management writes are disabled. The built-in runner enables review requests and receipts. Only supported plans can run. |

The launch environment selects the mode. Unknown values fall back to read-only. Switch to `readonly` and reconnect to disable execution. The process starts in the workspace selected by the host. Other file inspection tools retain their existing path permissions.

## Prepare and run in one conversation

Use `taffish_plan_install` or `taffish_plan_uninstall` to preview one or more targets in any mode. Both reject `dryRun`. Use `target` for one App or `targets` for a list. Omit `version` unless pinning a single target. To pin different versions, preview each App separately. Blank targets and blank versions are rejected. Send boolean options as JSON booleans, e.g. `"force": false`. Review the scope, resolved versions and [installation effects](../../../standards/en/mcp-interface-spec.md#package-previews) before authorizing changes on a `classic` connection. A single connection is enough for queries.

Clients that support multiple servers can connect two separate processes to the same working directory. This example uses the `mcpServers` format. Read the [runner requirements](#enable-local-execution-only-when-needed), replace all paths and the image ID, and isolate privileges on the host. Service names alone cannot protect approvals. Leave the execution connection off if the assistant or management connection can change review records, trusted programs or policy. For read-only work that requires a restricted connection, attach only `readonly`.

```json
{
  "mcpServers": {
    "taffish_manage": {
      "command": "/absolute/trusted/taffish-mcp",
      "env": {"TAFFISH_MCP_MODE": "classic"}
    },
    "taffish_run": {
      "command": "/absolute/trusted/taffish-mcp",
      "env": {
        "TAFFISH_MCP_MODE": "execute",
        "TAFFISH_MCP_RUNNER": "/absolute/trusted/taffish-mcp",
        "TAFFISH_MCP_STATE": "/absolute/private/taffish-review",
        "TAFFISH_MCP_ENGINE": "/absolute/path/to/docker",
        "TAFFISH_MCP_IMAGE": "REPLACE_WITH_64_HEX_IMAGE_ID"
      }
    }
  }
}
```

1. Call `taffish_get_version` and `tools/list` on each connection. Route by server and tool name together. Compare workspace, scope and actual installation roots in `connection`. After installation or any mismatch, locate the exact package and query its interface again on the execution connection. Cursors and plan identifiers belong to the issuing process.
2. Call `taffish_check_execution` on `taffish_run`. Read `status` and the `next` step for each item in `issues`. `checked` covers preliminary checks only. `needs_plan` defers image verification to the specific declaration. Always check the plan itself.
3. Plan, request review and check receipts on the execution connection. Single-server clients can keep their existing setup. Report unavailable actions. Recheck identity and replan after switching connections. Respect a denial across all entry points.

## Find an App with a small context window

Use [short pages](../../../standards/en/mcp-interface-spec.md#search-the-local-index) to narrow the choice. Send optional fields such as `compact: true` or `pageBytes` only when the tool’s input schema lists them. On older servers, use the available filters and help. If a reply still gets cut off, narrow the query or use the CLI with permission. Report any gaps.

- Search by keyword with `taffish_search_apps`. Try a different keyword after a miss. For an inventory, use `taffish_list_apps`. Stop paging once you identify the App.
- Check the selected `version_id` against the Index recommendation `latest` with `taffish_get_app_info`. For an exact keyword, check `meta.keywords` or request full `record.meta.keywords` if absent. Confirm the installation separately with `taffish_locate_app`.
- Use `taffish_get_app_interface` to find entries and parameters for the installed version. Read the installed version ID from `app.version` and the description revision from `revision`. Request full details if identity fields are missing or before checking constraints and risks. If a reply is cut off and the tool supports `pageBytes`, restart with a smaller value such as 2048. Read the relevant Skill reference only when needed.

## Three workflows

1. **Installed App**. Ask “Check the version I installed and explain the inputs and outputs. Stop before running.” Choose the tool by task.

   | Task | Tool and inputs |
   | --- | --- |
   | Find options, defaults and constraints | Call `taffish_get_app_interface` with `target`. Confirm `scope` and the full version including `-rN`. Keep `target` on follow-ups. Select the returned `entry` ID, then a `scenario` key or `parameter` ID. |
   | Check a combination | Use `taffish_plan_invocation` with `kind=app`, `appRef`, `scope`, `interfaceSha256`, `entry`, `scenario` and `values` keyed by input ID. Preserve JSON types, including `0` and `false`. Omit unspecified inputs. |
   | Read wrapper help when the interface is missing | Try `taffish_summarize_app_usage` with `target`. It needs a matching local Index entry. Report any gaps. Never invent an ID, digest or flag. |
   | Preview the wrapper for exact arguments | Pass `target` and the [strings left after launcher processing](../../../standards/en/argument-passing.md#wrapper-calls) as `args` to `taffish_compile_app_invocation`. This needs a local Index entry and installed source. Compilation checks TAF binding. Whether the underlying tool accepts those options remains unknown. |

   When a `File` input reports `invalid`, supply an object such as
   `{"class":"File","path":"example.nwk"}` with your own path. For a `Directory`
   use `{"class":"Directory","path":"example-dir"}`. Check the named field and
   rule again. A ready binding can still have `status=preview_only`. Read
   `restriction` and `executionEligible` before considering an execution request.

   For follow-up queries, pagination and App plans, pass `interfaceSha256` and,
   when supported, `provenanceSha256` from the same local `taffish_get_app_interface`
   response. The optional second digest pins the source and review evidence.
   If either digest changes, repeat the lookup and planning. Request a fresh
   review before execution.

   The installed interface lookup works without writable temporary storage.
   A result of `not-installed` applies to the requested version and scope.
   If the lookup reports `inspection-failed`, keep any independent launcher evidence,
   check scope and read access, and confirm that the host permits local probes.
   Resolve the inspection problem before deciding whether to install or repair the App.

   Use the same `scope` and version for location, interface, summary and wrapper preview.
   Prefer the exact `artifact_name` returned by `taffish_locate_app` as `target` and omit
   `version`. With a package name, include the packaging revision in `version`.
   For ID `v1.2.3-r1` use the [full tag](../../../standards/en/mcp-interface-spec.md#reading-app-and-project-summaries)
   `vv1.2.3-r1`. Verify the returned `version_id` or `app.version` before continuing.

   Check `trust.source_commit_verified` before citing a source commit for that installation.
   If `main_analysis.status` is not `complete`, read its message. An empty argument list
   then tells you nothing about required inputs.

   For long descriptions, follow the [pagination and fragment rules](../../../standards/en/mcp-interface-spec.md#installed-interface-and-invocation-plans)
   until `nextCursor` is `null`. If a page arrives in fragments, join them in order
   and verify `frameSha256` over the combined UTF-8 bytes before parsing the page.

   Apply examples only when requested. Never join `argv` with spaces to form shell text. Preserve any failed checks. Compilation cannot approve a call or establish that it ran.

2. **One-off script**. Use `taffish_get_help` with `language` for syntax, `arguments` for required positions such as `::$1::`, or `flow` for inline pipelines. Use `reference` to find section names. [Preview the draft](#inspect-a-flow-without-running-it). If the user wants to save it, have an authorized editor write the `.taf` file. Check the saved file again and plan with `kind=file` and `path`. The example below assumes `demo.taf` and `demo reads.txt` exist in the workspace. Undeclared files are discarded.
3. **Reusable Flow**. With permission, create a project using `taffish_create_project` in `classic` mode with `kind=flow`, or use `taf new NAME --flow`. Edit source through the host. Set `startDir` to the project directory and call `taffish_check_project`. Before calling `taffish_build_project`, confirm permission to write the wrapper, source snapshot and `taffish.toml`. Dependency synchronization can remove stale entries and comments from `[dependencies]`. Check again, pin dependencies and complete the help and interface files. Use a separate `execute` connection to plan the saved project with `kind=project` and `startDir`. Flows with nested App calls retain inspection and compilation support. Test their reproducibility separately.

```text
<taffish>
cat 'demo reads.txt' > summary.txt
```

```json
{"kind":"file","path":"demo.taf","inputs":["demo reads.txt"],"outputs":["summary.txt"]}
```

File and project `args` take an array of strings. Set `stdin` to a file in `inputs` or omit it for EOF. Protocol input is never passed through.

## Missing App descriptions

Confirm the full installed version ID (including `-rN`) and scope. For `inspection-failed`, check access and retry. With permission, refresh the Index in the original scope. For a healthy installation, preview the recommended description update. Preview a repair only if the App itself needs it.

In the commands below, replace `SELECTOR` with the [version selector](../../../standards/en/hub-index-spec.md#version-id). If compact App info matches the installed `version_id`, reuse its `selector`. For example, use `vv0.1.0-r1` for `v0.1.0-r1` and `v-2.4-r12` for `-2.4-r12`. For description updates you can also replace `APP SELECTOR` with the exact launcher (e.g. `taf-demo-vv0.1.0-r1`). Check the preview’s `version_id` before approving any change.

| Installation | Refresh the Index | Preview a description update | Preview a repair |
| --- | --- | --- | --- |
| User | `taf update` | `taf upgrade --interfaces APP SELECTOR --dry-run --json` | `taf install APP SELECTOR --repair --dry-run` |
| System | `taf update --system` | `taf upgrade --interfaces APP SELECTOR --system --dry-run --json` | `taf install --system APP SELECTOR --repair --dry-run` |

After approval, replace `--dry-run` with `--yes` for the description update or remove `--dry-run` from the repair. Either operation may fetch one ZIP for that release.

In `classic` mode, `taffish_update_index` refreshes only the Index by default. Set `syncInterfaceCatalog: true` to cache the v2 manifest too. Inspect `interface_catalog.status` separately. Description updates, repair and publication stay in the CLI.

## Inspect a Flow without running it

**Preview a draft.** For a short Flow example, call `taffish_get_help` with `topic=flow` and `section=Quick start`. To check a required path with spaces, send these arguments to `taffish_compile_source`.

```json
{"source":"<shell>\ncat \"::$1::\"\n","args":["demo reads.txt"]}
```

With local shell access and permission, the CLI can preview the same draft without MCP.

```sh
taffish -- 'demo reads.txt' <<'TAF'
<shell>
cat "::$1::"
TAF
```

Look for `cat "demo reads.txt"` in the generated shell. Neither preview runs the command. For inline calls, compare `summary.flow.steps` and the generated shell with the requested versions, arguments and redirects. Plain text can pass through the compiler unchanged. Give the user the checked TAF source when they ask for a draft.

**Correct a failed preview.** Check both `isError` and `structuredContent.ok`. Validation can fail even with `isError=false`. Read the message, location and `error.hint` when available. Here `args: []` leaves `$1` missing. Keep `::$1::` and supply the path as one string in `args`, without a command name or extra quotes. Preview again. If the same failure recurs, report the unresolved cause.

For a long preview, check that `taffish_compile_source` or `taffish_compile_file` supports [shell paging](../../../standards/en/mcp-interface-spec.md#structured-results). Start with `limit: 1024`. Pass `nextOffset` as `offset` with the returned `shellSha256`. Reassemble and verify the complete preview. Never run a fragment.

**Read a Flow.** Ask which step reads from a pipe, whether a file may be truncated, and which
parameters the parent already supplies. Use `taffish_summarize_source` for a draft or `taffish_summarize_file`
for a saved `.taf` path. Check `flow.steps` and local `streams`. If `shell=partial` or `streams=null`, inspect the source and compiled shell before inferring where data goes. Repeat with `step=1` for local help on the first
inline call. Check the selected version. If you used `userHome` or `systemHome`
in `classic`, connect to a server using that same directory before following
`flow.child.help_query` with `taffish_get_app_interface`. For a declared slot, send
`helpQuery` unchanged. Save `trail` for the next slot lookup.
Check redirects in order. In `a | b < file`,
`b` takes stdin from the file. A static pipe cannot prove that data flowed.
Inspect a declared `slot` separately. A parent preview leaves
child overrides and forwarding unverified. See the [Flow response fields](../../../standards/en/mcp-interface-spec.md#inspecting-flow-steps).

## Enable local execution only when needed

The runner ships inside `taffish-mcp`. Set `TAFFISH_MCP_RUNNER` to the absolute path of the **same executable** that starts the MCP server. A separate script, Python or a Lisp installation is unnecessary. Use local Docker or local Linux Podman and an existing, verified image. This mode assumes a trusted single-user machine. If the assistant also controls arbitrary commands, a terminal or the review directory under the same account, independent approval cannot be guaranteed. Use read-only mode or isolate those privileges at the OS level.

The last component of `TAFFISH_MCP_RUNNER` must be `taffish-mcp` or start with `taffish-mcp-`. This name check also applies to a symbolic link. The path must resolve to the server executable itself. A separate copy with identical contents will fail the check.

Set `TAFFISH_MCP_ENGINE` to an absolute path. The filename must be `docker` or, on Linux only, `podman`. Check `taffish_check_execution` for engine readiness even if `execution_enabled` is `true`.

Verify the executable with `test -x "$TAFFISH_MCP_RUNNER"`. Check that the default engine is local. Docker must use a local Unix socket. Leave `DOCKER_HOST`, `DOCKER_CONTEXT`, `CONTAINER_HOST` and `CONTAINER_CONNECTION` unset or empty in the MCP process, even for local overrides.

Create a new private state directory outside the workspace. Set the following variables in the client launch environment. Replace the example paths, use a canonical absolute state path and supply the full local image ID. The image must provide `/bin/sh`, `ln`, `wc` and `cat`. Use an operator-controlled image, engine and PATH.

The runner checks local image `Config` and rejects implicit volumes. A declared image must resolve to an approved ID with an empty or unset `Config.Entrypoint`. Set either `TAFFISH_MCP_IMAGE` to one full ID or `TAFFISH_MCP_IMAGES` to 1–64 distinct full lowercase hexadecimal IDs separated by commas, optionally prefixed with `sha256:`. An undeclared image requires the single fixed ID. Each plan uses one image and starts `/bin/sh`. If a tag changes, replan even when the new ID is also allowed.

```sh
export TAFFISH_MCP_MODE=execute
export TAFFISH_MCP_RUNNER=/absolute/trusted/taffish-mcp
export TAFFISH_MCP_STATE=/absolute/private/taffish-review
export TAFFISH_MCP_ENGINE=/absolute/path/to/docker
export TAFFISH_MCP_IMAGE=REPLACE_WITH_64_HEX_IMAGE_ID
mkdir -m 700 "$TAFFISH_MCP_STATE"
```

Only `help-v1` App entries with `dispatch=program` can proceed to execution review. Entries with `host` or `flow` dispatch are preview-only. By default, review requires an installed tool with a known source commit and a single matching declared image. Files (including the `demo.taf` example above), local projects (`kind=project`), eligible program entries in installed Flow packages and Apps without a source commit or declared image additionally require `TAFFISH_MCP_ALLOW_CODE=1` at launch. This switch cannot override dispatch, binding or approval checks. Read `restriction` or `diagnostics` when blocked. Never bypass a restriction through the host shell.

1. Call `taffish_plan_invocation` on the execution connection. For `executionEligible=true`, pass `planId` to `taffish_get_plan_summary` and review the version, arguments, input digests, outputs, image, effective limits and expiry. Send only the original `planId` and `requestKey` to `taffish_request_run_review`. Repeating this call never launches work. Keep the connection open. It retains the latest 16 plans for up to ten minutes from issuance.
2. **The user personally** sets the same `TAFFISH_MCP_STATE` and `TAFFISH_MCP_RUNNER` in a separate terminal in the same workspace. Verify the ID and run the command below. Check the complete program, input digests, image, outputs and limits. Type the requested digest prefix only to approve. Type any other response and press Enter to decline. Never delegate this step to a model or automation.

```sh
"$TAFFISH_MCP_RUNNER" approve REPLACE_WITH_PLAN_ID
```

3. On the original connection, call `taffish_get_run_result` with `requestKey`. While `executionStatus=awaiting_approval`, check `approvalStatus`. For `pending`, wait. For `approved`, send the same pair to `taffish_start_approved_run`. A plan can start at most once. Older clients can keep using `taffish_run_plan`. Its first call requests review and a subsequent call after approval can launch the job. Replan after any change in inputs, source or policy. Query receipts by `runId` or `requestKey`. Never poll with the legacy launch tool. Stay connected while running. On disconnect the server attempts cancellation. Check the receipt first after reconnecting. For `unknown`, an operator must verify that the container and process stopped before handling the state. Never retry automatically.
4. Check `executionStatus`, `exitCode` and `artifactStatus` separately. In `resultDirectory`, `.stdout` and declared output files have sizes and SHA-256 digests. `stderrPath` points to diagnostics. A zero exit can still leave missing outputs. Empty files can be valid. Collection checks the declared files only. Evaluate the contents separately. State includes source, parameters, logs and results.

**Retain the last receipt.** The next launch checks the receipt referenced by `active.json`, even after completion. Removing that run directory alone can block the next launch. To rotate the state directory, confirm that no tasks are pending, running or in an unknown state. Stop all services using the directory, archive it as a whole, then start with a new private directory. Keep the archive private.

Each state directory permits one active run. A fresh `/work` supports a single image or simple shell body with networking disabled, no pull, no host project or home mount and read-only input copies. Use names of 1–128 characters, unique ignoring case. Start with an ASCII letter, digit or underscore. Remaining characters may also include spaces, periods, plus signs and hyphens. Inputs must be regular files with one hard link. Symbolic links are rejected. Directory trees, arbitrary mounts, nested containers, dynamic multi-file collection and Apptainer execution remain outside this runner. Existing CLI semantics are unchanged.

### Set resource limits

The trusted launcher can set `TAFFISH_MCP_LIMITS` to a JSON object such as `{"cpus":4,"memoryMiB":2048,"timeout":300}`. The JSON must fit in 1024 characters with no duplicate keys. Omitted fields retain their defaults. A `taffish_plan_invocation` request can lower those limits with `resources`, for example `{"cpus":2}`. All values must be positive integers. Unknown fields and out-of-range values fail validation. Actual capacity depends on the host and engine. Ordinary CLI compilation is unaffected.

| Field | Default | Configuration range |
| --- | ---: | ---: |
| `cpus` | 1 | 1–16 |
| `memoryMiB` | 512 | 64–16384 |
| `pids` | 64 | 8–512 |
| `timeout` | 60 | 1–3600 |
| `scratchMiB` | 64 | 1–4096 |
| `maxFiles` | 32 | 1–256 |
| `inputMiB` | 8 | 1–64 |
| `totalInputMiB` | 32 | 1–512 |
| `outputMiB` | 8 | 1–64 |

`timeout` is in seconds. `scratchMiB` limits the working directory. `maxFiles` counts inputs and outputs together. `inputMiB` and `totalInputMiB` cap each input and all inputs, respectively. `outputMiB` includes stdout, declared outputs, diagnostics and framing.

See the [interface contract](../../../standards/en/mcp-interface-spec.md), [developer notes](README.md) and the optional [Reproducible Bioinformatics skill](../../../../skills/reproducible-bioinformatics/SKILL.md) by TAFFISH.
