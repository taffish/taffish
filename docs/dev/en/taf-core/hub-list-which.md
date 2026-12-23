# hub/list, which

`hub/list.lisp` lists installed Apps or Apps in the cached index. `hub/which.lisp` locates the files for a specific installation.

## hub/list

`hub-list` supports two modes.

| Mode | Meaning |
| --- | --- |
| `:local` / `:installed` | List locally installed Apps. |
| `:online` / `:index` | List Apps in the cached index. |

The CLI defaults to `taf list --local --user`. Both modes accept `--system`,
`--limit` and `--json`.

## local list

`taf list --local` scans `apps/*/*/install.json` under the selected home.
It sorts installations by package name, with newer versions first within each
package. Each item in the JSON output includes the following fields.

| Group | Fields |
| --- | --- |
| Identity | `name`, `version_id`, `kind`, `artifact_name`, `command_name` |
| Paths | `launcher_file`, `bin_dir`, `command_file`, `install_root`, `source_dir`, `metadata_file` |
| Source | `repository_url`, `source_ref`, `source_commit`, `origin_kind`, `origin`, `origin_display` |
| Installation | `installed_at`, `launcher_exists`, `install_root_exists`, `metadata_exists` |

## online list

`taf list --online --json` reads the selected home’s cached `index/current.json`.
Run `taf update` in the same scope to refresh it. The list contains one item
per package, sorted by `name`.

- `versions` lists version IDs in descending order. `latest_version_id` is the
  [index recommendation](../../../standards/en/hub-index-spec.md#package-entry)
  from `latest`. It can differ from the first version or be `null`.
- For `kind`, `command_name`, `repository_url` and `container_image`, the list
  uses the recommended version’s record. If that record is unavailable, it
  uses the first listed version when available. The package entry can also
  supply the command and repository URL.

This fallback only supplies display fields. When `latest_version_id` is `null`,
`taf info` and `taf install` require an explicit version if you query by package
name. Choose an ID from `versions`, for example `taf info my-tool 0.1.0-r1`
and `taf install --dry-run my-tool 0.1.0-r1`.

## JSON Schema

The JSON output of `hub-list` uses this schema.

```text
taffish.list/v1
```

Use `total` for the number of matches before applying `--limit` and `shown`
for the number of entries returned in `items`.

## hub/which

`hub-which` looks up one installation and reads its source and origin metadata.
It checks whether the launcher, command file, install root, source directory
and metadata file exist. The `bin_in_path` field indicates whether `bin_dir`
is on `PATH`. Use `command -v` to check which launcher the shell selects.

If the initial lookup finds no match, `taf which` checks the installation
records again using the same read-only inspection as the App interface query.
Only a completed check can establish that a version is absent in the selected
scope. For an invalid installation record, check the receipt. If the message
includes `inspection-failed`, check the scope and read permissions before
retrying. An incomplete check alone does not justify a repair.

Successful JSON output uses this schema.

```text
taffish.which/v1
```

The `interface` field reports local evidence for this version without reading the Index or downloading a description. Check `status` and `reason` first. For a ready description, compare `source`, `revision`, `profile`, `sha256`, `provenance_sha256` and `review`. The provenance can change even when the CWL bytes are identical. Use [`taf outdated --json`](hub-maintenance.md#updating-only-installed-descriptions) to compare with the current Index.

## which Matching Rules

`taf which` and `taf uninstall` match the package name, versioned artifact name
or base command name. If several versions match, specify a version ID, as in
`taf which --json my-tool 0.1.0-r1`, or use the exact artifact name,
`taf which --json taf-my-tool-v0.1.0-r1`.

When passing a version as a separate argument, the CLI strips one leading
lowercase `v` as the tag prefix. If the version ID itself is `v0.1.0-r1`,
pass `vv0.1.0-r1` to preserve the first letter of the ID.

## Modification Guide

When changing list/which, check:

1. Whether install metadata fields changed.
2. Whether JSON schema needs upgrading.
3. Whether multi-version sorting is consistent with install alias logic.
4. Whether PATH checks match bin rules in system/home.
