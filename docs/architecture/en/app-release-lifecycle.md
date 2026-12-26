# App Release Lifecycle

This document records the complete lifecycle of a TAFFISH app: creation, validation, build, release, indexing, mirroring, user-side verification, and later maintenance. It describes how maintainers and automations cooperate. It does not replace the `taf publish` implementation, the app project specification, the index schema, or the container runtime specification.

The core goal is that every app version has a clear identity:

```text
package version  ->  0.1.0
package release  ->  1
version id       ->  0.1.0-r1
git tag          ->  v0.1.0-r1
container image  ->  ghcr.io/taffish/<app>:0.1.0-r1
command artifact ->  taf-<app>-v0.1.0-r1
```

## Related Documents

| Document | Focus |
| --- | --- |
| [GitHub Organization Architecture](github-organization.md) | Repository, organization, Gitee mirror, and permission topology. |
| [Automation Pipeline Architecture](automation-pipelines.md) | Automation boundaries for app images, index, Web Hub, Gitee mirror, and hubctl. |
| [taffish-hub Architecture](taffish-hub-architecture.md) | App staging, update queue, and archives in the maintainer-side local factory. |
| [TAFFISH Project Specification](../../standards/en/taffish-project-spec.md) | `taffish.toml`, directory layout, `docs/help.md`, and app project contract. |
| [Hub Index Specification](../../standards/en/hub-index-spec.md) | Machine-readable index records after an app is published. |

This document connects those pieces into a "what happens when" lifecycle.

## Lifecycle States

An app version can be understood through these states:

| State | Representative artifact | Notes |
| --- | --- | --- |
| Draft | local app worktree | Once local checks pass, `taf install --from .` can install the draft privately. This path skips index lookup and automatic dependency installation. |
| Validated | `taf check` passes | Metadata, main `.taf`, help docs, dependencies, and container declarations satisfy the basic contract. |
| Built | `target/` artifacts | Local command wrapper exists; containerized apps may also have a local image. |
| Source published | GitHub commit, tag, optional Release | Canonical source ref exists and can be indexed. |
| Image published | GHCR image | OCI image for a containerized app is pushed and should be public. |
| Indexed | `taffish-index/index/*.json` | Users can discover the version after `taf update`. |
| Mirrored | Gitee repository mirrors | The China profile can fetch the Index, App source and Catalog files selected by the Index. |
| Install verified | `taf install` and `taf which` | The installed version, source and launcher match the intended release. |
| Run verified | output and exit status | The versioned launcher runs a representative example and produces the expected result. |
| Maintained | `hubctl` / new release | Future upstream updates, packaging fixes, and doc changes. |
| Archived | `apps-archive/` snapshot | Maintainer-side snapshot of a published version. |

Not all states are advanced by one command. TAFFISH intentionally separates local validation, GitHub publishing, GHCR build, index scanning, and mirror sync so failures can be handled locally.

## Overall Flow

```mermaid
flowchart TD
    A["local draft<br/>taf new / edit"] --> B["local validation<br/>taf check / taf run"]
    B --> C["optional local build<br/>taf build / taf build --all"]
    B --> P["preview<br/>taf publish --release --dry-run"]
    C --> P
    P --> D["publish source<br/>taf publish --release --yes"]
    D --> E["GitHub tag<br/>v&lt;version&gt;-r&lt;release&gt;"]
    E -->|containerized apps| F["app image workflow<br/>GHCR image"]
    E -->|next eligible scan| G["index workflow<br/>taffish-index"]
    F --> H["post-publish checks"]
    G --> H
    H --> I["install exact version<br/>taf update / taf install / taf which"]
    I --> R["run versioned command<br/>check output and exit status"]
    R --> J["mirror path<br/>Gitee profile validation"]
    J -->|catalog binding| M["verify installed description<br/>site, commit and digest"]
    K["hubctl maintenance checks"] -->|queue updates enabled| L["maintenance queue<br/>update/updates.md"]
    L --> A
```

