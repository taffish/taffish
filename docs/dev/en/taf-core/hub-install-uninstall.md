# hub/install, uninstall

`hub/install.lisp` and `hub/uninstall.lisp` manage local installation state for TAFFISH apps.

## Role Of install

`hub-install` installs a package/version from the Hub index into TAFFISH home:

1. Resolve query and version.
2. Resolve source URL and apply source rewrite.
3. Resolve dependencies.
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
  generations/<id>/
    interface.cwl
    provenance.json
```

User installs place launchers under the user home. System installs use the configured system bin directory. The user paths are as follows.

```text
bin/<artifact-name>
bin/<command-name>
```

The artifact launcher selects the exact version. The unversioned alias selects the highest installed version of that command in the same scope and bin directory, independently of the index recommendation. A successful install builds the wrapper. Verify actual execution separately with the versioned launcher.

## Interface After Installation

`hub/install-interface.lisp` checks the installed identity and prefers the
original `docs/interface.cwl`. The source and frozen copy must agree, and
the document must pass the shared static checks as `ready`. A template,
invalid file or unsupported profile is reported and prevents catalog fallback.
An installed legacy description retains its original profile. Do not reinterpret
it as [`help-v1`](../../../standards/en/taffish-project-spec.md#app-parameter-description).

For a pinned Git source, the regular file in the selected commit must match the installed bytes, even when checkout filters apply. An ignored file absent from that commit cannot qualify as bundled. A confirmed absence allows lookup in the same scope's [local catalog](hub-index-query.md). Without local Git objects, a verified legacy receipt can support this lookup only if both the source and the frozen copy lack the file. The canonical repository,
app name, complete version including `-rN`, command and verified source commit
must match exactly. The reader checks the selected CWL and approval record
offline. Missing or rejected data does not roll back a successful app install.
Run `taf update` to refresh the catalog, then use
[`taf install APP VERSION --repair`](hub-maintenance.md) for an existing version.
Ordinary repeat installation retains its duplicate check.

`hub/install-interface-store.lisp` writes the original bytes and provenance
as a pair, then atomically switches `interfaces/current.json`. The installed
copy remains readable without the shared catalog. Uninstall removes it with
that version's root and leaves the shared catalog intact.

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

`force-p` allows replacing an existing install root or launcher. `dry-run-p` returns only the planned result and does not clone, build, or write files.

The preview adds `:path-effects`, `:install-dependencies-p` and `:dependency-preview` to each installation result. It examines direct dependencies against the local index and paths without refreshing aliases. See [package preview fields](../../../standards/en/mcp-interface-spec.md#package-previews) for the JSON equivalents and their limits.

On installation failure, written launchers and install root are cleaned up to avoid half-installed state.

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

If multiple versions match and no version-id is specified, the user is asked to specify the version explicitly.

## Modification Guide

When changing install/uninstall, check:

1. Whether `install.json` schema remains compatible with list/which/uninstall.
2. Whether alias refresh handles multiple versions correctly.
3. Whether source rewrite is defined only in the config layer.
4. Whether failure cleanup is complete.
5. Whether recursive dependencies avoid cycles.
6. Whether dry-run produces no side effects.
7. Whether source commit verification still runs before `project-build`.
