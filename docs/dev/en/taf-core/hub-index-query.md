# hub/update, info, search

These files handle Hub index acquisition, loading, target resolution, information display, and search.

## Role

The Hub index is the directory of the TAFFISH ecosystem. `hub/update` stores a remote or local index in TAFFISH home, `hub/info` resolves package/version records from queries, and `hub/search` searches packages in the index.

## hub/update

`hub-update` selects a home and reads the index from a local path, `file://`
or HTTP(S). It checks the original bytes for UTF-8, rejects duplicate JSON keys
and validates the top-level schema before saving a snapshot and atomically
replacing `index/current.json`. The byte count is the length of the original UTF-8 input. Before saving, a writer rechecks both the previous Index digest and its origin record under the update lock. A competing switch between the local and official source classes wins even when its Index bytes are identical.

Index URL priority:

1. Explicit `index-url`.
2. Environment variable `TAFFISH_INDEX_URL`.
3. Runtime variable `*taffish-index-default-url*`.
4. `[index].url` in the [effective configuration](../../../standards/en/system-config-spec.md#config-merge-order).
5. The built-in GitHub URL from `%default-index-url`.

For step 4, read the system configuration first, then the personal configuration
for user scope only. Apply the file named by `TAFFISH_CONFIG` last in either scope.
A later file overrides an earlier URL only if it sets `[index].url`.

Downloads use `curl`. The effective index URL selects the official GitHub or
Gitee site. Local indexes stay offline. Custom HTTP(S) indexes cannot direct
catalog requests. See the [index specification](../../../standards/en/hub-index-spec.md)
for the location, mirror and offline rules.

`hub-update` saves `index/catalog-source.json` under the same writer lock as the Index, even when manifest sync is off. It records the Index digest, scope, site and trust class, plus the absolute Index path for a local mirror. A mismatched pair blocks new catalog adoption. Local assets must be beside the local Index under `interface-catalog/<commit>/`. Custom HTTP(S) sources are recorded as `unsupported`.

Custom HTTP(S) Index URLs use the client defaults in your curl configuration, including a site-specific user agent. A proxy may return a complete Index with HTTP 203. The same size and content checks apply as for HTTP 200. Official GitHub and Gitee requests use the built-in transport settings.

## Interface Catalog

`taf update` passes `:sync-interface-catalog t` to `hub-update`. The Core API and `taffish_update_index` default to Index-only updates. The MCP option is `syncInterfaceCatalog`.

When the Index declares `interface_source`, sync checks the pinned `catalog.json` and compares catalog selections with their manifest entries. It can reuse matching bytes. It never downloads version ZIPs or changes installed descriptions. The legacy `interface_catalog` alone counts as unadvertised. Mixing old and new declarations is invalid.

Only opted-in callers receive `:interface-catalog`. Its `:status` is `:updated`, `:unchanged`, `:not-advertised`, `:failed` or `:superseded`. An Index failure exits 1. A manifest failure after a successful Index update produces a warning and exits 0.

The exact version’s `interface` field selects the [description to install](hub-install-uninstall.md#interface-after-installation). If the manifest is unavailable, a complete Index binding can still authorize its ZIP. A rejected digest, a corrupt cached manifest or a contradictory entry blocks that selection. Run `taf update` again after correcting the problem. TAFFISH never substitutes a different revision from a cached catalog.

## Index File Location

Under a TAFFISH home:

```text
index/current.json
index/snapshots/index-<timestamp>.json
index/catalog-source.json
interface-catalog/manifests/<sha256>.json
interface-catalog/objects/<sha256>.zip
interface-history/<sha256>.json
```

`current.json` is the default file read by Hub query commands. Snapshots preserve
index history. The manifest and each version ZIP are cached by content digest. Separate history records protect verified revisions even after the ZIP cache is cleared. For the same release identity and revision, changes to the CWL, review or ZIP are rejected. GitHub and Gitee share official history. Local mirrors use separate history. Old snapshot receipts remain read-only evidence of past digests. See the [home layout](../../../standards/en/system-home-spec.md).

## Index Schema

`hub/update` and `hub/info` require the same index schema.

```text
schema_version = "taffish.index/v1"
```

The index must be a JSON object containing object fields `packages` and `commands`.

## hub/info Target Resolution

`%hub-resolve-info-target` supports three query types:

| Query type | Resolution |
| --- | --- |
| package name | Direct match in `packages`. |
| command name | Match in `commands`, then return to package. |
| artifact name | Scan package versions and match artifact name. |

The resolver normalizes an explicit version ID by removing a leading `v`. An exact artifact fixes the version and rejects a conflicting ID. For package and command queries, an explicit ID takes precedence, followed by `commands[query].version` for a command, then `packages[name].latest`. If no default is available, an unpinned query raises `package-no-latest`. A selection absent from `versions` raises `package-version-missing`.

For two CLI arguments, `%hub-index-targets` first checks whether the second word specifies an upstream version or an independent target. It matches the literal `version` field, keeps a leading `v` and selects the greatest integer `release`, including prereleases. When both readings are possible, the user must disambiguate. For a full ID, the [version selector](../../../standards/en/hub-index-spec.md#version-id) consumes one leading lowercase `v`. Pass `vv0.1.0-r1` to select `v0.1.0-r1`. See [query resolution](../../../standards/en/hub-index-spec.md#query-resolution).

`taf info --json` returns a record for one resolved target and an array for a batch. If a record omits `version_id`, the output fills it from the selected index key without changing the index. A conflicting value is an error. Add `--compact` to get `selector`. Keep `version_id` for identity checks and pass `selector` back to the CLI. For example, the ID `-2.4-r12` needs `v-2.4-r12` so the CLI treats it as a version instead of an option. When the requested version or default is missing, the error lists available IDs and shows the argument in parentheses if it differs from the ID.

## Version Ordering

`%hub-version-id-newer-p` calls `%compare-version-ids` in `taf-core/version.lisp`. It uses the ID string to break ties for display and local aliases. A tie does not merge two installation identities. See [version selection and safe pruning](hub-system.md#version-selection-and-safe-pruning).

## hub/search

`%hub-search-package` searches the package recommendation even when the query matches a command. The command can have its own default. Use `taf info taf-demo` to check it. If `latest` is `null`, the record is missing or its identity conflicts with the index key, search uses package fields alone and returns `version_id: null`. It never borrows another release's metadata.

Search splits the query on whitespace and matches case-insensitive substrings. Every term must match, possibly in different fields. Only terms containing `/`, `:` or `.` search repository and source URLs. For example, `tree` cannot match a URL alone, but `/tree/` can. Repository slugs remain searchable. For compound terms such as `file-format` or `file_format`, discovery metadata also matches a space, hyphen or underscore between words at lower weight. This does not apply to names, URLs, paths or version selection.

Each term contributes its strongest match. Exact package and command names take priority over partial names and [discovery metadata](../../../standards/en/hub-index-spec.md#meta). Only a whole term can match the recommended artifact name. Use `taf info taf-gget-v0.30.8-r1` for a specific older release. Repeating a keyword in the metadata does not increase the score. Ties favor hits in `meta.category` or `meta.categories`, then sort by package name.

Default text results list matching metadata fields. The default search limit is 20. Both queries support [compact output](../../../standards/en/hub-index-spec.md#compact-query-results) without changing selection, ranking or the default JSON fields.

## Modification Guide

When changing Hub index/query layer, check:

1. Whether index schema changes.
2. Whether `hub-install` can still use `hub-info` resolution results.
3. Whether package, command, and artifact queries all remain usable.
4. Whether GitHub/Gitee index URLs remain managed by the config layer.
5. Whether JSON output remains suitable for script consumption.

