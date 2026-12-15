# TAF scripts and Flows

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

- With [MCP](mcp.md), use `taffish_get_help` with topic `reference` for syntax, then `language`, `arguments` or `shell` as needed. Validate and compile drafts with `taffish_validate_source` and `taffish_compile_source` using the intended arguments. After an authorized save, reread and check the actual file with `taffish_validate_file`.
- With CLI only, verify the file exists before `taffish FILE.taf [ARGS...]`. A missing file selects stdin. For a project, run `taf check` and `taf compile` from the intended directory. Review the generated shell without executing it. If syntax is uncertain, open the [TAF specification](https://github.com/taffish/taffish/blob/main/docs/standards/en/taf-language-spec.md) and select the matching release tag.

## Make a reusable Flow

For an existing public Flow, follow the [version guide](hub.md#select-one-release) and any linked step help. Preserve each child's pinned release, entry and description identity. If a step is unresolved, say so. A dependency list alone cannot establish runtime order, data transfer or permitted overrides.

Consult `flow` and `project-spec` when available. Inspect the current project before creating another. With authorization, confirm the parent directory, use `taf new NAME --flow` or the `classic` MCP tool `taffish_create_project` with `kind=flow`, and use the created directory as `startDir`. Preserve unrelated edits. Show a patch if the host cannot save.

For child calls inspect `taffish_summarize_source` or `taffish_summarize_file` with a one-based `step`. Check redirects and `flow.child.help_query`. Keep the complete ancestry for nested lookups. Static pipes and provided inputs do not establish runtime transfer or permission to override a child.

Pin dependencies. Document parameters and outputs in `docs/help.md` and complete `docs/interface.cwl` before sharing. Use `taffish_check_project`. If dependency synchronization is needed, `taffish_build_project` requires authorization for the wrapper, snapshot and possible `taffish.toml` rewrites, including removal of stale entries and comments. Recheck and compile the saved project. Record a clean reproduction separately. Sharing needs separate authorization.

## Reviewed execution

Require an existing [verified MCP connection](mcp.md#check-the-connection) with `mode=execute`, `execution_enabled=true`, both run and result tools, and independent human approval. If the AI can issue arbitrary commands as the approving account, control its terminal or write approval state, independence is unproven. If any condition is unmet, provide a reviewable plan and stop. Never switch to shell execution, enable execution or reconfigure the client.

1. Confirm the user wants execution. Self-authored code needs separate authorization. Use [App planning](apps.md#check-an-invocation) or `taffish_plan_invocation` with `kind=file` and `path` or `kind=project` and `startDir` for saved code. Declare arguments, inputs, outputs and stdin as needed. Explain the target, working directory, expected writes and risks.
2. Require the outer `status=ready` and `executionEligible=true`. Submit the issued `planId` and `requestKey` to `taffish_run_plan` once for review. Wait for the user's independent approval. Never run the approval helper, sign, change approval state or bypass a refusal.
3. After approval, repeat `taffish_run_plan` with exactly the same pair. Keep the connection open. Changes require a new plan and approval. On interruption or uncertainty query `taffish_get_run_result` before any retry. Distinguish status, exit code and verified artifacts.
