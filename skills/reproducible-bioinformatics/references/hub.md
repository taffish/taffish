# Public discovery and release help

Use the supplied build or the [official Hub](https://taffish.github.io/) for public questions without local setup. Send only public names and generic terms. Keep private projects, paths, data and logs off the network. Read static text and JSON directly. No JavaScript, MCP or App execution is needed.

## Keep one build

- Treat the directory containing `build-receipt.json` as the build root. Keep the chosen origin **and directory prefix** throughout, including for mirrors and permitted offline copies. Interpret the routes below within that root. Never send a mirror query to production by accident.
- Read the receipt first. Compare the App directory's `index_commit` and `catalog` with the receipt's `index_commit` and `generation`. Check `input_sha256`, `generator`, `preview` and `localOnly` where supplied. Two builds can share an Index and catalog. A build fingerprint cannot stand in for a release's interface digest.
- Before reporting a multi-page result from a live site, reread the receipt and compare the identity including `payload_sha256` when present. For an immutable snapshot retain its verified receipt. If the build changed or evidence conflicts, discard the mixed result and reopen the receipt and exact directory once. If still inconsistent, report the gap and use independent pinned evidence. Compare different builds separately.
- Label `localOnly=true`, `preview=true` or `status=local-candidate` as preview evidence. Cite actual preview paths. Verify publication separately.

## Choose a short route

If the receipt is unavailable or invalid, use the [published Index](#published-index-fallback) when permitted. Older builds can lack individual features. Use available links and skip unsupported branches. Offline, stay with supplied materials and permitted local checks.

| Starting point | Read first |
| --- | --- |
| Known indexed App | `/ai/{app}/index.json`, even for a pinned version. Skip the full directory. |
| Format and goal | `/ai/compare/index.md` → linked format and action. |
| Partial name or task | `/llms.txt` → letters or topics. Try 中文 for Chinese terms. Intersect format and action hits such as `fasta` and `statistics`. |
| Acceptance method | [Comparison guidance](reproducibility.md#choose-a-comparison) and optionally `/ai/knowledge/index.md`. |
| Command, alias, use key or title word | Directory → entries. For a known App, prefer its version lookup. |
| Option or parameter ID | Directory → options. Ignore leading dashes only to choose the letter. Match the full token and case, including short flags. |
| Inventory | `/ai/index.json`. Filter before reading matches into context. |

Follow actual directory links and **Next** through relevant continuations. Never guess shard or guide filenames. If comparison is absent or unhelpful, try topics and entries. A miss, an HTML shell, a broken link or an unsupported schema leaves coverage unknown. Use a verified alternative below.

## Resolve a shared page

Use the file **containing the link** as the base. Each `../` goes up one directory. Both examples below lead to `/ai/pkg/read/item.md` within the build.

| Declaring file | Link in that file |
| --- | --- |
| `/ai/pkg/1-r1/lookup.json` | `../read/item.md` |
| `/ai/pkg/1-r1/commands/check.md` | `../../read/item.md` |

In a lookup page, `shared_paths[original_relative_link]` can give a second path to the same target. Command guides may print the target beside **Read command**. Compare the resolved link to the hint before reading it. On disagreement stop using that evidence. A hint starting with `/ai/` is relative to this build. For a build under `/archive/v1/`, keep `/archive/v1/ai/…`.

Use a host URL resolver or the optional [offline path helper](../scripts/hub-path.sh). With `SKILL_DIR` set to this Skill's absolute directory, pass the two literal paths within the build, excluding any mirror prefix.

```sh
sh "$SKILL_DIR/scripts/hub-path.sh" '/ai/pkg/1-r1/lookup.json' '../read/item.md'
```

It prints a build path only. It accepts plain paths to `.md` and `.json` files under `/ai/` and never fetches anything. Remove the initial slash before joining to the chosen build directory. For other links, including worksheets under `/data/`, use the host resolver with the declaring document. Verify the destination stays inside the chosen build before reading it. Never treat a site path as an absolute local filename.

## Compare candidates

For a disputed recommendation, check what the user wants the tool to **do**. Requiring sorted input does not mean a tool sorts data. Check the first result and the entry that performs the requested action, even if the total match count looks right.

For maintenance, follow the target repository's applicable authoring and review instructions. Trace the source record through the description, generated pages and client cache for one build. If the Hub, an AI page and MCP use the same description, count it as one claim. [Check it independently](reproducibility.md#review-taffish-behavior) against the exact release or a distinguishing example. Keep candidate and published evidence separate.

Keep each row's App, exact release, entry and use together. A format can describe output. Check each finalist's actual use before recommending it. Compare input direction, files versus stdin, required conditions, outputs, overwrite risks and relevant platform or Flow dependencies. Explain which fits and why. If only one fits directly, say so. Label alternatives needing extra work. A listing, platform or smoke result cannot establish success on the user's data.

## Select one release

1. Verify `taffish-hub-app/1`, App and repository. Select `versions[].version` including `-rN` exactly. Only an unpinned new task may use an explicit `default_version`. If ambiguous, clarify the pin or present alternatives. Never choose by position, freshness or richer documentation.
2. For syntax follow `lookup` via the [structured route](#read-an-entry-and-its-parameters). If only Markdown is available, use `guide` to locate the original help. Discard unverified parameter lists, examples and bindings. Read `original_help` or the linked original help at the exact repository and `source_commit`. If needed, [resolve the release in the Index](#published-index-fallback). If the original help cannot verify an option, say what remains unknown. Never borrow a neighboring version or another build's description.
3. `status` identifies the description source (`package`, `catalog`, `local-candidate`) or a gap. Only `status=missing` on this exact row confirms a gap in this build. A null lookup, 404 or absent version leaves that question open. Check `provenance` and available `review` for attribution. `redistribution` concerns distribution only. `entry_coverage` describes entry coverage. Check individual rules and risks separately. Hub `package` corresponds to an Index `bundled` source. A `catalog` binding selects one ZIP for the exact release. Neither proves local adoption.
4. For reproducibility follow [release notes and the blank worksheet](reproducibility.md#record-one-release) independently of description coverage. Resolve `reproduction` and `worksheet` from the App directory file. Use the guide for a worksheet only when the field is absent. A missing description leaves source and environment references usable.

## Read an entry and its parameters

- Check `taffish-hub-lookup/1` and match `app`, `version`, `source_commit`, `profile`, `revision`, `sha256` and `status` on **every page**. Require exactly `help-v1` as the profile. Follow `next` until all `pages` are accounted for. Merge split entries by exact `id` including `#`. If the profile is missing or different, or pages are incomplete, cyclic or inconsistent, discard the chain and use the original help pinned to that release.
- Use `aliases` for discovery only. Read the entry's `guide`, follow **Read command** when linked, and read the selected `uses[key]` section. Several keys can point to one page. Follow linked checks, risks and continuations. On each shared page match the App, profile and status, then the exact release, revision and digest **on one row**.
- For `parameters[]` pair `ids[i]` with `records[i]` in **that group's** `guide`. Read the matching `[number]` and ID. A shared page can contain unrelated definitions. For a flag, use the entry's parameter list to find its ID first.
- An unlisted input is outside a `closed` use's `inputScope` and unresolved for `open`. Check required conditions separately from listed or common inputs. Check types, omission, defaults and conflicts. Examples and resource hints supply neither defaults nor real files. Reassess predicted outputs when customizing a use.
- Fetch `interface` only for exact bindings, complex rules, all examples or unresolved details. Verify `taffish:profile` is exactly `help-v1`, then check the revision and SHA-256 of the **decompressed CWL bytes**. Keep the wrapper separate from the internal program. Prefer a verified `versioned_launcher` over unpinned `command`. Base words alone cannot form a runnable command.

For a published release share `landing.zh` or `landing.en` when available, plus the specific guide or pinned help supporting the answer. For a local task, [verify the installation](local.md) and [resolve the installed IDs](apps.md#resolve-the-exact-interface) before planning.

## Published Index fallback

Use the [official Index](https://github.com/taffish/taffish-index#generated-files) independently of the Hub. Resolve these paths under `https://raw.githubusercontent.com/taffish/taffish-index/main/index/` or read the same files in that repository through a GitHub connector.

- Known command → `commands/<command>.json` → `package`. Check the package's `command.name`. A command's current version cannot replace the user's pin.
- Known package → `packages/<package>.json` → `versions[version_id]`. Here `latest` is the explicit Index default when present. Keep any pin unchanged.
- Unknown package → try interactive Hub search if available, or search public repositories with `org:taffish` and a task keyword. Treat hits as leads. Confirm the package or command in the Index. If feasible, filter `index.json` by keywords, categories, summary and description without loading the full catalog into context.

Verify `source.repository` (owner/repo), `source.commit` and `paths.help` for the release. For GitHub read `https://raw.githubusercontent.com/{source.repository}/{source.commit}/{paths.help}`. Pin linked manuals from that repository to the same commit.

If wrapper help is sparse, use the package at that commit to establish the exact upstream version before consulting its manual. Cite upstream behavior separately. It cannot prove wrapper forwarding, use keys or parameter IDs. State remaining gaps. Index, Hub and installed snapshots can differ. Offline, use only available [local evidence](local.md) or supplied material.

If the requested software remains unconfirmed and the goal is the analysis, continue with [other sources for the same program](environments.md). Keep a question about TAFFISH availability scoped to what was verified.
