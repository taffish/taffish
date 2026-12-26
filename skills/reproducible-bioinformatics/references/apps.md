# Inspect an installed App

Use available [MCP](mcp.md) tools for structured lookups. [Search](local.md#search-the-index) only for discovery. With CLI access alone, use the [installed snapshot and release help](local.md#shared-installations), stating which checks remain unavailable.

For help-v1, a complete form uses the declared CWL default for an absent key or an explicit `null`. Only the latter is `supplied`. A non-null effective value is `defined`. Check actual binding for `emitted`. Preserve zero, false and empty strings. A native default or an example does not supply a value. For incomplete forms leave unresolved values unknown.

## Keep evidence with its release

For writing a pinned inline call, use the [TAF syntax guide](workflows.md) first. A draft does not require the App to be installed. For a local check start with `taffish_locate_app` or `taf which --json APP VERSION`. Check the versioned launcher's presence separately from PATH visibility. Read the interface status, reason and source. A repository URL, installation receipt or help file alone cannot establish structured help. A null source cannot identify a provider. For parameter questions query the active interface.

For a combined question, use one line per exact package version and scope. Report only the requested facts. Cite the returned field or file for each one.

| Question | Evidence | Limit |
| --- | --- | --- |
| Does this snapshot describe the options? | Exact Hub version's `status` and verified `help-v1` lookup | With Markdown alone, [check the original help](hub.md#select-one-release). Only `missing` confirms a description gap. Check publication separately. |
| Is it installed here? | `taffish_locate_app` or `taf which` with matching `version_id` and launcher evidence | A generic error leaves installation unknown. An explicit not-installed result applies only to that pin and scope. |
| Can I query the installed options? | `taffish_get_app_interface` for the same pin and scope | `unavailable` with `reason=missing` means the local interface is missing. The launcher may still be installed. |

For both MCP lookups prefer the returned `artifact_name` or `appRef` as `target` and omit `version`. Otherwise pass the package and a selector such as `{"target":"pkg","version":"1.2.3-r1","scope":"user"}`. The selector strips one leading lowercase `v`. For ID `v1.2.3-r1` send `vv1.2.3-r1`. Sending `v1.2.3-r1` selects `1.2.3-r1`. Preserve uppercase `V`.

Check the returned `version_id`, `appRef` or full `app.version` against the original ID. On conflict check the machine, scope and selector. Never substitute another version. Do not repeat a completed lookup or invent absent fields such as `ok`.

## Resolve the exact interface

1. Call `taffish_get_app_interface` with `target` and the same scope. Resolve multiple matches using the project or receipt. Confirm the returned App and keep the same selectors on follow-ups. Require `profile: "help-v1"` on the assembled response before using its fields for planning. For an unknown profile, stop typed planning and consult same-version help.
2. When coming from the [Hub](hub.md), compare the installed origin and launcher where available. Match local `commit` to `source_commit`, then `profile`, `revision` and local `interfaceSha256` to the public `sha256`. Even the same source commit can have another description. Report missing or conflicting evidence. Keep local facts separate and drop public assumptions before planning.
3. Pick an actual local `entries[].id`. If `explicitEntryRequired` is true, select an entry explicitly. Query it with `entry`, then use a returned `scenario` key or `parameter` ID for details. Keep the returned `interfaceSha256` and `provenanceSha256` together for follow-up queries and typed previews when supported. Restart on either mismatch. To check a parameter against a use, select `scenarios[].key` from the entry response and send it as `scenario` with `parameter`. Never construct local identifiers, digests or approval state from web pages.
4. Check `reason`. For `inspection-failed`, report which check is blocked and preserve any independent launcher evidence. Ask for a permitted check on the intended host. Never infer absence or damage from a probe failure. For missing descriptions try `taffish_summarize_app_usage` or pinned public help, checking truncation and version. Stop on unresolved identity. Do not refresh or repair during lookup.

For a usage summary, set `includeHelp=false` if you just need the wrapper analysis, or bound the excerpt with `helpMaxBytes` in UTF-8 bytes. Check `main_analysis.status` even when `ok` is true. Only `complete` confirms successful static analysis. With `unavailable` or `error`, keep the help and verified metadata, describe the gap and leave arguments or Flow details unknown.

When [investigating conflicting reports](reproducibility.md#review-taffish-behavior), separate the Index recommendation, actual launcher or alias, wrapper snapshot, installed project's declared main file and upstream entry. Preserve the full wrapper release, scope, source commit, description revision, `interfaceSha256`, `provenanceSha256` and review evidence when available. A private installation cannot inherit a public source claim from a matching name.

## Limit and continue

When supported, use `compact=true` to browse entries and scenario keys or read one parameter. It preserves the definition and `defaultLexemes` but omits evidence, full rules and effects. Never treat an omitted constraint as permission. Read the full scenario for planning. A selected scenario or slot retains full semantics even in compact mode.

Prefer a focused `query`, entry or parameter. The row `limit` defaults to 10, maximum 30. One row can still be large. If advertised, `pageBytes` limits the encoded JSON body to 2048–16384 bytes (default 4096 compact, 16384 full). The RPC envelope is larger. After truncation restart with a smaller budget or a narrower selection.

For pagination keep the **same live server process**, original selectors, `compact`, `pageBytes` and explicitly supplied defaults. Keep omitted options omitted. Pass `nextOffset` as `offset` and `nextCursor` as `cursor`. Repeat the returned `queryId`, `interfaceSha256` and, when supported, `provenanceSha256`. A changed selector starts a new query. If a page has `fragment`, the cursor can advance while the offset stays fixed. Assemble fragments in order and verify the UTF-8 `frameSha256` before parsing the frame. A fragment is incomplete.

After EOF, an expired cursor or changed evidence, discard `queryId`, `cursor` and `offset`. Start a fresh, narrower query. If the host cannot keep the connection or verify a split response, use matching release help and report the limitation. Never claim full coverage from a partial page.

## Move a wrapper call

Read the pinned launcher's help. For long help, search by topic (e.g. `taf-suite-v1.0-r1 --help | grep -inE 'report|title|quot'`) and read the surrounding sections. Verify the wrapper body. Do not infer a program from an App name.

Suppose `taf-suite` selects `taf-suite-v1.0-r1` with a `<taf-app:container:…>` body of `suite ::*ARGV*::`.

- `taf-suite --version` shows package metadata. `taf-suite -- --version` runs the upstream program here and may start a container.
- `taf-suite suite report` and `taf-suite -- suite report` run the subcommand. Both `taf-suite report` and `taf-suite -- report` try a program named `report`. A standalone program like `solo` needs no `suite` prefix.
- For preview replace the launcher's leading `--` with `--compile`. **`-- --compile` selects execution.** Inline calls insert `--compile` themselves. Copying the launcher separator after it would generate `suite -- suite report` here.

Keep the tool's own `--` in every form. For the same pin and source, a direct `taf-suite -- suite report -- x` maps to shell preview `taf-suite --compile suite report -- x`, inline `[[taf: taf-suite-v1.0-r1 suite report -- x ]]` and MCP compile `args` of `["suite","report","--","x"]`. Check [literal values](workflows.md#wrapper-arguments-and-mounts) at the next shell.

## Check an invocation

Use `taffish_plan_invocation` with `kind=app`, the returned `appRef`, `scope`, `interfaceSha256`, `entry`, `scenario` and `values` keyed by declared input IDs. When supported, pass `provenanceSha256` from the same local response to pin the source and review evidence. Omit unspecified inputs, retain types including `0` and `false`, and separate files from stdin and stdout from file writes. Examples are not defaults. Preserve argument boundaries.

Check `status` and `executionEligible`. Read `binding.diagnostics` and `binding.assessment.effects`, or `diagnostics` and any `assessment.effects` when binding is blocked. Missing evidence cannot exclude overwrite risks. A hypothetical `context`, even empty, limits a call to preview. Omit it when making no assumptions. Stop on unresolved inputs or a rejected plan.

Never prequote typed `values`. For an explicit [wrapper preview](workflows.md#wrapper-arguments-and-mounts), `taffish_compile_app_invocation` needs an indexed App and installed source. Supply `target` and the actual post-shell string array as `args`. Keep literal characters. Omit terminal syntax quotes and launcher controls such as `--compile`. Compilation checks TAF binding only. Upstream option validity remains unknown. Never bypass a failed plan.
