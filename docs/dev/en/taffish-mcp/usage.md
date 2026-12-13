# Use AI to inspect, author and run TAFFISH

## Connect in read-only mode first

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

Ask the client to call `taffish_get_version`, `taffish_check_environment` and `taffish_get_config_paths` to check the actual mode, installation scope and backend. Keep credentials out of parameters. Read-only tools can still read local information. Use an appropriate OS account. See [installation, upgrades and runtime terms](../../../../install/README.md).

| Mode | Permissions |
| --- | --- |
| `readonly` | Inspect, look up documentation, compile and preview. No management writes or execution. |
| `classic` (default when unset) | Also create and build projects, update the index and manage installations under existing controls. Install and uninstall default to a preview. Execution is off. |
| `execute` | Management writes are disabled. The built-in runner enables review requests and receipts. Only supported plans can run. |

The launch environment selects the mode. Unknown values fall back to read-only. Switch to `readonly` and reconnect to disable execution. The process starts in the workspace selected by the host. Other file inspection tools retain their existing path permissions.

## Three workflows

1. **Installed App**. Ask “Check the version I installed and explain the inputs and outputs. Stop before running.” Choose the tool by task.

   | Task | Tool and inputs |
   | --- | --- |
   | Find options, defaults and constraints | Call `taffish_get_app_interface` with `target`. Confirm `scope` and the full version including `-rN`. Keep `target` on follow-ups. Select the returned `entry` ID, then a `scenario` key or `parameter` ID. |
   | Check a combination | Use `taffish_plan_invocation` with `kind=app`, `appRef`, `scope`, `interfaceSha256`, `entry`, `scenario` and `values` keyed by input ID. Preserve JSON types, including `0` and `false`. Omit unspecified inputs. |
   | Read wrapper help when the interface is missing | Try `taffish_summarize_app_usage`. Report missing evidence. Never invent an ID, digest or flag. |
   | Preview the wrapper for exact arguments | Pass `target` and the original string array as `args` to `taffish_compile_app_invocation`. This needs a local Index entry and installed source. Compilation checks TAF binding. Whether the underlying tool accepts those options remains unknown. |

   Follow [pagination rules](README.md#installed-app-interfaces) for long descriptions. Apply examples only when requested. Never join `argv` with spaces to form shell text. Preserve any failed checks. Compilation cannot approve a call or establish that it ran.

2. **One-off script**. Open the `reference` topic with `taffish_get_help`. Look up `language`, `arguments` or `shell` as needed. Validate and compile the draft. Have an authorized editor save the `.taf` file. Check the saved file again and plan with `kind=file` and `path`. The example below assumes `demo.taf` and `demo reads.txt` exist in the workspace. Undeclared files are discarded.
3. **Reusable Flow**. Start with `taffish_create_project` in `classic` mode with `kind=flow`, or use `taf new NAME --flow`. Edit source through the host. Use the project directory as `startDir` to check, build the command and check again. Pin dependencies and complete help and interface files. Use a separate `execute` session to plan the saved project with `kind=project` and `startDir`. Flows with nested App calls retain inspection and compilation support. Test their reproducibility separately.

```text
<taffish>
cat 'demo reads.txt' > summary.txt
```

```json
{"kind":"file","path":"demo.taf","inputs":["demo reads.txt"],"outputs":["summary.txt"]}
```

File and project `args` take an array of strings. Set `stdin` to a file in `inputs` or omit it for EOF. Protocol input is never passed through. If an older installation lacks a description, obtain authorization for `taf update` and `taf install APP VERSION --repair`. In `classic` mode, `taffish_update_index` updates only the index by default. Opt into catalog sync with `syncInterfaceCatalog: true` and inspect `interface_catalog.status` separately. Repair and publication stay in the CLI.

## Inspect a Flow without running it

Ask which step reads from a pipe, whether a file may be truncated, and which
parameters the parent already supplies. Start with `taffish_summarize_file`
and the saved `.taf` path. Repeat with `step=1` for local help on the first
inline call. Check the selected version and use `flow.child.help_query` with
`taffish_get_app_interface` if available. Check redirects in order. In `a | b < file`,
`b` takes stdin from the file. A static pipe cannot prove that data flowed.
Inspect a declared `slot` separately. A parent preview leaves
child overrides and forwarding unverified. See the [Flow response fields](../../../standards/en/mcp-interface-spec.md#inspecting-flow-steps).

## Enable local execution only when needed

The runner ships inside `taffish-mcp`. Set `TAFFISH_MCP_RUNNER` to the absolute path of the **same executable** that starts the MCP server. A separate script, Python or a Lisp installation is unnecessary. Use local Docker or local Linux Podman and an existing, verified image. This mode assumes a trusted single-user machine. If the assistant also controls arbitrary commands, a terminal or the review directory under the same account, independent approval cannot be guaranteed. Use read-only mode or isolate those privileges at the OS level.

Verify the executable with `test -x "$TAFFISH_MCP_RUNNER"`. Check that the default engine is local. Docker must use a local Unix socket. Leave `DOCKER_HOST`, `DOCKER_CONTEXT`, `CONTAINER_HOST` and `CONTAINER_CONNECTION` unset or empty in the MCP process, even for local overrides.

Create a new private state directory outside the workspace. Set the following variables in the client launch environment. Replace the example paths, use a canonical absolute state path and supply the full local image ID. The image must provide `/bin/sh`, `ln`, `wc` and `cat`. Use an operator-controlled image, engine and PATH.

```sh
export TAFFISH_MCP_MODE=execute
export TAFFISH_MCP_RUNNER=/absolute/trusted/taffish-mcp
export TAFFISH_MCP_STATE=/absolute/private/taffish-review
export TAFFISH_MCP_ENGINE=/absolute/path/to/docker
export TAFFISH_MCP_IMAGE=REPLACE_WITH_64_HEX_IMAGE_ID
mkdir -m 700 "$TAFFISH_MCP_STATE"
```

Only `help-v1` App entries with `dispatch=program` can proceed to execution review. Entries with `host` or `flow` dispatch are preview-only. By default, review requires an installed tool with a known source commit and a single matching declared image. Files (including the `demo.taf` example above), local projects (`kind=project`), eligible program entries in installed Flow packages and Apps without a source commit or declared image additionally require `TAFFISH_MCP_ALLOW_CODE=1` at launch. This switch cannot override dispatch, binding or approval checks. Read `restriction` or `diagnostics` when blocked. Never bypass a restriction through the host shell.

1. Inspect the proposed inputs and program. Only `executionEligible=true` allows submission. Send just the issued `planId` and `requestKey` to `taffish_run_plan`. The first response is `awaiting_approval`. Keep the session open. It holds the most recent 16 plans for up to 10 minutes from issuance.
2. **The user personally** sets the same `TAFFISH_MCP_STATE` and `TAFFISH_MCP_RUNNER` in a separate terminal in the same workspace. Verify the ID and run the command below. Check the complete program, input digests, image, outputs and limits. Type the requested digest prefix only to approve. Type any other response and press Enter to decline. Never delegate this step to a model or automation.

```sh
"$TAFFISH_MCP_RUNNER" approve REPLACE_WITH_PLAN_ID
```

3. After approval, submit the same two identifiers again. Replan after any change in inputs, source or policy. Use `taffish_get_run_result` with either `runId` or `requestKey`. Stay connected while running. On disconnect the server attempts cancellation. Check the receipt first after reconnecting. For `unknown`, an operator must verify that the container and process stopped before handling the state. Never retry automatically.
4. Check `executionStatus`, `exitCode` and `artifactStatus` separately. In `resultDirectory`, `.stdout` and declared output files have sizes and SHA-256 digests. `stderrPath` points to diagnostics. A zero exit can still leave missing outputs. Empty files can be valid. Collection checks the declared files only. Evaluate the contents separately. State includes source, parameters, logs and results. After confirming completion, export what you need and remove old records manually.

Each state directory permits one active run. Execution uses a fresh `/work` with a single image or simple shell body, networking disabled, no pull, no host project or home mount and read-only input copies. Limits are 60 seconds, 1 CPU, 512 MiB RAM, 64 processes and a 64 MiB working directory. Declare up to 32 flat, non-hidden ASCII filenames, unique ignoring case. Each input may use 8 MiB, all inputs 32 MiB, and returned output and diagnostics share 8 MiB including framing. Directory trees, arbitrary mounts, nested containers, dynamic multi-file collection and Apptainer execution remain outside this runner. Existing CLI semantics are unchanged.

See the [interface contract](../../../standards/en/mcp-interface-spec.md), [developer notes](README.md) and [optional agent guide](../../../../skills/taffish/SKILL.md).
