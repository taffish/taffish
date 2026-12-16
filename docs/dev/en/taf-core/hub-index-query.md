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
4. `index-url` in system config.
5. `%default-index-url`.

Downloads use `curl`. The effective index URL selects the official GitHub or
Gitee site. Local indexes stay offline. Custom HTTP(S) indexes cannot direct
catalog requests. See the [index specification](../../../standards/en/hub-index-spec.md)
for the location, mirror and offline rules.

The CLI writes the Index origin record under the same writer lock as the Index. A mismatched pair prevents new catalog adoption. Batch installs recheck the origin before reusing a verified archive. Validator 7 checks `help-v1` descriptions for blank text, including Unicode whitespace. It retains digest history from validators 1 through 6 and fully rechecks their snapshots before use, including offline lookup and fallback. Read-only checks leave receipts unchanged. Receipts without `nested_bindings_checked` also require revalidation. A ZIP with matching size and SHA-256 can still be reused.

Custom HTTP(S) Index URLs use the client defaults in your curl configuration, including a site-specific user agent. A proxy may return a complete Index with HTTP 203. The same size and content checks apply as for HTTP 200. Official GitHub and Gitee requests use the built-in transport settings.

## Interface Catalog

`taf update` passes `:sync-interface-catalog t`. Other callers default to
index-only updates, including the MCP tool `taffish_update_index`. The
`:verbose` option controls reporting only.

| Module | Responsibility |
| --- | --- |
| `catalog-common` | Shared index paths, bounded I/O, strict JSON decoding and writer lock. |
| `catalog-manifest` | Validate the pinned URL, asset locations, counts and ordered part table. |
| `catalog-fetch` | Fetch complete or split archives and check lengths and SHA-256. |
| `catalog-verify` | Match each release to the index and source anchors. Verify the exact ZIP member set, approvals and CWL with the project checker. |
| `catalog-cache` | Validate receipts, reuse verified objects and switch the catalog pointer. |

The first sync may download a full catalog, about 20 MB for the December 2026
sample. A verified ZIP of equal size and SHA-256 can be reused. Repeating
the same approved snapshot rechecks metadata and index identities without
reparsing every CWL document. The updater leaves installed Apps untouched.

Each activated snapshot carries a cumulative `history.json`. The receipt pins its SHA-256 and `current.json` selects that receipt. It records the manifest URL and SHA-256, and the original CWL SHA-256 for each exact release identity and description revision, separately for official and local sources. The next update checks these pins even when the active ZIP is missing. Damaged history stops catalog activation.

When upgrading a development cache whose receipt predates digest history, the client seeds the history from the active receipt and its verified archive directory. If the old ZIP is missing, restoring the original snapshot or the same authenticated `catalog.json` supplies the missing evidence. Unreferenced snapshot directories do not prove activation.

Only opted-in calls add `:interface-catalog` to the result. Its `:status` is
`:not-advertised`, `:updated`, `:unchanged`, `:failed` or `:superseded`.
CLI exit code 1 indicates an index failure. A catalog failure after the index
was saved produces a warning on stderr and exit code 0. Check the reported
active generation before relying on the new catalog. The previous pointer stays on disk. When the index switches between official and local origins, new installations and repairs must wait for a matching catalog before adopting descriptions from it. Existing installed copies remain usable.

## Index File Location

Under a TAFFISH home:

```text
index/current.json
index/snapshots/index-<timestamp>.json
```

`current.json` is the default file read by Hub query commands. Snapshots preserve
index history. The independent catalog pointer and ZIP store are described in
the [home layout](../../../standards/en/system-home-spec.md).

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

## Version Ordering

`%hub-version-id-newer-p` calls `%compare-version-ids` in `taf-core/version.lisp`. It uses the ID string to break ties for display and local aliases. A tie does not merge two installation identities. See [version selection and safe pruning](hub-system.md#version-selection-and-safe-pruning).

## hub/search

`%hub-search-package` uses the package entry if `latest` is null or cannot resolve to a version record. A search hit can therefore lack a usable default. To inspect a known release, specify its full ID, as in `taf info demo 0.1.0-r1`.

Search:

1. Splits query by whitespace into terms.
2. Collects searchable fields from package, command, kind, version, repo, container image, and related data.
3. Requires every term to hit some field.
4. Sorts by score.
5. Supports limit and JSON output.

Scoring roughly prefers:

1. package name.
2. command name.
3. kind.
4. version.
5. repository.
6. container image.

## Modification Guide

When changing Hub index/query layer, check:

1. Whether index schema changes.
2. Whether `hub-install` can still use `hub-info` resolution results.
3. Whether package, command, and artifact queries all remain usable.
4. Whether GitHub/Gitee index URLs remain managed by the config layer.
5. Whether JSON output remains suitable for script consumption.