## Phase 1: Create An App Draft

An app is usually created with `taf new`:

```sh
taf new my-tool --tool --docker
```

or, for a flow:

```sh
taf new my-flow --flow
```

Typical structure:

```text
my-tool/
  taffish.toml
  src/main.taf
  docs/help.md
  docs/interface.cwl
  README.md
  LICENSE
  .gitignore
  release.md
  target/.gitkeep
  docker/Dockerfile
  .github/workflows/build-image.yml
```

`release.md` is a local release draft and is ignored by `.gitignore`. It is not app source, but `taf publish --release` reads it.

Complete the generated `docs/interface.cwl` template in English using the [`help-v1` example](../../../test/taf-project/interface-v1.cwl) as a guide. Keep `docs/help.md` for short terminal help. New projects keep `target/.gitkeep` in Git. The wrapper and its frozen source snapshot stay available for local tests, and `taf install` builds them from the published source.

Check immediately:

1. `[package].name` is the final package name and should not churn.
2. For publication, set `[repository].url` to the canonical GitHub repository. Local development can use other Git hosts. Keep mirror URLs separate.
3. `[command].name` starts with `taf-`.
4. Public Hub apps should include `[meta]` for discovery and categorization.
5. Tool apps should include `[upstream]` whenever possible: original software, version, upstream open-source license, citation/DOI/PMID, and source.
6. Flow apps should declare taf-app dependencies explicitly rather than hiding scientific dependencies in prose.

## Phase 2: Complete Metadata And Scientific Context

Publishing an app is not just adding a `.taf` file to a repository. Maintainers should prepare:

| Content | Location | Purpose |
| --- | --- | --- |
| app identity | `[package]` | Determines version id, tag, index record, and install target. |
| canonical repository | `[repository].url` | Source identity recorded in the index. |
| command entry | `[command].name` / `[package].main` | Names the installed command and identifies the TAF entry point. |
| runtime declarations | `[runtime]` | Describes intended pipeline and command mode support. The TAF source and invocation determine how the wrapper behaves. |
| discovery metadata | `[meta]` | Records domain, category, summary, and search keywords. |
| container declaration | `[container]` | Determines image, Dockerfile, and build platforms. |
| platform constraints | `[platform]` | Records OS, arch, container requirement, and resource needs. |
| upstream source | `[upstream]` | Records original bioinformatics software, version, homepage, release page, existing upstream image, paper attribution, and upstream open-source license. |
| help docs | `docs/help.md` | Helps `taf check`, Hub, and users understand the app. |
| release notes | `release.md` | Provides publish message and GitHub Release notes. |

`[meta]` is discovery metadata. It helps Hub/index search and display, but local commands should not require it.

`[upstream]` is especially important for tool wrappers. It is not only display
metadata; it supports future `hubctl` upstream version checks and makes the
upstream license and academic attribution visible to index consumers.
`[upstream].license` is distinct from `[package].license`: the former belongs
to the wrapped upstream project, while the latter belongs to the TAFFISH
wrapper. For scholarly tools, prefer verified `citation`, `doi`, and `pmid`
fields instead of burying paper information only in prose. Apps without
upstream metadata can still be published, but maintenance costs are higher.

## Phase 3: Local Validation

Before publishing, the project must pass:

```sh
taf check
```

`taf check` is not a scientific-result test. It verifies the TAFFISH ecosystem contract:

1. Required `taffish.toml` fields exist and have valid types.
2. `[repository].url` identifies the project repository. Publishing requires a canonical GitHub URL.
3. `[package].version` and `[package].release` form a valid version id.
4. `[package].main` points to an existing `.taf` file.
5. `docs/help.md` exists.
6. `[command].name` is valid.
7. A containerized app's `[container].image` tag matches the version id.
8. The main `.taf` file references the same container image.
9. A containerized app declares valid `[smoke]` metadata.
10. The Flow declares every referenced command and any explicitly pinned version. If you use `taf build` to synchronize `[dependencies]`, review the changes to `taffish.toml` and rerun `taf check`.
11. Each parameter description matches the project and uses exactly `help-v1`. A missing file or a valid template passes local checks. Publication requires a matching `ready` description.

