# TAFFISH Project Specification

This page defines taf-app project layout, `taffish.toml`, build artifacts, and release conventions.

## Specification Status

| Scope | Status | Notes |
| --- | --- | --- |
| Project root and `taffish.toml` | Draft v0.2 stable | `taf` project commands depend on this convention to locate projects. |
| `[package]`, `[repository]`, `[command]`, `[runtime]` | Draft v0.2 stable | Shared foundation for `project-check`, `build`, `publish`, and `install`. |
| `[container]` | Draft v0.2 stable | Image/tag consistency is already protected by checks. |
| `[dependencies]` | Draft v0.2 semi-stable | Flow dependency synchronization and recursive installation exist; complex multi-version resolution still needs continued ecosystem validation. |
| `[meta]`, `[upstream]` | Draft v0.2 optional | Ecosystem discovery and upstream provenance metadata. Local project commands do not require them. |
| `docs/interface.cwl` | Frozen `help-v1` | The App authoring profile is versioned separately from the project specification. |
| GitHub release flow | Current implementation | `taf publish` currently targets GitHub; Gitee is a mirror distribution layer. |

## Project Root

A TAFFISH project root is identified by `taffish.toml`. Project commands search upward from the current directory for `taffish.toml`; the directory containing it becomes the project root.

Typical project layout:

```text
<project>/
  taffish.toml
  src/
    main.taf
  docs/
    help.md
    interface.cwl
  target/
  README.md
  LICENSE
  release.md
```

`docs/help.md` is read by the built command wrapper for `-h` and `--help`, so the current specification requires it to exist.

New app projects keep `target/.gitkeep` in Git and ignore generated files under `target/`. `taf install` builds the versioned command from the app source.

### App parameter description

Starting with TAFFISH 0.13.0, `taf new` creates `docs/interface.cwl` for tools and flows. Use the frozen `help-v1` profile of CWL v1.2. The [checked example](../../../test/taf-project/interface-v1.cwl) describes a fictional counter. Its explicit zero overrides a default of one, and its result goes to stdout even though the CWL output array is empty.

