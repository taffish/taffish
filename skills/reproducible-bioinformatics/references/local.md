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

## Requested maintenance

- Before changes, identify the scope, effects and user authorization. Preserve download verification and leave runtime license acceptance to the user. After installation or an upgrade, verify `taf`, `taffish` and `taffish-mcp` with `--version`. Recheck any connected host separately.
- `taf doctor --json` diagnoses the environment. `--init` writes directories. Missing evidence is insufficient to diagnose corruption.
- MCP management requires a confirmed [`classic` connection](mcp.md#check-the-connection) and permission for the specific change. `taffish_install_app` and `taffish_uninstall_app` default to `dryRun: true`. Review the preview and verify authorization before applying with `dryRun: false`.
- `taf update` refreshes local metadata. In `classic` MCP, `taffish_update_index` needs `syncInterfaceCatalog: true` to include the catalog. Neither operation upgrades installed Apps. Preview an installation with `taf install APP VERSION --dry-run` and check the resulting identity with `taf which` after an authorized change.
- For a missing interface on a verifiable indexed installation, the CLI repair sequence uses `taf update` then `taf install APP VERSION --repair`. For system scope use `taf update --system` then `taf install --system APP VERSION --repair`. Preview by adding `--dry-run` to the **repair** command only. Never reinstall or switch releases to simulate repair.
