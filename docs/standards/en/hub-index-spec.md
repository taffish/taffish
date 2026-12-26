# TAFFISH Hub Index Specification

This page defines the consumer-side specification for `taffish.index/v1`. The index production flow may be implemented by taffish-hub or by other tools, but the output must satisfy this contract.

## Specification Status

| Scope | Status | Notes |
| --- | --- | --- |
| `schema_version`, `packages`, `commands` | Draft v0.2 stable | Consumer commands already depend on these fields. |
| Package entry and version record | Draft v0.2 operational | Both index production and local consumers use these records in the public Hub. |
| dependencies | Draft v0.2 semi-stable | Recursive installation and cycle detection are implemented; complex multi-version ecosystems still need continued validation. |
| Mirrors | Current implementation | Configuration selects the index and rewrites Git sources. The selected index URL determines the catalog site. |

## File Format

A Hub index is a JSON object whose top level must contain:

```json
{
  "schema_version": "taffish.index/v1",
  "packages": {},
  "commands": {}
}
```

Before replacing the current index, `taf update` requires a single UTF-8 JSON document with the schema and object fields shown above. Duplicate keys at any depth, including equivalent escaped names, are invalid.

## Top-Level Fields

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `schema_version` | string | yes | Must be `taffish.index/v1`. |
| `packages` | object | yes | Mapping from package name to package entry. |
| `commands` | object | yes | Mapping from command name to command entry. |
| `interface_source` | object | optional | Pinned Catalog v2 source shared by the releases in this Index. |

Extra top-level fields may be added, but consumers must not depend on unspecified fields.

## Optional Interface Catalog

The top-level `interface_source` pins repository `https://github.com/taffish/interface-catalog`, `schema_version: 2`, `profile: "help-v1"`, a full `commit` and a `manifest` with `path: "catalog.json"`, `bytes` and `sha256`. The manifest limit is 16 MiB. Only this Index selects releases. The old bulk `interface_catalog` pointer no longer supplies new descriptions.

In `packages[app].versions[version_id].interface`, `revision` is independent of the packaging release.

- For `source: "bundled"`, verify `docs/interface.cwl` against the App commit and raw length and digest.
- For `source: "catalog"`, `path` must include at least two category directories between `entries/` and the App name, as in `entries/bio/tools/<app>/<version-id>/rev-N/interface.zip`. A single category fails Catalog validation with `location` even if the Index update succeeds. The outer length and digest refer to the ZIP. Verify `interface.cwl` and `review.json` separately against `members`. Match the manifest by repository, App, version ID, command, App commit and revision. A revision cannot be repacked in place.

`null` means unavailable in this snapshot. `{"status":"unknown"}` means unconfirmed and `{"status":"conflict"}` signals conflicting evidence. For a missing key in a legacy record, check only the bundled source. Missing, unsupported or damaged descriptions never change the selected software or revoke a verified installation.

## Package Entry

Keys in `packages` are package names. Values should be objects.

Core fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `name` | string | Display package name; may match the key. |
| `latest` | string or null | Recommended default version ID, or `null` if none is selected. |
| `repository_url` | string | Canonical repository URL. |
| `command` | object | Default command information for the package. |
| `versions` | object | Mapping from version id to version record. |

A non-null `latest` must be a key in `versions`. The recommendation can be older than the highest listed version. A package with only prereleases can have `"latest": null` and still offer those versions for explicit installation.

## Command Entry

`commands` is used to resolve a command name back to its package.

Typical structure:

```json
{
  "taf-demo": {
    "package": "demo",
    "version": "0.1.0-r1"
  }
}
```

Fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `package` | string | Points to a package key in `packages`. |
| `version` | string or null | An existing version ID for this command. A missing or null value falls back to the package’s `latest`. |

## Version ID

The current version id form is:

```text
<version>-r<release>
```

Index keys, exact dependency IDs and Flow slot targets preserve every character of the version ID. An explicit full ID supplied by the user drops one leading lowercase `v` as a tag prefix. An upstream version supplied without a packaging release keeps its leading `v`.

| Exact version ID | CLI or MCP version selector | Artifact suffix |
| --- | --- | --- |
| `0.1.0-r1` | `0.1.0-r1` or `v0.1.0-r1` | `-v0.1.0-r1` |
| `v0.1.0-r1` | `vv0.1.0-r1` | `-vv0.1.0-r1` |
| `-2.4-r12` | `v-2.4-r12` | `-v-2.4-r12` |