To refresh recommendations, run `taf update` first. Keep the original installation scope. For system installations, add `--system` to every command.
For `VERSION-ID`, use the [selector](hub-index-spec.md#version-id) for the installed release, including `-rN`. When reading compact App info, verify `version_id` and pass `selector`. For IDs `v1.2.3-r2` and `-2.4-r12`, use `vv1.2.3-r2` and `v-2.4-r12`, respectively.

- To update only the description, preview with `taf upgrade --interfaces APP VERSION-ID`. Add `--yes` to apply.
- If the installation also needs repair, preview with `taf install APP VERSION-ID --repair --dry-run`. Remove `--dry-run` to apply.

| Operation | What the description must provide |
| --- | --- |
| `taf new` | The generated `template` identifies the wrapper and sets `taffish:entryCoverage` to `unknown`. As you check the entries, you can record `partial` or `complete` while the document is still a template. Publication requires `ready`. |
| `taf check` | Checks project identity and CWL offline. A missing file or valid template passes. For every file, `taffish:profile` must be exactly `help-v1`. Any other string is unsupported, including changes in case or whitespace. |
| `taf publish` | Requires `taffish:profile` set to `help-v1` and `taffish:status` set to `ready`, including for a dry run. The selected commit must contain the matching description. Declared gaps are allowed. |
| `taf update` and `taf install` | Update refreshes the Index and optional [Catalog v2 manifest](hub-index-spec.md#optional-interface-catalog). Install checks the release binding and verifies the selected bundled file or single archive. Explicit null offers no description. |

Use a regular file of 1 to 33,554,432 bytes (32 MiB) in the project's own `docs/` directory. A searchable symlinked `docs/` directory with no description still counts as missing. A dangling link or linked description fails the check.

#### Writing a ready description

Labels, explanations and each required section of an input's `doc` must contain more than Unicode whitespace. A binding `prefix` must be nonempty and contain no whitespace. TAFFISH preserves the original text, including spaces in literal values and paths.

1. **Identify the release.** Use one self-contained UTF-8 JSON document without a BOM or duplicate keys. Set `taffish:baseLanguage` to `en`. Write English labels, explanations and examples. Consumers handle translation separately. Omit `taffish:i18n` and `taffish:textRevision`. In `taffish:app`, match `repository`, `appName`, `command` and the full `version` such as `1.2.3-r2`. Start `taffish:revision` at 1 for the first formal description of each full package version. Increase it when revising the published description. Keep the source commit and SHA-256 of the final bytes outside the document.
2. **Inventory the entry points.** Declare `taffish:entryCoverage`, explain its basis in `taffish:entryBasis` and list version-specific sources in `taffish:evidence`. A single CommandLineTool uses `#main`. A multi-entry `$graph` may omit it when no default operation exists. Choose an explicit entry in that case. Start each `baseCommand` array with the wrapper command. Record the origin and dispatch in `taffish:form.entry`.
3. **Describe the inputs.** Give each input and record field a label and an English `doc` with five nonempty sections. Start their headings on separate lines in this order — `Purpose:`, `Value:`, `If omitted:`, `Conditions:`, `Example:`. Explain units, options, dependencies and native behavior. Keep types, CWL defaults and bindings in their standard fields. A missing key and an explicit null both use an available default. Only the latter counts as supplied. Zero, false, an empty string and an empty array are values.
4. **Show how to use each entry.** Include at least one `basic` scenario in `taffish:form.scenarios`. Each basic scenario needs a `complete` example satisfying its types, hard rules and stdin requirement. List applicable input references in `inputs` and frequently edited ones in `common`. A record reference such as `{"input":"sample","segments":["a.b"]}` names one literal field. Assign the parent record in the example. Use `{"resourceHint":"example.txt"}` for a File example. An external stdin example uses `{"provided":true,"sourceHint":"A text stream"}`. These hints identify examples only. Suggestions and examples never set defaults.
5. **Distinguish rules and effects.** Entry rules apply to every scenario. Scenario rules can narrow the task. `supplied` tests explicit input, `defined` tests a non-null effective value, and `emitted` tests whether the binding contributes words. Result and effect conditions cannot depend on `supplied`, even inside another predicate. Explain standard streams in `taffish:streams`, expected destinations in `form.results`, and potential creation, replacement, modification or deletion in `form.effects`. Include risks that can occur before failure. An empty `outputs` declares no CWL collection ports.
6. **Document limits.** In `taffish:coverage`, assess inputs, outputs, bindings, rules, scenarios, results and effects separately. Each partial or unknown dimension needs a matching gap. An open input scope needs a scope review gap. Complete binding coverage requires bindings on individual fields, including record leaves, except for a File supplied through standard stdin alone. Keep a record of what was actually verified.

The file must satisfy the entire profile, including its structure and field names. Review the identity, references, examples, coverage and side effects for the release, then run `taf check`. This check needs no CWL runner. It cannot establish that the prose is accurate, the example data exists or a tool will produce the stated results. Verify those claims separately. A logical argument list still needs the [wrapper's argument handling](argument-passing.md) and the intended shell context. A description grants no execution permission and leaves the wrapper's existing help and runtime behavior unchanged.

## Restricted TOML Subset

The current reference implementation is not a full TOML parser. It supports only the restricted subset required by `taffish.toml`:

1. Section lines, for example `[package]`.
2. `key = value`.
3. Double-quoted strings.
4. String arrays, for example `["1.0-r1", "1.1-r1"]`.
5. `true` and `false`.
6. Non-negative integer literals.
7. Whole-line comments and blank lines.

Inline comments, arrays of tables, nested tables, floats, and the full TOML type system are not currently supported. Project files should remain simple, explicit, and parseable by TAFFISH itself.

## `[package]`

Required fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `name` | string | Non-empty; contains only ASCII letters, digits, `-`, and `_`; does not start with `-` or `.`. |
| `kind` | string | Must be `tool` or `flow`. |
| `version` | string | Non-empty; contains no space or tab. |
| `release` | integer | Positive integer. |
| `main` | string | Relative to project root; must point to a `.taf` file; must not escape the project root. |

Optional fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `license` | string | Non-empty string. |

`version` and `release` form the version id:

```text
<version>-r<release>
```

Release tags use:

```text
v<version>-r<release>
```

## `[repository]`

Required fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `url` | string | Git repository URL for this project. |

`taf new` and `taf check` accept other Git hosts, including GitLab. They check the
URL format locally (`https://`, `http://`, `ssh://` or `git@host:owner/repo`).
They do not check remote availability.

`taf publish` currently requires a GitHub URL in one of these forms.

1. `https://github.com/<owner>/<repo>`
2. `git@github.com:<owner>/<repo>`
3. `ssh://git@github.com/<owner>/<repo>`

Gitee mirrors belong to source rewrite and ecosystem distribution. They do not change the canonical repository URL in the project.

## `[command]`

Required fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `name` | string | Must start with `taf-`. |

The build artifact name is:

```text
<command.name>-v<package.version>-r<package.release>
```

Example:

```text
taf-demo-v0.1.0-r1
```

## `[runtime]`

Required fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `pipe` | boolean | Whether the tool is designed as a pipeline-style command. |
| `command_mode` | boolean | Author's declaration of command mode support. The compiler ignores this flag. |

`taf new --tool` currently defaults to:

```toml
[runtime]
pipe = true
command_mode = true
```

`taf new --flow` currently defaults to:

```toml
[runtime]
pipe = false
command_mode = false
```

Both flags describe intended usage. To predict command mode, check the TAF
block and the first context argument. A `<taf-app:...>` block enters command
mode if that argument is nonblank and does not start with `-` after trimming
spaces and tabs. It substitutes all arguments joined by spaces for the block body.

| First argument of a `<taf-app:shell>` block | `command_mode = false` | `command_mode = true` |
| --- | --- | --- |
| A command such as `printf` | Enters command mode | Enters command mode |
| An option such as `-v`, a blank argument or no argument | Uses the block body | Uses the block body |

## `[meta]`

`[meta]` is optional. Hub and other consumers can use it for discovery,
search and display. Local project commands do not require it. After the
[optional metadata](hub-index-spec.md#meta) reaches the local index, `taf search`
matches it alongside package names, command names and versions.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `domain` | string | Broad domain, for example `bioinformatics`. |
| `category` | string | More specific area, for example `molecular-docking`. |
| `summary` | string | One-sentence description of the App. |
| `keywords` | string array | Search keywords and aliases. |

Example:

```toml
[meta]
domain = "bioinformatics"
category = "molecular-docking"
summary = "AutoDock Vina wrapper for molecular docking."
keywords = ["docking", "virtual-screening", "vina"]
```

The default `taf new` skeleton intentionally does not generate `[meta]`.
Maintainers may add it manually when preparing apps for public Hub/index
discovery.

## `[upstream]`

`[upstream]` is optional provenance metadata for the original software, method,
database, or workflow being wrapped. It is distinct from `[repository]`:
`[repository]` points to the TAFFISH app packaging repository, while
`[upstream]` points to the upstream project or scientific source.

Recommended fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `name` | string | Upstream software/method/resource name. |
| `type` | string | Optional source type, such as `official`, `github`, `gitlab`, `archive`, `docker`, `apt`, `conda`, or `other`. |
| `version` | string | Upstream version wrapped by this taf-app release. |
| `url` | string | Upstream homepage, repository, or documentation URL. |
| `homepage` | string | Upstream homepage when different from `url`. |
| `repository` | string | Upstream source repository URL or slug when known. |
| `repo` | string | Compatibility alias for `repository`; consumers should normalize it to `repository`. |
| `release_url` | string | Upstream release page when known. |
| `docker_image` | string | Existing upstream Docker image when known; this is not the TAFFISH-built image. |
| `license` | string | Upstream open-source license, preferably an SPDX identifier when known. |
| `citation` | string | Short citation text when available. |
| `doi` | string | DOI for the upstream method/software paper when available. |
| `pmid` | string | PubMed ID for the upstream method/software paper when available. |

If both `repository` and `repo` are present, they must have the same value.
New projects should prefer `repository`; existing projects that already use
`repo` remain valid.

`[upstream].license` records the license of the upstream software or resource.
It is distinct from `[package].license`, which records the license of the
TAFFISH wrapper project itself. They may be different.

For scholarly bioinformatics tools, prefer verified citation metadata. Use
`citation` for a short human-readable citation, and use dedicated `doi` and
`pmid` fields when they are known. Do not guess citation metadata.

Example:

```toml
[upstream]
name = "CD-HIT"
type = "github"
version = "4.8.1"
url = "https://github.com/weizhongli/cdhit"
homepage = "https://github.com/weizhongli/cdhit"
repository = "weizhongli/cdhit"
release_url = "https://github.com/weizhongli/cdhit/releases"
docker_image = "quay.io/biocontainers/cd-hit:4.8.1"
license = "GPL-2.0"
citation = "Fu et al. 2012"
doi = "10.1093/bioinformatics/bts565"
pmid = "23060610"
```

Tool apps that package third-party bioinformatics software should usually add
`[upstream]`. Flow apps may omit it or use it only when there is a clear primary
upstream method or reference.

## `[container]`

Optional fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `image` | string | Container image name; tag must equal `<version>-r<release>`. |
| `dockerfile` | string | Relative to project root; file must exist; must not escape the project root. |
| `build_platforms` | string | Complete declared publication platform set, for example `linux/amd64,linux/arm64`. The generated image workflow requires every declared platform. |
| `platforms` | string | Legacy field; equivalent to `build_platforms`. |

The workflow generated by current `taf new --docker` supports native
`linux/amd64` and `linux/arm64`. It rejects empty, duplicate, or unsupported
platforms and never publishes a best-effort subset of the declared set.

If `image` is set, the main TAF file must contain a static container tag, and the image in that tag must match `[container].image`.

The tag of `[container].image` must match:

```text
<package.version>-r<package.release>
```

Example:

```toml
[package]
version = "0.1.0"
release = 1

[container]
image = "ghcr.io/taffish/demo:0.1.0-r1"
```

## `[smoke]`

Containerized projects must declare `[smoke]`. Non-container projects may omit
it. `taf check` validates this section but does not execute smoke tests.

Fields:

| Field | Type | Constraint |
| --- | --- | --- |
| `backend` | string | Optional; one of `docker`, `podman`, `apptainer`; default is `docker`. |
| `timeout` | integer | Optional positive integer seconds; default is `60`. |
| `exist` | string array | Optional executable names that should exist in container `PATH`. |
| `test` | string array | Optional shell commands that should exit with status `0`. |

At least one of `exist` or `test` must be non-empty.
Default `TODO` placeholders generated by scaffolding are invalid and must be
replaced before the project passes `taf check`.

Example:

```toml
[smoke]
backend = "docker"
timeout = 60
exist = ["sh"]
test = ["sh -c true"]
```

Smoke metadata is intended for Hub/index automation. The final index builder
can run these checks against the published image, record digest/platform
metadata, and reject failed versions from the public index.

## `[dependencies]`

`[dependencies]` records taf commands required by a flow.

Field rules:

1. Keys must start with `taf-`.
2. Values can be strings or string arrays.
3. Empty arrays are invalid.
4. Values are usually `latest` or an exact version ID (`<version>-r<release>`). For `taf-demo-vv0.1.0-r1`, write `taf-demo = "v0.1.0-r1"`. Keep the version's own `v`.

Check the exact version IDs against the Index you plan to use. For example,
the following Flow requests both a specific release of Samtools and its default version.

```toml
[dependencies]
taf-fastqc = "0.12.1-r1"
taf-samtools = ["1.23.1-r1", "latest"]
```

If a Flow calls both `taf-samtools` and `taf-samtools-v1.23.1-r1`, rebuilding
retains both `latest` and `1.23.1-r1` in either call order. A single explicit
dependency for a bare command is preserved. Dependency declarations guide
installation. They do not rewrite commands in the generated shell. For a
repeatable choice, use the complete child name in the TAF source and verify
the launcher available on `PATH`.

If the version contains `-v`, declare it before building. For example,
`taf-demo = "1-v2-r1"` identifies `taf-demo-v1-v2-r1` as a release of `taf-demo`.
`taf check` and `taf build` use the unique matching declaration. If you also
declare `taf-demo-v1 = "2-r1"`, both commands report the ambiguity and leave
`taffish.toml` unchanged. Keep only the intended match.

When building a Flow command, `taf build` synchronizes `[[taf:...]]` references
with `[dependencies]` in the project's `taffish.toml` before checking the build
cache. In 0.13.2, matching command/version pairs leave the file untouched.
If the pairs change, the build regenerates the section, which can remove
stale entries and comments within it. It writes a UTF-8 file beside the
original, preserves permission bits and replaces the original atomically.
If `taf check` reports an undeclared dependency, review the references,
build the command and check again.

## Build Artifacts

Local build and installation read regular files. A named pipe or device selected for copying or hashing is rejected before it is opened. Remove that entry from the project inputs and try again.

`taf build` currently can produce a command wrapper and an optional container image.

Command wrapper output:

```text
target/
  <artifact-name>
  .<artifact-name>/
    taffish.toml
    src/
    docs/
```

At runtime, the wrapper:

1. Finds the main TAF file in the snapshot.
2. Invokes `taffish` to compile it into a temporary shell script.
3. Executes the temporary shell script.
4. Writes history JSONL.
5. Supports `--version`, `--compile`, and `--help`.

## Release Conventions

`taf publish` currently targets GitHub. The default dry-run inspects Git content and publication state. Pass `--yes` to make the planned changes.

When creating an App inside an existing Git repository, give the App its own Git working tree before publishing. TAFFISH pushes only the selected branch and release tag.

Release tag:

```text
v<version>-r<release>
```

Before release:

1. Project checks pass and the release commit contains a valid, ready `help-v1` description in `docs/interface.cwl` matching this exact project version. Partial coverage is accepted.
2. `LICENSE` exists, is non-empty, and is not a placeholder.
3. If release is enabled, `release.md` exists in the project root.
4. The first line of `release.md` is non-empty and is not the default scaffold placeholder (`# TODO: release summary`).
5. The tag/commit and requested Release identity must not conflict with existing publication state. Version ordering does not restrict a new identity.

With `--release`, default/`--latest` creates a formal GitHub Release and marks it
Latest; `--pre` creates a Pre-release without setting Latest; `--no-latest`
creates a formal Release without setting Latest. These channel options are
mutually exclusive. Without `--release`, publication is tag-only and does not
set either GitHub status. Repeating a completed publication does not reclaim
Latest from a subsequently published release.

TAFFISH does not handle GitHub login. Users configure SSH keys, credential helpers, or `gh auth login` themselves.

Publication is idempotent across matching partial state. After an interruption,
running the same non-dry-run command re-inspects repository policy, commit,
branch, local/remote tag, and optional GitHub Release state, then performs only
missing phases. Conflicting immutable identities are rejected without force or
overwrite. A local publish journal records intent and progress but never
overrides Git/GitHub facts.
