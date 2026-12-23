# TAFFISH Install Metadata Specification

This page defines `taffish.install/v1`, the `install.json` written after app installation.

## Specification Status

| Scope | Status | Notes |
| --- | --- | --- |
| `install.json` location | Draft v0.2 stable | `list`, `which`, `uninstall`, `outdated`, `upgrade`, and `prune` depend on this layout. |
| Core fields | Draft v0.2 stable | Removing or renaming them requires a migration strategy. |
| Command alias refresh | Draft v0.2 stable | Multi-version installation depends on this rule. |
| Source commit reproduction | Draft v0.2 semi-stable | When the index provides `source.commit`, install verifies the checked source commit before building. |
| Package maintenance plan | Draft v0.2 semi-stable | `outdated`, `upgrade`, `install --all`, and `prune` use local metadata plus the local index. |

## File Location

Install metadata is located at:

```text
<home>/apps/<package-name>/<version-id>/install.json
```

The actual cloned or copied taf-app source is stored under:

```text
<home>/apps/<package-name>/<version-id>/source/
```

## Schema

Current schema:

```json
{
  "schema_version": "taffish.install/v1"
}
```

When reading install metadata, consumers currently depend mostly on field presence. Future implementations should check schema more strictly.

## Fields

| Field | Type | Meaning |
| --- | --- | --- |
| `schema_version` | string | Must be `taffish.install/v1`. |
| `installed_at` | string | UTC time, formatted as `YYYY-MM-DDTHH:MM:SSZ`. |
| `scope` | string | `user` or `system`. |
| `name` | string | Package name. |
| `kind` | string/null | App kind, usually `tool` or `flow`. New installs should write it; readers should tolerate older metadata without it. |
| `version_id` | string | `<version>-r<release>`. |
| `artifact_name` | string | Versioned artifact command name. |
| `command_name` | string/null | Unversioned command alias name. |
| `command_file` | string | Actual built command wrapper path. |
| `launcher_file` | string | Versioned launcher path. |
| `command_launcher_file` | string/null | Unversioned alias launcher path. |
| `bin_dir` | string | Directory containing launchers. |
| `install_root` | string | Installation root directory. |
| `source_dir` | string | Source directory. |
| `repository_url` | string/null | Canonical repository URL. |
| `source_url` | string/null | Source URL recorded in the index. |
| `resolved_source_url` | string/null | URL after source rewrite. |
| `source_ref` | string/null | Ref used for clone/copy. |
| `source_commit` | string/null | Commit recorded in the index. |
| `source_commit_actual` | string/null | Actual Git `HEAD` commit observed during install verification. |
| `source_commit_verified` | boolean | True when `source_commit` was present and matched a clean source worktree. |
| `origin_kind` | string/null | Install origin category, for example `hub-index` or `local-project`. |
| `origin` | string/null | Origin value: repository URL for Hub installs, project root path for local project installs. |
| `origin_display` | string/null | Human-readable origin string, for example `[local-project] /path/to/app`. |

## Source Commit Verification

If an index version record contains `source.commit`, `taf install` must verify
the resolved source before calling `project-build`:

1. Resolve `source_url` through source rewrite.
2. Clone or copy the source into the install transaction.
3. Read the Git `HEAD` commit from the resolved source.
4. Require it to match `source_commit`.
5. Require the checked source worktree to be clean.
6. Abort installation on mismatch or dirty source.

This rule lets mirrors and source rewrite preserve the canonical index identity:
the URL used for access may change, but the source commit consumed by the
installer must remain the same. If `source_commit` is absent, install falls back
to the older ref/tag based behavior.

## Launcher Contract

The installer writes two launcher layers:

1. Versioned launcher: `<artifact_name>`.
2. Command alias launcher: `<command_name>`, meaningful when the command name differs from the artifact name.

Launchers are POSIX shell scripts that set:

```text
TAF_LAUNCHER_NAME=<launcher-name>
TAF_LAUNCHER_ARTIFACT=<artifact-name>
```

Then they execute the built `command_file`:

```sh
exec <command_file> "$@"
```

`TAF_LAUNCHER_NAME` lets the wrapper know the command name actually invoked by the user. `TAF_LAUNCHER_ARTIFACT` preserves the exact versioned artifact.

## Command Alias Refresh

In the same scope and bin directory, versions of one App can share a command alias. It selects the newest installed version of that App. Before replacing or removing an existing command, TAFFISH checks its contents against the launcher expected from the installation receipt. A different App’s launcher or a locally edited command blocks the operation, even with `--force`.

The selected home may be a directory alias, including the default user home. A 0.12.0 receipt can retain that spelling while a later receipt names the physical directory. Both participate in alias selection and uninstall fallback when they refer to the same bin directory. PATH checks also recognize either spelling. Existing receipts keep their recorded paths.

For a user install, home/bin can also link to an existing command directory inside the same home, outside TAFFISH's managed data directories. New receipts pin the physical directory. Install, repair and uninstall recognize older receipts that name the link.

When upgrading a 0.12.0 user installation whose home/bin link points outside the home, create a dedicated directory within the home. Copy the regular versioned and alias launchers listed in the old install.json receipts into it, preserving executable permissions. Repoint home/bin to the new directory and check a versioned command and the default alias via home/bin. Keep the original files until verification is complete. Receipts that use home/bin continue to work without editing.