Local ordering compares numeric components as integers, then prerelease identifiers. A final release ranks above its prereleases. Build metadata has no effect on precedence. Tied versions are ordered by their packaging release (`r10` follows `r9`). Other formats have a deterministic display order, but maintenance needs a reliable comparison before upgrading or pruning. See [version selection and safe pruning](../../dev/en/taf-core/hub-system.md#version-selection-and-safe-pruning).

## Version Record

A version record identifies a specific release. For software selection, older records may omit `name` and `version_id` or use a decimal string for `release`. When present, these fields must agree with the package and version keys.

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `name` | string | recommended | Package name. |
| `kind` | string | recommended | `tool` or `flow`. |
| `version` | string | required for install | Literal upstream version. |
| `release` | integer/string | required for install | Positive packaging release number, as an integer or a decimal string. |
| `version_id` | string | recommended | `<version>-r<release>`. |
| `tag` | string | optional | Git tag; defaults to `v<version-id>`. |
| `license` | string | recommended | License id. |
| `repository_url` | string | recommended | Canonical repository URL. |
| `repository_slug` | string | optional | For example `taffish/demo`. |
| `meta` | object | optional | Discovery metadata copied from `[meta]` in `taffish.toml`. |
| `upstream` | object | optional | Upstream provenance metadata copied from `[upstream]` in `taffish.toml`. |
| `command` | object | required for install | Command information. |
| `runtime` | object | recommended | Runtime information. |
| `paths` | object | recommended | Project-internal path information. |
| `container` | object | optional | Container information. |
| `smoke` | object | optional | Declared smoke checks and index-side smoke result. |
| `source` | object | recommended for install | Source clone/copy information. |
| `dependencies` | object or null | optional | Dependent apps. |
| `interface` | object or null | optional | [Description for this release](#optional-interface-catalog). |

For an explicit `interface` field, the version record must include `name` and `version_id` matching the package and version keys. For `interface.source = "catalog"`, the record’s `repository_url`, `command.name` and `source.commit` must also match the manifest. If supplied, `release` must be the positive JSON integer in the version ID. For `0.1.0-r1`, use `1`. The string `"1"` passes software selection but fails Catalog validation.

## `meta`

`meta` records discovery metadata from `[meta]` in `taffish.toml`. It is meant
for search, categorization, and display. Consumers should treat it as optional.
Local `taf search` matches the following fields on the selected record. It ignores
missing or mistyped metadata and uses only string elements of arrays.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `domain` | string | Broad domain, such as `bioinformatics`. |
| `category` | string | More specific area, such as `molecular-docking`. |
| `categories` | array | Additional categories. |
| `description` | string | Longer description. |
| `summary` | string | One-sentence description. |
| `keywords` | array | Search keywords and aliases. |

## `upstream`

`upstream` records the original software, method, database, or workflow wrapped
by the taf-app. It is distinct from the TAFFISH app repository.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `name` | string | Upstream software/method/resource name. |
| `type` | string | Optional source type, such as `official`, `github`, `gitlab`, `archive`, `docker`, `apt`, `conda`, or `other`. |
| `version` | string | Upstream version wrapped by this taf-app release. |
| `url` | string | Upstream homepage, repository, or documentation URL. |
| `homepage` | string | Upstream homepage when different from `url`. |
| `repository` | string | Upstream source repository URL or slug when known. |
| `release_url` | string | Upstream release page when known. |
| `docker_image` | string | Existing upstream Docker image when known; this is not the TAFFISH-built image. |
| `license` | string | Upstream open-source license, preferably an SPDX identifier when known. |
| `citation` | string | Short citation text when available. |
| `doi` | string | DOI for the upstream method/software paper when available. |
| `pmid` | string | PubMed ID for the upstream method/software paper when available. |

Index generators should accept `[upstream].repo` from `taffish.toml` as a
compatibility alias and normalize it to `upstream.repository` in generated
index records.

`upstream.license` describes the upstream software/resource license. The
top-level package `license` field describes the TAFFISH wrapper license.
For scholarly bioinformatics tools, `citation`, `doi`, and `pmid` preserve
verified academic attribution metadata.

Index-side metadata overrides may supplement `license`, `citation`, `doi`, and
`pmid` on records that already have upstream data. They should not create a new
upstream object for a record that did not declare upstream metadata.

## `command`

The `command` object should contain at least:

| Field | Type | Meaning |
| --- | --- | --- |
| `name` | string | Required for install; must be a taf command name. |

Artifact names are computed by consumers from command, version, and release:

```text
<command.name>-v<version>-r<release>
```

## `runtime`

Recommended fields:

| Field | Type |
| --- | --- |
| `pipe` | boolean |
| `command_mode` | boolean |

These fields should come from `[runtime]` in `taffish.toml`.

## `paths`

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `main` | string | Main TAF file path. |
| `help` | string | Help file path. |
| `dockerfile` | string/null | Dockerfile path. |

## `container`

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `image` | string | Container image. |
| `image_tag` | string | Image tag, usually equal to the version id. |
| `dockerfile` | string/null | Dockerfile path. |
| `digest` | string | Optional immutable OCI digest, for example `sha256:...`. |
| `platforms` | array | Optional supported platform list, for example `["linux/amd64"]`. |

## `smoke`

`smoke` records declarative checks from `[smoke]` in `taffish.toml`, and may
also record index-side execution results.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `backend` | string | Preferred backend used for smoke, such as `docker`. |
| `timeout` | integer | Per-command timeout in seconds. |
| `exist` | array | Executable names expected in container `PATH`. |
| `test` | array | Shell commands expected to exit with status `0`. |
| `status` | string | Optional producer result, such as `passed`, `failed`, or `skipped`. |
| `checked_at` | string | Optional timestamp for producer-side smoke execution. |

## `source`

Source URL resolution priority during install:

1. `source.local_path`
2. `source.clone_url`
3. `source.repository_url`
4. Top-level `repository_url` in the version record

Source ref resolution priority:

1. `source.ref`
2. `tag`
3. `v<version-id>`

Optional fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `local_path` | string | Local source directory, mainly for development and tests. |
| `clone_url` | string | Git clone URL. |
| `repository_url` | string | Canonical repository URL. |
| `html_url` | string | Display URL. |
| `ref` | string | Branch/tag used for clone. |
| `commit` | string | Source commit record. |

The source URL is passed through config source rewrite before install. When
`commit` is present, `taf install` verifies that the resolved source has this
Git `HEAD` commit and a clean worktree before building the installed command.
Official public index producers should record `source.commit` for release-tag
records.

## Trust Metadata

For the official public TAFFISH index, a containerized version record should be
accepted only after the index producer can record:

1. source identity: repository, ref/tag, and commit.
2. container identity: image tag, immutable digest, and supported platforms.
3. smoke result: declared checks and producer-side pass status.

Consumers should treat these fields as audit/trust metadata. They are not a
replacement for scientific validation of the upstream tool, but they make the
delivery path traceable from index record to source commit and container image.

## `dependencies`

An absent or null `dependencies` field means no dependencies. Otherwise the object maps query targets to version selectors.

Values may be:

1. `null`
2. `"latest"`
3. `"*"`
4. A version id string
5. A nonempty array of these selectors, one request per element

`null`, `"latest"` and `"*"` request the target’s default. The installer also accepts `""` for this purpose. If the target has no default, specify its exact version ID.

Check the example version IDs against the selected Index before using them.

```json
{
  "dependencies": {
    "taf-fastqc": "0.12.1-r1",
    "taf-samtools": ["1.23.1-r1", "latest"]
  }
}
```

The installer must detect dependency cycles.

## Query Resolution

`taf info/install` resolves query targets in this order:

1. Package name.
2. Command name.
3. Exact artifact name.

Exact artifact names have the form:

```text
<command.name>-v<version>-r<release>
```

For `taf info` and ordinary indexed `taf install`, including `--dry-run`, the selector determines which record to use.

| Example | Selection |
| --- | --- |
| `taf install gget` | Use the package’s `latest`. A command name uses its command default first. |
| `taf info gget 0.30.8` | Match the record’s `version` exactly and choose the greatest numeric `release` among all matches. With r1 and r2 listed, this selects `0.30.8-r2`. |
| `taf install gget 0.30.8-r1` | Require that full version ID. The exact artifact `taf-gget-v0.30.8-r1` selects the same record. A conflicting ID is an error. |

An explicit upstream version can select any indexed release, including a prerelease, even when `latest` is lower, refers to another upstream version or is `null`. Compare packaging numbers as integers (`r10` beats `r2`). Keep case and spelling, including `18`, `1.50B` and a leading `v`. A missing match fails without falling back to the default. The availability of an interface has no effect on this choice.

Full ID syntax takes precedence. For example, `1-r2` always requests that ID, even if the only entry is `1-r2-r1`. To request that entry, use its full ID or exact artifact name. If a second argument names both an upstream version and an independent target, split the requests or use an exact artifact. Two unambiguous targets such as `gget kraken2` still form a batch.

In a two-word selection, a full ID such as `stable-r1` or `1-v2-r1` selects a version of the first App even if another App has that name. Address the other App separately or use two exact artifact names for a batch. This also applies to local queries, repairs and removals.

An ID such as `taf-kit-v1-r1` also looks like a versioned command. If it resolves to an actual artifact, the CLI treats the two words as separate targets. If both that artifact and the first App’s exact ID exist, the CLI stops before making changes. Use `demo vtaf-kit-v1-r1` to select that ID for `demo`, or request the two targets separately.

The upstream shorthand is limited to these two CLI operations. Use a full ID when pinning a dependency or specifying a version for repair, removal, local lookup or MCP.

If the package has no default, `taf info demo` and `taf install demo` cannot select a version. To inspect and preview an indexed release, use `taf info demo 0.1.0-r1` and `taf install --dry-run demo 0.1.0-r1`. After installation, the unversioned launcher follows the highest installed version of that command in the same scope and bin directory. Use `taf-demo-v0.1.0-r1` to run this exact release.

## Compact Query Results

Use `--compact` for a short text view. Add `--json` to read the following fields. Omitting `--compact` preserves the original JSON format. When you only need identities, default search JSON can be smaller. The compact view trades repository and image URLs for a short description and the matching fields.

| Example | Shape | Fields |
| --- | --- | --- |
| `taf search gget --compact --json` | Array, empty on no match | `name`, `command`, `kind`, `version_id`, `summary`, `matched_fields` |
| `taf info gget 0.30.8 --compact --json` | Object for one target, array for a batch | `name`, `command`, `kind`, `version_id`, `summary`, `latest`, `selector`, `versions` |

- Search uses the package recommendation. If it is missing or inconsistent, only package fields contribute and `version_id` is `null`. The `matched_fields` array lists matching `meta` fields and can be empty. A whole search term can match the recommended artifact name. Use `taf info` to look up an older artifact or check a command's own default.
- In `info`, `latest` is the package recommendation, `version_id` is the selected ID and `versions` lists all indexed IDs in version order. Record `version_id` unchanged. Pass `selector` to select the same release again. The [selector](#version-id) adds a prefix for IDs starting with lowercase `v` or `-` so the CLI can distinguish the ID from a tag or an option. An ID that resembles a versioned command also needs the prefix, as in `vtaf-kit-v1-r1`.
- Both commands derive `summary` from the selected record's `meta.summary`, falling back to `meta.description` if the summary is missing or blank. The result fits on one line and contains at most 160 characters, including the final `…` when shortened. If neither field supplies text, the result is `null`.

## Index Update

`taf update` supports:

1. Local file paths.
2. `file://` URLs.
3. `http://` or `https://` URLs.

The CLI saves an index snapshot and atomically replaces the current index.

```text
<home>/index/current.json
<home>/index/snapshots/index-<timestamp>.json
```

Select a source with `taf update --url <INDEX-URL>` or `TAFFISH_INDEX_URL`. GitHub and Gitee each serve the manifest and on-demand archives at the same commit and paths. Gitee never switches sites automatically. A local path or `file://` reads only `interface-catalog/<commit>/<path>` beside the Index. Other HTTP(S) URLs authorize the Index download alone.

An Index failure exits 1 and retains the prior Index. The writer records scope, original Index digest, site and any local mirror location under the same lock. Refresh if this evidence is missing or mismatched. The CLI also checks and caches the small manifest, without fetching archives. Lisp and MCP default to updating the Index and origin only. Optional sync failure warns on stderr and the CLI still exits 0 after a successful Index update. A complete binding permits on-demand retrieval if the manifest is unreachable. Known contradictions block the affected candidate. Updating never scans or changes installed Apps. See the [home layout](system-home-spec.md).