Maintainers should also run a minimal local smoke test:

```sh
taf run -- --help
```

or run the smallest real input case. `taf check` does not replace scientific validity checks.

## Phase 4: Local Build

Normal build:

```sh
taf build
```

Typical artifacts:

```text
target/taf-<app>-v<version>-r<release>
target/.taf-<app>-v<version>-r<release>/
```

The command wrapper uses a frozen source snapshot. A private `.taf-build.json`
records the source and wrapper digests. When `taf build` reports `up-to-date`,
it leaves the wrapper and snapshot unchanged. Changes to the source or missing,
corrupt or extra snapshot files trigger a transactional rebuild.

For a Flow, `taf build` synchronizes `[dependencies]` in `taffish.toml` **before**
checking the cache. Even an `up-to-date` build can rewrite that section and
remove comments in it. Review the manifest diff and rerun `taf check` before
publishing. See [how command builds work](../../dev/en/taf-core/project-build.md).

For a containerized app that needs a local image test:

```sh
taf build --image --backend docker
```

or build command and image together:

```sh
taf build --all --backend docker
```

`taf publish` publishes the App source. It requires neither a prebuilt wrapper nor a `target/` directory. Hub maintainers still run the local builds required by their release checks. Keep the template’s `target/.gitkeep` and leave generated
files out of Git. For older Apps, [check what Git will include](../../dev/en/taf-core/project-publish.md#role).

If you also want a local command build before the release commit, add `--build`.
Keep that option on retries. Once the release identity is established, TAFFISH
checks it and skips rebuilding. The App’s GitHub Actions workflow builds and
publishes the GHCR image separately.

## Phase 5: Pre-Publish Dry Run

`taf publish` previews the plan by default. `--yes` applies it. The example below requests a GitHub Release with `--release`. Omit `--release` to publish the source and tag alone.

For a GitHub Release, edit `release.md` first. Replace `# TODO: release summary` on the first line with a real summary. The whole file becomes the Release notes.

Run:

```sh
taf publish --release --dry-run
```

The dry run should confirm:

1. Target repository is correct.
2. Target tag is `v<version>-r<release>`.
3. Existing local/remote objects either match the intended release or are reported as conflicts.
4. The requested Release channel is correct: default/`--latest`, `--pre`, or `--no-latest`; version ordering is not a publication gate.
5. GitHub Release will be created if requested.
6. Planned git/gh commands are expected.

If the remote repository needs to be created publicly, add `--create-repo --public` to both the preview and the confirmed command. Keep all other choices, including channel and `--build`, consistent between the two steps.

Early official Hub apps should be public. Private apps may be useful for internal tests but should not enter the public index.

## Phase 6: Publish Canonical Source

Publish:

```sh
taf publish --release --yes
```

The publish flow is an ordered inspect/ensure state machine:

1. Check the project identity, ready interface, license and requested Release notes. Preview the two identity and interface files as Git would stage them.
2. Check the remote repository. After preflight passes, save the publish intent, then build the wrapper locally if requested.
3. Reuse the matching local commit or stage the project and create one. Read `taffish.toml` and `docs/interface.cwl` from that commit and verify their identity and readiness.
4. Apply the requested repository and policy settings, push the verified commit, ensure its local and remote tags, and create the optional GitHub Release in the selected channel.

In 0.13.2, a failed initial repository check creates no new transaction.
Verify access first. If the repository is missing and no journal existed,
you can add `--create-repo` and preview again.

For an [existing transaction](../../dev/en/taf-core/project-publish.md#publish-journal),
including one from an older version, keep the original options when resuming.
TAFFISH re-inspects Git/GitHub and continues only the missing phases.
Matching completed publications become successful no-ops; conflicting commit,
tag, repository-policy, or Release identities stop without force or overwrite.

`taf publish` does not handle GitHub login. Maintainers should configure SSH keys, a git credential helper, or GitHub CLI auth beforehand.

`taf publish` also does not synchronize Gitee. Gitee is a read/install mirror, not a canonical publish target.

## Phase 7: Publish Container Image

For an App using the generated image workflow, pushing the release tag triggers the following file.

```text
.github/workflows/build-image.yml
```

The workflow reads `[container]` from `taffish.toml`:

```toml
[container]
image = "ghcr.io/taffish/my-tool:0.1.0-r1"
dockerfile = "docker/Dockerfile"
build_platforms = "linux/amd64,linux/arm64"
```

After the image is published, verify:

1. Workflow succeeded.
2. GHCR package belongs to the `taffish` organization.
3. GHCR package visibility is public.
4. Image tag exists.
5. Image tag matches `taffish.toml` and `.taf` container tag.
6. Target runtime machines can reach the registry.

If the image build fails, keep the published tag intact. When a Dockerfile or packaging fix is needed, increment `release` and publish a new Git tag, for example from `v0.1.0-r1` to `v0.1.0-r2`.

## Phase 8: Enter The Index

The [Index workflow](https://github.com/taffish/taffish-index/blob/main/.github/workflows/build-index.yml)
scans the `taffish` organization during scheduled or manual App updates.
Pushing an App tag does not trigger an immediate scan. The production index
accepts only immutable release tags. Check each release against these criteria.

1. Root `taffish.toml` exists.
2. Required fields are valid.
3. `[repository].url` points to the scanned GitHub repository.
4. `[package].main` exists.
5. `docs/help.md` exists.
6. Release tag uses `v<version>-r<release>`.
7. Container, dependency, and platform fields are parseable by the index builder.
8. Release source commit can be recorded as `source.commit`.
9. For containerized Apps, image inspection records the digest and platforms, and all required backends pass the declared `[smoke]` checks. The report lists advisory failures separately.

The aggregation stage publishes the static index, including these files.

```text
index/index.json
index/packages/<package>.json
index/commands/<command>.json
```

Check the exact version in `index/index.json`, its `source.commit` and, where
applicable, the image digest, platforms and smoke results. An older version
can remain listed when a new one fails. If the version is missing, check the
workflow logs and `index/reports/latest.json` for discovery or validation failures.

## Phase 9: User-Path Verification

Verify the exact release, including `-rN`. GitHub Latest, the [index recommendation](../../standards/en/hub-index-spec.md) and the unversioned local launcher can select different versions. A package can also have no recommended default (`"latest": null`).

Use a clean test environment with the selected user home’s `bin/` first on `PATH`. Replace `my-tool` and `0.1.0-r1` with the published package and version ID.

```sh
taf update
taf search my-tool
taf info my-tool 0.1.0-r1
taf install --dry-run my-tool 0.1.0-r1
taf install my-tool 0.1.0-r1
taf which --json taf-my-tool-v0.1.0-r1
```

Compare `version_id`, `launcher_file` and `source_commit` with the intended release. If the index supplies `source.commit`, installation verifies Git `HEAD` and a clean worktree before building.

For an indexed Flow, also check the installed dependency versions.

```sh
taf install my-flow 0.1.0-r1
taf list
```

Test execution separately. For a tool that supports `--help`, check the versioned launcher first.

```sh
taf-my-tool-v0.1.0-r1 -- --help
```

Then run a small representative input with the same versioned command. Check the exit status and expected output. For containerized Apps, check registry access and record which backend actually ran the example. A development run such as `taf run --backend docker -- --help` exercises the worktree separately.

## Phase 10: Gitee And China Mirror Verification

Gitee organization:

```text
taffish-org
```

The mirror side should sync:

1. `taffish/taffish`.
2. `taffish/taffish-index`.
3. The App repository and its release tag.
4. If the Index declares `interface_source`, mirror the pinned commit of `taffish/interface-catalog`. Check that `catalog.json` and the selected release's `interface.zip` are readable at that commit.

China profile changes access paths through config:

```toml
[index]
url = "https://gitee.com/taffish-org/taffish-index/raw/main/index/index.json"

[[source.rewrite]]
from = "https://github.com/taffish/"
to = "https://gitee.com/taffish-org/"
enabled = true
```

Use a separate, empty test home without `TAFFISH_CONFIG` or `TAFFISH_INDEX_URL` overrides. Open the `install.json` path reported as `metadata_file` by `taf which --json`. Check that `resolved_source_url` uses the mirror and `source_commit` matches the original release.

```sh
taf config init --china
taf update
taf install my-tool 0.1.0-r1
taf which --json taf-my-tool-v0.1.0-r1
```

The official Gitee index URL also selects the Gitee Catalog site.
`[[source.rewrite]]` changes only App source URLs. The index schema, package
identity and canonical GitHub source records stay the same.

**Verify the description separately.** An index update can succeed even when
the manifest download fails. An App can install without activating a description.

1. Select an exact release with `interface.source = "catalog"` in the Index. If the example above does not qualify, repeat the steps with a qualifying release in another empty test home. Check `taf update` for manifest warnings.
2. In the output of `taf which APP SELECTOR --json`, confirm that `interface.status` is `ready` and `interface.source` is `catalog`. Compare `interface.sha256` with the release's `interface.members["interface.cwl"].sha256` in the Index. Check `version_id` before reusing a [selector](../../standards/en/hub-index-spec.md#version-id) from compact `taf info` JSON. For ID `v1.2.3-r1`, pass `vv1.2.3-r1`.
3. Under `install_root`, follow `interfaces/current.json` to the [active generation](../../standards/en/install-metadata-spec.md#optional-interface-data). In its `provenance.json`, confirm that `catalog.site` is `gitee` and `catalog.commit` matches `interface_source.commit` in the Index.

Container images are separate. The China profile does not automatically rewrite GHCR to another registry. Containerized apps still require the runtime machine to pull the declared OCI image.

## Phase 11: Archive And Maintain

In `taffish-hub`, published app snapshots can be copied manually to:

```text
apps-archive/
```

Keep the Git tag as the release reference. Maintainers use the local snapshot
for comparisons, migrations and batch reviews.

From the Hub workspace root, maintainers can preview a full scan without
changing the queue.

```sh
hubctl/target/hubctl check --all --no-write
```

Inside an App project in that workspace, use the installed `hubctl` on `PATH`
to preview a single check.

```sh
hubctl check --no-write
```

Without `--no-write`, `hubctl check --all` can update `update/updates.md`.
On versions with publication tracking, it can also record verified releases.
Use `hubctl check --finish` only for an unregistered single-App item. For a
registered candidate, follow the publication verification procedure in the
manual for your version of `hubctl`. A closed queue item alone does not prove
publication. These checks never publish the App.

## Version Advancement Rules

Increment `release` when:

1. TAFFISH wrapper logic is fixed.
2. Dockerfile is fixed.
3. `docs/help.md` is fixed.
4. `taffish.toml` metadata is fixed.
5. Upstream software version stays the same but packaging changes.
6. GHCR image must be republished without overwriting old tags.

Increment `version` when:

1. Upstream software version changes.
2. A flow's main scientific process or default behavior changes.
3. User-visible app semantics change.
4. Users should explicitly choose new behavior instead of getting a transparent replacement.

Do not overwrite published tags. Publish a new `release` for fixes.

## Failure Recovery Principles

| Failure point | Handling |
| --- | --- |
| `taf check` fails | Fix local project and recheck; do not publish. |
| dry-run shows wrong repo/tag | Fix `taffish.toml` or publish args before creating tags. |
| `taf publish` is interrupted | Restore connectivity and rerun the exact same command; matching phases are skipped automatically. |
| publish reports a conflict | Inspect the reported local/remote identities; do not force or overwrite the existing immutable object. |
| tag pushed but GitHub Release is missing | Rerun the same `taf publish --release --yes ...` command to reconcile and create only the missing Release. |
| GHCR build fails | Fix Dockerfile/metadata, increment `release`, and publish again. |
| GHCR package is not public | Change package visibility; app source does not need to change. |
| Index missing a version | Check scan coverage and the report. If the App source needs a fix, publish a new release. |
| Gitee mirror lags | Sync mirror; do not change canonical index. |
| user install fails | Separate index download, source clone, build, container pull, and runtime failures. |

The most important rule: public Git tags and image tags are immutable. Fixes advance `release`; they do not overwrite history.

## Pre-Release Checklist

- [ ] `name`, `version`, `release`, and `repository.url` in `taffish.toml` are correct.
- [ ] `command.name` starts with `taf-`.
- [ ] `taf check` parses the entry point declared in `[package].main` (typically `src/main.taf`).
- [ ] `docs/help.md` is updated.
- [ ] For tools and flows, the commit to publish contains a valid `docs/interface.cwl` with profile `help-v1` and status `ready` matching the package, command, repository and full version, including `-rN`. Partial coverage is allowed. [App parameter description](../../standards/en/taffish-project-spec.md#app-parameter-description)
- [ ] `LICENSE` is neither empty nor a placeholder template.
- [ ] `[meta]` is present for public Hub discovery if this app is intended for the official index.
- [ ] `[upstream]` is present if wrapping third-party bioinformatics software, including upstream license and citation/DOI/PMID when known.
- [ ] For containerized apps, `[container].image` tag equals `<version>-r<release>`.
- [ ] For containerized apps, `[smoke]` declares minimal executable and/or command checks.
- [ ] For containerized apps, local `taf build --image --backend ...` and `taf run --backend ...` use consistent backends.
- [ ] For flow apps, dependencies match actual references.
- [ ] `taf run` or the minimal real use case passes.
- [ ] Where local build verification is required, `taf build` or `taf build --all` passes.
- [ ] For a GitHub Release, the first line and notes in `release.md` are ready.
- [ ] The preview matches the intended publication. Use `taf publish --release --dry-run` for a GitHub Release or `taf publish --dry-run` for a tag only.

## Post-Release Checklist

- [ ] GitHub repository exists under `taffish/<app>`.
- [ ] Git tag `v<version>-r<release>` exists.
- [ ] If requested, the GitHub Release has the correct notes and channel.
- [ ] For containerized apps, `build-image.yml` succeeded.
- [ ] For containerized apps, GHCR package is public.
- [ ] For containerized apps, index automation recorded digest/platform metadata and smoke status.
- [ ] Index record includes `source.commit` for the release tag.
- [ ] `taffish-index` workflow succeeded.
- [ ] `index/index.json` contains the package/version.
- [ ] Check the Pages deployment and `/build-receipt.json` and confirm `taffish.github.io` displays the release.
- [ ] After `taf update`, `taf search <app>` finds the package and `taf info <app> <selector>` shows the release.
- [ ] `taf install --dry-run <app> <selector>` previews the correct target.
- [ ] `taf install <app> <selector>` succeeds and `taf which --json <app> <selector>` shows the expected launcher and source commit.
- [ ] The versioned command produces the expected output and exit status on a representative input.
- [ ] Gitee mirror is synchronized.
- [ ] `taf update` and `taf install` work with the China profile.
- [ ] For a release with a `catalog` binding, verify the Gitee Catalog manifest, ZIP and active description.
