# TAF scripts and Flows

## Write and check a Flow

Start from the [two-step example](../SKILL.md#draft-or-read-a-taf-flow). Put a pinned launcher and its arguments between `[[taf:` and `]]`. Put the pipe and file redirects **outside** the calls. Do not add a closing tag. For one required path use `"::$1::"` directly. Use `ARGS` when declaring options and defaults. In a `<shell>` block, shell expressions belong to the generated script.

For example, `left | right < file > log 2>&1` gives `right` its input from `file`. Opening `log` with `>` can truncate it before the command succeeds. Only the second command's stderr joins its stdout. Reversing the last two redirects changes the destination of stderr. Check every stage separately, including redirects that can fail before a later file opens.

For source text use `taffish_compile_source` with `source` and `args` (one string per argument). Compare the generated step calls, pipeline, target path and words with the request. No App installation is needed to draft a pinned example. A missing launcher still blocks a real run. If the same failure recurs, stop permuting syntax. Separate a compiler diagnostic from a host permission failure.

### Shell lines and named options

A plain shell block needs only `RUN`, a line with `<shell>` and the command. Use `ARGS` before `RUN` to give a named option a default.

```taf
ARGS
<(--/-n)name>
World
RUN
<shell>
echo "::name::"
```

Preview with no arguments and with `["--name","Blue Sky"]`. Expect `World` and `Blue Sky` respectively. For a required named option use `<!(--/-n)name>` and omit the default line. For positions use `::$1::` directly. Passing `["one path"]` supplies one value. Include neither the executable name nor shell quoting in that JSON string.

### Read a Flow before changing it

Ignore comment lines. `&&` gates the next command on success and `||` on failure. A child may be compiled before the body reaches that condition. Pipe endpoints are assigned before redirects. Read `2>&1` as copying the **current** stdout. Keep earlier file opens in view even if a later redirect wins. A null `streams` or partial step requires source review. For forwarding, see [wrapper boundaries](#wrapper-arguments-and-mounts).

## Wrapper arguments and mounts

Read the actual TAF at each hop. Preserve the user's exact launcher and filenames. For an authorized preview on a verified standard launcher put `--compile` **first**. Examples below illustrate a simple space only.

For unquoted `emit ::*ARGV*::`, the calling shell strips syntax quotes. TAFFISH joins the words with spaces as shell text for another parse.

| Terminal preview | Generated line | Arguments to emit |
| --- | --- | --- |
| `taf-a --compile -i 'red fox'` | `emit -i red fox` | `["-i","red","fox"]` |
| `taf-a --compile -i "'red fox'"` | `emit -i 'red fox'` | `["-i","red fox"]` |

- For `<taf-app:…>`, inspect the first argument after trimming spaces and tabs. If nonempty and not starting with `-`, the entire joined command replaces the body.
- With supplied tokens in unquoted `::(@:)step::`, each gets shell encoding. Keep `@step: 'red fox'`. Extra inner quotes become filename characters. Scalar `::input::` inserts raw text. Inspect its surrounding quotes.
- Trace variables, substitutions, pipes, redirects, heredocs and stdin through each shell. Verify the generated command and argument boundaries. Never generalize this example to arbitrary text.

Ordinary CLI containers normally map home and the launch directory at the same paths. Check the actual backend, workdir and binds. A symlink to an external file or a `--key=/path` option adds no mount. Check the resolved target and the output parent's mapping and writability. An outer `>` writes stdout on the host. Isolated MCP runs use their own approved mappings. Never broaden access or move data without permission.

Launcher previews use the frozen snapshot. [MCP App compilation](apps.md#check-an-invocation) uses current installed source. Check that they correspond and report differences. Compilation cannot verify access or execution. For unresolved details use `taffish_get_help` by topic and section, e.g. `arguments` → `The Four Paths` or `containers` → `Docker/Podman Runtime Contract`.

## Compose a task

Inspect existing files and project instructions first. Keep the user's orchestrator when replacing a single missing dependency would suffice. Pin exact launcher versions. Identify working directory, inputs, output destinations and overwrite behavior. Preserve shell quoting, argument blocks, redirections and expansion semantics. Never concatenate an argv array with spaces to produce shell code.

For a [mixed workflow](environments.md#keep-a-mixed-workflow-coherent), TAF can express ordinary shell lines with `<shell>`, TAFFISH composition with `<taffish>` and image-based steps with `<container:IMAGE>`. Preserve existing boundaries. Check external requirements separately. Under the current isolated MCP policy, nested `[[taf:...]]` calls are limited to compilation previews. Do not assume access to a host environment inside an isolated plan.

- With [MCP](mcp.md), use `taffish_get_help` topic `flow` for inline calls, `arguments` for binding or `language` for file structure. Topic `reference` lists headings for targeted requests. Validate and compile drafts with `taffish_validate_source` and `taffish_compile_source` using the intended arguments. After an authorized save, reread and check the actual file with `taffish_validate_file`.
- With CLI only, verify the file exists before `taffish FILE.taf [ARGS...]`. A missing file selects stdin. For a project, run `taf check` and `taf compile` from the intended directory. Review the generated shell without executing it. If syntax is uncertain, open the [TAF specification](https://github.com/taffish/taffish/blob/main/docs/standards/en/taf-language-spec.md) and select the matching release tag.

## Make a reusable Flow

For an existing public Flow, follow the [version guide](hub.md#select-one-release) and any linked step help. Preserve each child's pinned release, entry and description identity. If a step is unresolved, say so. A dependency list alone cannot establish runtime order, data transfer or permitted overrides.

Consult `flow` and `project-spec` when available. Inspect the current project before creating another. With authorization, confirm the parent directory, use `taf new NAME --flow` or the `classic` MCP tool `taffish_create_project` with `kind=flow`, and use the created directory as `startDir`. Preserve unrelated edits. Show a patch if the host cannot save.

For child calls inspect `taffish_summarize_source` or `taffish_summarize_file` with a one-based `step`. Check redirects and follow `flow.child.help_query` on a server using the same installation directory. For a declared slot, send `helpQuery` unchanged for child help. Pass `trail` only when selecting the next slot. Static pipes and provided inputs do not establish runtime transfer or permission to override a child.

Pin dependencies. Document parameters and outputs in `docs/help.md` and complete `docs/interface.cwl` before sharing. Use `taffish_check_project`. If dependency synchronization is needed, `taffish_build_project` requires authorization for the wrapper, snapshot and possible `taffish.toml` rewrites, including removal of stale entries and comments. Recheck and compile the saved project. Record a clean reproduction separately. Sharing needs separate authorization.

## Reviewed execution

Resolve each child independently. Slot help identifies the child and its description, but cannot verify the shell argument transfer. Recheck the parent and child evidence after any switch. A replacement receipt requires fresh planning and approval even if the description bytes match.

For a preview, stop before requesting review. For a requested run, [verify the execution connection](mcp.md#check-the-connection), preflight, available launch and receipt tools, and independent human approval path. Require `mode=execute` and `execution_enabled=true`. If a prerequisite is missing or the agent can issue arbitrary commands as the approving account, control its terminal or change approvals, policies or trusted programs, provide a preview only. Never switch to host execution or change the client's permissions.

1. **Plan on this connection.** Use [App planning](apps.md#check-an-invocation) or `taffish_plan_invocation` with `kind=file` and `path` or `kind=project` and `startDir` for saved code. Declare arguments, inputs, outputs and stdin as needed. Local code and eligible Flow code require separate authorization. When supported, `resources` can narrow the configured limits. Report unsatisfied requirements instead of silently changing the task.
2. **Check what will run.** Require outer `status=ready` and `executionEligible=true`. Retrieve the service's summary with `taffish_get_plan_summary` and the issued `planId` if available. Match the digest and expiry. For Apps, check the selected entry against the installed description, including an implicit `#main`. Show the actual version, arguments, workspace, inputs, outputs, overwrite risk, image and limits. A single invocation can cover several files. Additional launches need their own reviewed plans.
3. **Request review once.** When both separate tools are available, use `taffish_request_run_review` with the exact `planId` and `requestKey`. Wait for the user to check the frozen plan and decide in the independent terminal. A repeated review request cannot launch. Never invoke the approval helper, type a response, edit state or treat a client prompt or chat message as the server's approval.
4. **Start only the approved plan.** Read `taffish_get_run_result` by `requestKey`. With `executionStatus=awaiting_approval`, wait while `approvalStatus=pending`. Once `approvalStatus=approved`, call `taffish_start_approved_run` with the same pair. On older services offering only `taffish_run_plan`, its first call stages review and the same call after independent approval can start execution. Never poll with this legacy call. Stay on one route. Stop after denial. For changed, expired or evicted plans or a lost connection, an unstarted task needs a fresh plan and approval.
5. **Verify the outcome.** Keep the connection open. After interruption, reconnect to the original workspace and check `taffish_get_run_result` with the recorded `runId` or `requestKey` before deciding what remains. A cancellation request alone cannot prove termination. Never replay an uncertain launch. Report `executionStatus`, `exitCode`, `artifactStatus` and the [content check](reproducibility.md#verify-the-result-at-the-right-level) separately. Keep private logs local.
