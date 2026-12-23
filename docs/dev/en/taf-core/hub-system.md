# taf-core Hub System

`taf-core/hub/` implements the local Hub client for discovering, installing and maintaining Apps.

## Role

The Hub client reads the published Index and optional interface catalog, manages
local App installations and exposes their verified descriptions to other modules.
It delegates TAF compilation to `taffish-core`.

## Core Files

| File | Role |
| --- | --- |
| `i18n.lisp` | Register Hub/package human messages and map stable plan/status values to localized presentation. |
| `update.lisp` | Save the local Index and its origin, then optionally sync the [catalog manifest](hub-index-query.md#interface-catalog). |
| `catalog-common.lisp`, `catalog-manifest.lisp`, `catalog-fetch.lisp` | Bound I/O, validate declarations and fetch the manifest or a single version ZIP. |
| `catalog-cache.lisp`, `catalog-object.lisp` | Recheck Index authorization and cache the manifest and individual ZIPs by digest. |
| `catalog-verify.lisp`, `catalog-history.lisp` | Check the ZIP, release identity, CWL and review, then guard against changes at the same revision. |
| `info.lisp` | Load index and resolve package, command, artifact, version. |
| `search.lisp` | Search index. |
| `install.lisp` | Install Hub packages. |
| `install-interface.lisp` | Prepare and validate the bundled file or ZIP selected for the exact release. |
| `install-interface-store.lisp` | Read and publish an installed generation with its provenance and any review. |
| `interface-status.lisp`, `interface-upgrade.lisp` | Compare active and recommended descriptions, then preview or apply [description updates](hub-maintenance.md#updating-only-installed-descriptions). |
| `installed-view.lisp` | Resolve an installed version or verified alias in one scope and check the receipt, launcher, snapshot and active description. |
| `flow-help.lisp` | Look up one child by source step or declared slot using local `help-v1` descriptions. |
| `invocation.lisp` | Compile a local file, project or frozen App source for an isolated MCP plan. See the [interface API](../api/taf-core-api.md#interface-api). |
| `uninstall.lisp` | Uninstall packages. |
| `list.lisp` | List local installations. |
| `which.lisp` | Locate commands or install paths. |
| `upgrade.lisp` | Plan and apply outdated/install-all/upgrade/prune operations. |
| `diagnostics.lisp` | Share read-only installation/index evidence classification and safe recovery guidance. |
| `repair.lisp` | Classify explicitly requested repair targets without weakening source, identity or path checks. |

## Index Contract

`hub/info.lisp` currently expects the local index schema:

```text
taffish.index/v1
```

The index is one of the most important external contracts of the Hub system. It
connects GitHub/Gitee releases, local installation state, `taf` query behavior,
container digest/platform metadata, and declared smoke metadata.

## Version Selection And Safe Pruning

Online selection and local ordering are separate:

- By default a package name selects `packages[name].latest`. A command name
  uses `commands[command].version` when set, falling back to the package
  default if missing or null. An artifact name pins its exact version.
- For a specific upstream version, `taf info APP VERSION` and ordinary
  `taf install APP VERSION` select the highest numeric packaging release
  for that exact version, including prereleases. See [query resolution](../../../standards/en/hub-index-spec.md#query-resolution).
- With `latest: null`, the package has no default. Select a version explicitly
  or use an exact artifact. For software selection, `taf install --all`,
  `taf outdated` and `taf upgrade` follow the package default and never infer one from the largest indexed version.
- If that exact target is installed, maintenance considers its version current;
  separate validation evidence determines warnings or blocked writes.
  Otherwise a newer local version is kept; bulk maintenance never downgrades it.
- `taf-core/version.lisp` provides internal shared comparison for Hub ordering,
  aliases, maintenance, and publish's diagnostic tag ordering. Numeric components
  are integers (`a.7.10 > a.7.3`, `rc.10 > rc.2`, `r10 > r9`). A numeric core's
  final release ranks above its prereleases; build metadata does not affect
  precedence. Numeric cores may have other than three components, and natural
  numeric comparison also handles suffixes such as `rc10` and `rc2`.
- Opaque versions with matching nonnumeric structure can be naturally compared.
  Other formats have a deterministic display order but are not reliable upgrade
  or deletion evidence. Maintenance reports an error rather than guessing an
  upgrade when ordering is uncertain. Equal precedence is not equal identity.
- The unversioned command alias still follows the newest locally installed
  version under this ordering, independently of index availability or latest.

`prune` first requires an installed, valid, same-source index.latest. It verifies
the retained wrapper, frozen snapshot, and launcher without executing them. A
missing index/record/target, invalid target, or private local-project group is
skipped, not replaced with a local maximum. Among eligible entries, only
reliably older versions from the same canonical repository are removed. Unknown
or conflicting origins, newer versions, and ambiguous/equal-precedence identities
are protected. Legacy installations without the build validation manifest cannot
serve as verified retention targets or deletion candidates. Any unverified,
invalid or unknown recognized version protects the maintenance group from automatic cleanup.
Use `taf doctor hub APP --verbose` in the matching scope before choosing an
explicit exact-version `install --repair --dry-run` plan; back up local changes
and confirm the source. Repair is opt-in and never triggered by doctor. `--all --repair`
selects installed index.latest only. `--all-installed --repair` selects all local
installed versions, including historical versions. Neither selector installs
missing versions or dependencies, or upgrades software. Verified builds stay in place
but their descriptions can change. Any blocked target stops
the whole batch before writes. See [repair policy](hub-maintenance.md#explicit-repair).

`--prune-old` applies this policy only within the selected batch after successful
installation or confirmation of a valid current target. A failed installation
does not enter cleanup. Dry-run and MCP planners never delete files. Cleanup
does not remove container images and is not dependency-aware garbage collection:
an older command explicitly referenced by a Flow may still be needed. Review
the plan before using `--yes`.

## GitHub And Gitee

In the current project design, the GitHub organization is `taffish` and the Gitee organization is `taffish-org`. These are not the same name and should not be mixed in code or docs.

The Gitee mirror mainly serves access stability for users in China. The Hub system and system config layer need to support source rewrite or index URL configuration so users can have consistent `taf` behavior under different network environments.

## Relationship With System Config

Hub behavior reads system config, such as:

1. index URL.
2. source rewrite rules.
3. GitHub/Gitee host and owner.
4. User-overridden environment variables.

These defaults are mainly maintained by `taf-core/system/config.lisp`. Hub files should not hardcode mirror rules everywhere.

## Modification Guide

When changing the Hub system, check:

1. Whether index schema changes.
2. Whether local cache paths change.
3. Whether install, uninstall, list, which, outdated, upgrade, and prune remain consistent.
4. Whether GitHub/Gitee mirrors resolve correctly.
5. Whether errors help users distinguish network issues, index issues, and package issues.
6. Whether localized text remains isolated from index/install JSON, plan values,
   source URLs, and raw git/curl output.

For a change to App descriptions, check [catalog synchronization](hub-index-query.md#interface-catalog)
and [installation](hub-install-uninstall.md) separately. Updating the catalog
leaves existing installations unchanged.