Refresh rules:

1. Scan all install metadata in the same home.
2. Consider only records whose command name and bin dir match and whose `command_file` exists.
3. Select the newest version by version id ordering.
4. Write or update the alias launcher.
5. If no candidate remains, remove the alias launcher.

## Package Maintenance Behavior

`taf outdated`, `taf upgrade`, `taf install --all`, and `taf prune` consume the
same install metadata.

Rules:

1. The local index defines the public latest version.
2. The newest local version is selected by version-id ordering.
3. `origin_kind = local-project` means the install is local/private and should
   not be automatically upgraded from the public index.
4. `kind` may be used for batch filters; readers must fall back to index or
   source metadata when older `install.json` files lack the field.
5. `taf prune` removes old TAFFISH install roots and launchers, but must not
   remove shared Docker/Podman/Apptainer images, caches, or SIF files.

Identify the JSON format by operation when reading a [maintenance plan](../../dev/en/taf-core/hub-maintenance.md).
Check the exit status and individual results even for a preview.

| Preview example | JSON field | Format |
| --- | --- | --- |
| `taf upgrade --all --dry-run --json` | `schema_version` | `taffish.package-plan/v1` |
| `taf install --all --repair --dry-run --json` | `schema_version` | `taffish.repair-plan/v1` |
| `taf upgrade --interfaces --all-installed --json` | `schema` | `taffish.interface-upgrade/v1` |

Ordinary software plans (`taffish.package-plan/v1`) keep the full item list, including current and skipped
items. Human text output may suppress skipped items and report `no changes`
when no local state change is planned.

## Optional interface data

The App receipt remains `taffish.install/v1`. After installing the software, check the exact repository, commit, package and full release ID. For an explicit Index binding use only the selected source. For `bundled`, verify the frozen `docs/interface.cwl` against the binding. For `catalog`, obtain and validate the single archive and its review before adoption. An explicit null offers no description. A private project or an older record without the field can use its own original. Invalid or unavailable data cannot invalidate successful software installation. A dry run never downloads an archive.

Under the version root, `interfaces/current.json` (`taffish.installed-interface/v1`) names a generation in `interfaces/generations/`. Its `provenance_sha256` binds `provenance.json`, which records the App identity, source, profile, revision, length and SHA-256 of `interface.cwl`. Indexed `taffish.interface-provenance/v2` also records scope and Index digest. Catalog adoption stores the original `review.json`, the selected entry, site, repository, commit, manifest digest and verification status. Local and legacy v1 records remain readable. A bundled description does not carry a catalog review.

Only verified English `help-v1` can supply parameters. Receipt-bound development `help-v1-draft5` data can be replaced by a formal description without comparing their revision numbers. Other unsupported data cannot authorize a switch. An intact unsupported record can survive rebuilding as `unsupported_provenance` in `interfaces/blocked.json`, bound by its digest.

For the same release, reject rollback and different bytes at the same revision. On failure keep the verified active copy. An unchanged installation can adopt a new description without rebuilding, updating dependencies or changing launchers. Object retrieval precedes installation locks. Before switching the pointer, recheck the Index identity and site while holding the Index lock.

For an indexed local Git linked worktree, the optional `linked_worktree_interface_blob` receipt field records the blob ID obtained from the verified source commit. JSON null records that the path was absent. An unreadable or unsupported entry is marked `unverified`. Offline repair checks the original bytes against the saved ID without resolving the installed copy of the Git worktree link. Older receipts without this evidence still run the App and report when the description cannot be verified.

If the provenance record is missing or damaged, automatic recovery requires an exact match to its pinned SHA-256. A full App rebuild that cannot restore the pair may leave `interfaces/blocked.json` with the old provenance digest or a null value if the pointer was unreadable. This file guards against an unintended downgrade. Only `current.json` activates a generation. Preserve the backup for manual recovery when no digest can be verified.

The writer saves the validated provenance digest in `interfaces/blocked.json` before publishing a generation. If the pointer disappears, only the exact pinned record can recover it. If both the pointer and the guard are missing while old generations remain, keep the backup for manual recovery. A fresh store with only private staging directories can retry normally.

## Uninstall Behavior

`taf uninstall` should use `install.json` to locate:

1. Install root.
2. Versioned launcher.
3. Command alias launcher.
4. Command file.

During uninstall:

1. Remove the versioned launcher.
2. If the command alias launcher is owned by the current install record, remove or refresh it.
3. Remove the install root.
4. Keep container images and image cache.

If no matching install is found and force is not specified, uninstall should report an error. With force, it may treat the item as skipped.

## Compatibility Requirements

Install metadata is local persistent state. Adding future fields is compatible; removing or renaming fields requires a migration strategy.

At minimum, the following fields should remain readable long-term:

1. `name`
2. `version_id`
3. `artifact_name`
4. `command_name`
5. `command_file`
6. `launcher_file`
7. `command_launcher_file`
8. `bin_dir`
9. `install_root`
10. `source_dir`
11. `origin_kind`
12. `origin`
13. `origin_display`

These fields directly affect `taf list`, `taf which`, `taf uninstall`, and alias refresh.
