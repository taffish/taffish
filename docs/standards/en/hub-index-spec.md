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
| `interface_catalog` | object | no | `manifest_url` selects one approved interface catalog snapshot. |

Extra top-level fields may be added, but consumers must not depend on unspecified fields.

## Optional Interface Catalog

`interface_catalog.manifest_url` must be a string in this exact form.

```text
https://raw.githubusercontent.com/taffish/interface-catalog/<commit>/releases/<YYYY-MM-DD.N>/snapshot.json
```

`<commit>` is a 40-character lowercase hexadecimal Git ID. The date must be valid and `N` a positive integer without leading zeros. Branches, tags, alternate hosts, query strings and fragments are invalid. The index selects the snapshot. Trust in online content relies on the selected official site and HTTPS. There is no independent manifest signature in this field.

For `locations_version: 1`, read the ZIP and App source anchors from the commit and path declared by each asset's `source`. Both share a commit and release directory, which may belong to an earlier snapshot. A parts table may use its own commit in that directory. Only a legacy manifest without `locations_version` uses files next to the manifest at its commit.

Each catalog entry must match an independent source anchor and `packages[app].versions[version_id]` by repository, App name, full packaging version including `-rN`, command and source commit. The description revision is separate from the packaging release. The catalog may cover a subset of the index. An inconsistent entry prevents activation of the entire snapshot.

The catalog entry, approved review and original CWL must each declare [`help-v1`](taffish-project-spec.md#app-parameter-description) and agree on the description revision. The CWL must pass the `ready` checks. One unsupported entry prevents activation of the entire snapshot. This does not undo a successful Index update. A previous snapshot must still pass verification for that source. For the same source, identity and revision, a different digest is a conflict even after a validator change.

An approved `review.json` may omit the top-level `manifest_sha256`. If present, it must exactly match the SHA-256 of the frozen `help-v1/SHA256SUMS` file, `ca3d5ffbc1e2a2ccdcfd03d680db16db937c0cfe334620d042154fccbd1cfa2b`. A different value or type prevents activation of the entire catalog. In a cache or installation receipt, `manifest_sha256` identifies the snapshot manifest instead.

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

Index keys, exact dependency IDs and Flow slot targets preserve every character of the version ID. Only a user-supplied version selector drops one leading lowercase `v`.

| Exact version ID | CLI or MCP version selector | Artifact suffix |
| --- | --- | --- |
| `0.1.0-r1` | `0.1.0-r1` or `v0.1.0-r1` | `-v0.1.0-r1` |
| `v0.1.0-r1` | `vv0.1.0-r1` | `-vv0.1.0-r1` |

Local ordering compares numeric components as integers, then prerelease identifiers. A final release ranks above its prereleases. Build metadata has no effect on precedence. Tied versions are ordered by their packaging release (`r10` follows `r9`). Other formats have a deterministic display order, but maintenance needs a reliable comparison before upgrading or pruning. See [version selection and safe pruning](../../dev/en/taf-core/hub-system.md#version-selection-and-safe-pruning).

## Version Record

A version record represents a concrete release.

Core fields:

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `name` | string | recommended | Package name. |
| `kind` | string | recommended | `tool` or `flow`. |
| `version` | string | required for install | Package version. |
| `release` | integer/string | required for install | Release number. |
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

## `meta`

`meta` records discovery metadata from `[meta]` in `taffish.toml`. It is meant
for search, categorization, and display. Consumers should treat it as optional.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `domain` | string | Broad domain, such as `bioinformatics`. |
| `category` | string | More specific area, such as `molecular-docking`. |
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

Example:

```json
{
  "dependencies": {
    "taf-fastqc": "0.12.1-r1",
    "taf-samtools": ["1.20-r1", "latest"]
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

For `taf info` and ordinary indexed `taf install`, an explicit version ID takes precedence over the command or package default. An exact artifact name already fixes the version. A conflicting ID is an error.

If the package has no default, `taf info demo` and `taf install demo` cannot select a version. To inspect and preview an indexed release, use `taf info demo 0.1.0-r1` and `taf install --dry-run demo 0.1.0-r1`. After installation, the unversioned launcher follows the highest installed version of that command in the same scope and bin directory. Use `taf-demo-v0.1.0-r1` to run this exact release.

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

Select a source with `taf update --url <INDEX-URL>` or `TAFFISH_INDEX_URL`. Catalog downloads depend on the effective index source.

| Index source | Catalog source |
| --- | --- |
| Official GitHub | GitHub manifest, anchors and complete ZIP. |
| Official Gitee | Gitee from the manifest onward. Use verified parts when declared, otherwise the complete ZIP. No automatic switch to GitHub. |
| Local path or `file://` | Local files only, under `interface-catalog/<commit>/<path>` beside the index. Prefer the ZIP, then declared parts if the ZIP is absent. |
| Other HTTP(S) URL | Index only. A catalog pointer produces a warning and no additional request. |

An index failure exits with code 1 and leaves the previous index active. After a successful index update, the CLI exits with code 0 even if the optional catalog cannot be updated. It warns on stderr and leaves the previous catalog pointer untouched. An absent `interface_catalog` skips this step silently. See the [home layout](system-home-spec.md) for the two independent caches.

Before adopting a cached description, the client checks the source recorded for the current Index. GitHub and Gitee share the official source class. Local files form a separate class. Other web sources cannot authorize adoption. If switching sources fails, the previous catalog remains on disk and already installed copies stay usable. Refresh the chosen source successfully before adopting from it. The client checks each CWL entry against a 32 MiB limit before decompression.

Within each source class, an accepted manifest URL keeps its first verified SHA-256. An exact release identity and description revision likewise retain the original CWL digest across later snapshots. Returning to an earlier revision with identical bytes is allowed. A conflict leaves the current catalog pointer in place. A missing archive can be fetched again under the same pins.
