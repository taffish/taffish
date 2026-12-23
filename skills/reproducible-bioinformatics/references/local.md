# Local evidence and setup

Use these checks for TAFFISH. For an [existing external environment](environments.md), start with its own records. Check the intended machine and project. A terminal, an IDE and a connected MCP server may see different PATHs or homes. Use the smallest relevant query. Read `taf help COMMAND` for syntax supported by the installed version.

| Question | Read-only CLI |
| --- | --- |
| Is the package manager available? | `taf --version` |
| What is installed in this scope? | `taf list --local --json` |
| Which exact launcher, files and source are recorded? | `taf which --json APP VERSION` |
| What does the cached Index know? | `taf search --json NAME` and `taf info --json APP VERSION` |
| Is that cache consistent? | `taf doctor index --json` |
| Are the local files present? | `taf doctor hub --json APP` |

For `taf which` and `taf info` use the exact artifact name alone when known. Otherwise replace `APP VERSION` with the package and full selector including `-rN`. One leading lowercase `v` is a tag prefix. For ID `v1.2.3-r1` pass `vv1.2.3-r1`. Verify the returned `version_id`.

## Shared installations

Check where the Agent actually runs. A remote model service and a local Agent can see different files. User and system Skill links can coexist. Check which physical Skill and server the Agent selected before relying on results.

Scope defaults to `user` even when the server executable is system-wide. For shared Apps include `--system` on the relevant CLI command or send `scope=system` to MCP tools that accept it. If the scope is unknown, check both as needed using the current account. Resolve ambiguity before selecting an installed release. A missing record in one scope leaves the other scope unknown.

When moving from the [public release](hub.md) to this machine, check `scope`, `name`, `version_id`, `repository_url`, `source_commit` and the basename and existence of `launcher_file`. Check PATH resolution separately. A private project can differ under the same version label. Flag discrepancies, preserve the installed snapshot and [check its interface](apps.md#resolve-the-exact-interface) if possible. CLI metadata alone cannot confirm matching parameter definitions.

`taf list --online --json` reads the **local cache**. A search miss can reflect stale data or different terminology. Offline, prefer verified snapshot help at `<source_dir>/target/.<artifact_name>/docs/help.md` when available. Check installed metadata and the cached Index separately. A standard wrapper handles `--help` itself. Forwarding `-- --help` may start a container.

## Missing commands

Check just the needed executable with `command -v`. Common TAFFISH locations are `$HOME/.local/bin` and `/usr/local/bin`. A custom `--bin-dir` or a different host can explain a lookup failure. For a trusted absolute server path use [the launcher override](mcp.md#launcher-diagnostics). If MCP is absent, continue with available CLI evidence. If local use requires a missing installation, offer the [official installation instructions](https://github.com/taffish/taffish#quick-install). For knowledge alone, use the Hub without installation.

## Identify a development build

For a maintenance or review request, first identify the target repository, applicable `AGENTS.md` files, current contract and requested change. An ordinary lookup in a checkout stays a lookup. For a disputed result, [set the expected behavior](reproducibility.md#review-taffish-behavior) independently.

1. Record the relevant revision, working changes including new files and build input manifest if available. Match the tested binary to that build using its digest. A local candidate, an installed package and a published release can share a version.
2. Compare the actual Skill directory, service, working directory, installation scope and PATH resolution. The versions in `taffish_get_version` describe the server build. Verify the external commands separately.
3. If supported, request `includeIdentity=true` on `taffish_get_version` for the intended `scope` (default `user`). Check `identity.executable`, `startup_file_unchanged`, `startup_sha256` and `disk_sha256`. Distinguish the file observed at startup from the file now on disk. Neither digest measures the process in memory. Compare `receipt_mcp_sha256` with the executable digest. The separate `receipt_sha256` identifies the installation record itself. Leave absent values unknown. Keep local paths private.
4. Compare the same minimal input through the relevant entry points. Name the first divergence and the evidence required to narrow it further. Use authorized host tools for source inspection and edits. A request to review permits no implicit changes to code, installations or the Hub.

## Requested maintenance

- Before changes, identify the scope, effects and user authorization. Preserve download verification and leave runtime license acceptance to the user. After installation or an upgrade, verify `taf`, `taffish` and `taffish-mcp` with `--version`. Recheck any connected host separately.
- `taf doctor --json` diagnoses the environment. `--init` writes directories. Missing evidence is insufficient to diagnose corruption.
- Prefer `taffish_plan_install` and `taffish_plan_uninstall` for previews where available. Omit `dryRun` on these tools. Otherwise `taffish_install_app` and `taffish_uninstall_app` on a confirmed [`classic` connection](mcp.md#check-the-connection) default to `dryRun: true`. Send either `target` or `targets`. Use `version` only for one target. Check the resolved versions and scope. When present, read `dependency_preview` for direct dependencies and `path_effects` for possible replacements in each installation result. Flag unresolved or unverified effects. Missing fields on older services leave those effects unknown. Apply with `dryRun: false` only on `classic` with permission for that change. Use existing authorization when it covers the effects. Recheck the resulting installation independently.
- Preview an install with `taf install APP VERSION-ID --dry-run`. An upstream version alone selects the highest packaging release of that exact version. Keep the resolved full ID for reproduction. An actual install may fetch the selected catalog ZIP. Verify the result with `taf which`.
- With permission, `taf update` refreshes the Index and small v2 manifest. In classic MCP the manifest is opt-in via `syncInterfaceCatalog: true`. Neither changes installed descriptions. Compare `taf outdated --json` fields `interfaces[].active` and `recommended`.
- For a healthy App preview `taf upgrade --interfaces APP VERSION-ID`. Add `--yes` only with approval. Use `--all-installed` instead of a target only for an explicitly authorized batch. If software also needs repair, preview `taf install APP VERSION --repair --dry-run`. Remove `--dry-run` only with approval. Keep `--system` on every step for system installs. Do not reinstall to simulate repair.
