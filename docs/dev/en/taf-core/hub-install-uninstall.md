# hub/install, uninstall

`hub/install.lisp` and `hub/uninstall.lisp` manage local installation state for TAFFISH apps.

## Role Of install

`hub-install` installs a package/version from the Hub index into TAFFISH home:

1. Resolve query and version.
2. Resolve source URL and apply source rewrite.
3. Resolve dependencies. Before taking installation locks, prepare the selected descriptions for the targets and any missing dependencies.
4. Clone or copy source.
5. If the index provides `source.commit`, verify Git `HEAD` and clean worktree.
6. Call `project-build` to build command wrapper.
7. Write launcher.
8. Write install metadata.
9. Refresh command alias.
10. After the app succeeds, run `%hub-post-install` to check its interface.

`hub-install-from-project` installs a local/private TAFFISH project without
reading the index. It uses `%read-checked-project` to validate the project and
builds an in-memory record from `taffish.toml`. The same installer records
`[local-project] <PROJECT-DIR>` as the origin. This path does not automatically
install dependencies and accepts only a bundled interface.

## Checking multiple targets

`hub-install-many` resolves all direct targets against one index snapshot before installing any app or dependency. An unknown, ambiguous or duplicate target blocks the batch, including with `--force`. Preview and installation use the same [selection rules](../../../standards/en/hub-index-spec.md#query-resolution). Later failures during download, dependency installation or build can leave earlier successful installations in place.

On case-insensitive volumes, versions that differ only in letter case can share a path. Even `--force` cannot replace a different version at that path. On case-sensitive volumes they can coexist.

If an earlier app installs a later target as a dependency in the same batch, the installer reuses that result only for the same package and full ID. If the dependency pins r1 and the direct target selects r2, both versions are installed. Installations that predate the batch still undergo the normal duplicate check.

## Installation Directory

Install root for a package/version:

```text
apps/<package-name>/<version-id>/
```

Main contents:

```text
source/
install.json
interfaces/                 # optional, specific to this installed version
  current.json
  blocked.json              # recovery pin
  generations/<id>/
    interface.cwl
    provenance.json
    review.json             # v2 catalog selections only
```

User installs place launchers under the user home. System installs use the configured system bin directory. The user paths are as follows.

```text
bin/<artifact-name>
bin/<command-name>
```

The artifact launcher selects the exact version. The unversioned alias selects the highest installed version of that command in the same scope and bin directory, independently of the index recommendation. A successful install builds the wrapper. Verify actual execution separately with the versioned launcher.

## Interface After Installation

The local Index selects the description for the exact App version. An explicit recommendation requires the installed project, scope, receipt, repository, command, version and verified source commit to agree. Only a ready English [`help-v1` description](../../../standards/en/taffish-project-spec.md#app-parameter-description) can be adopted.

| Index `interface` | Installer behavior |
| --- | --- |
| `source: bundled` | Verify the revision, length and SHA-256 of `docs/interface.cwl`. The installed source and frozen copy must agree. For pinned Git sources the bytes must match a regular file in that commit, including when checkout filters apply. |
| `source: catalog` | Use the [selected ZIP](hub-index-query.md#interface-catalog) even if the App ships a file. Check the archive, its two members (`interface.cwl` and `review.json`), their lengths and digests, the review and the release identity. |
| `null`, `status: unknown` or `status: conflict` | Respect the distinction between no recommendation, an unconfirmed choice and a conflict. None authorizes new data. |
| Field absent on a legacy record | Check only the bundled file. Private `--from` installations also use only their own bundle. |

An actual install may fetch the exact version ZIP on a cache miss. It rechecks cached bytes and checks the Index again before publishing. A failed check never authorizes another source. Missing or rejected data leaves a successful App installation in place. Repeating an ordinary install for an existing version does not refresh its data. Use [`taf upgrade --interfaces`](hub-maintenance.md#updating-only-installed-descriptions) for that.

`hub/install-interface-store.lisp` stores the original bytes with provenance and, for new catalog entries, the review. It pins the provenance digest in `blocked.json` before atomically switching `interfaces/current.json`. A valid installed copy remains readable without the Index or shared cache. Uninstall removes it with the version root and leaves the shared cache intact.

## Install Metadata

`install.json` schema:

```text
taffish.install/v1
```

It records:

1. scope.
2. package name.
3. version id.
4. artifact name.
5. command name.
6. command file.
7. launcher file.
8. bin dir.
9. install root.
10. source dir.
11. repository/source/ref/commit.
12. actual/verified source commit when commit verification ran.
13. origin kind/value/display.

`list`, `which`, and `uninstall` all depend on this metadata.

## Source URL And Rewrite

Source URL priority:

1. `source.local_path` in the record.
2. `source.clone_url` in the record.
3. `source.repository_url` in the record.
4. `repository_url` in the record.

Before install, system config source rewrite is applied. The china profile rewrites GitHub source to the Gitee mirror.

If the record contains `source.commit`, install verifies the resolved source
before build:

1. `git rev-parse HEAD` must equal `source.commit`.
2. `git status --porcelain --untracked-files=all` must be empty.
3. A mismatch or dirty source aborts installation and triggers cleanup.

This keeps mirror/source-rewrite installs auditable without mutating app source.

## Dependency Installation

A missing or null `dependencies` means no dependencies. Otherwise the installer expects a mapping from query targets to version selectors. Each selector can be an exact ID, `"latest"`, `"*"`, `""` or `null`. A nonempty array requests each selector in sequence. All four default forms use the target’s [query resolution](hub-index-query.md#hubinfo-target-resolution). A target without a default needs an exact version.

Install recursively installs dependencies and uses `*hub-install-stack*` to detect dependency cycles.

## force And dry-run

`force-p` allows reinstallation of the same App and version. It cannot take over an unrelated directory or command. `dry-run-p` returns only the planned result and does not clone, build, or write files.

The preview adds `:path-effects`, `:install-dependencies-p` and `:dependency-preview` to each installation result. It checks the selected paths for conflicts with recursively required installations. It reports direct dependencies against local records without refreshing aliases. See [package preview fields](../../../standards/en/mcp-interface-spec.md#package-previews) for the JSON equivalents and their limits.

On a forced reinstall, TAFFISH preserves prior generations and recovery pins only for the same verified Hub release, including the scope, repository, package, command, version and commit. A failed rebuild attempts to restore the original root when safe. Check the launcher separately as it may already have been removed.

Before a forced reinstall or full repair, TAFFISH skips the ZIP if it can verify that the active description will be kept at the same or a higher revision. Damaged descriptions can still be retrieved. If the Index changes during a full repair, TAFFISH rechecks the existing description before retaining it. Retry the description update after refreshing the Index.

## Role Of uninstall

`hub-uninstall` finds an installed entry by query and optional version-id, then removes:

1. install root.
2. artifact launcher.
3. command alias, if the alias actually points to this command file.

After uninstall, it refreshes the command alias to point to the newest remaining version. If no remaining version exists, it removes the alias.

## Query Matching

Uninstall can match:

1. package name.
2. artifact name.
3. command base.

Removal uses only local installation records in the selected scope. When several versions match, give a full ID or an exact artifact name. A bare upstream version cannot select a package for removal.

`hub-uninstall-many` checks the direct targets before the first deletion. The CLI accepts `taf uninstall gget kraken2` if both names resolve independently. If `0.30.8` does not name another installed target, `taf uninstall gget 0.30.8` fails without deleting anything, even with `--force`. Repeating `taf uninstall --force gget 0.30.8-r2` still succeeds when the exact version is already absent.

## Modification Guide

When changing install/uninstall, check:

1. Whether `install.json` schema remains compatible with list/which/uninstall.
2. Whether alias refresh handles multiple versions correctly.
3. Whether source rewrite is defined only in the config layer.
4. Whether failure cleanup is complete.
5. Whether recursive dependencies avoid cycles.
6. Whether dry-run produces no side effects.
7. Whether source commit verification still runs before `project-build`.
