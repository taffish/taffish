# taffish-hub Architecture

`taffish-hub` is the local workspace where maintainers prepare and review
App versions, maintain public repositories and track publication. It contains
separate repositories alongside local queues and archives. Users install
Apps through `taf` using the published index and source repositories.
They do not need a copy of this workspace.

## Related Documents

| Document | Focus |
| --- | --- |
| [GitHub Organization Architecture](github-organization.md) | `taffish`, `taffish-org`, GHCR, and organization repository responsibilities. |
| [Automation Pipeline Architecture](automation-pipelines.md) | Automation boundaries for app image, index, Web Hub, Gitee mirror, and hubctl. |
| [App Release Lifecycle](app-release-lifecycle.md) | State progression for a single app from creation to user-installable state. |

This document focuses on the local `taffish-hub/` workspace itself: which directories exist, what each directory owns, what can be published, and what is maintainer-internal state.

## Core Role

1. Each public repository has its own Git history and release process.
2. A project under `repos/apps/` can be published as `taffish/<app>`.
3. Maintainers use `update/`, `apps-archive/` and `hubctl/` locally. These directories stay outside the App distribution path.

## Current Workspace Layout

The following tree shows the main directories discussed here.

```text
taffish-hub/
  taffish-hub.toml
  README.md
  repos/
    README.md
    .github/
    taffish-index/
    interface-catalog/
    taffish.github.io/
    taffish-docs/
    apps/
      README.md
      bio/
        tools/
          augustus/
          autodock-vina/
  apps-archive/
    README.md
  update/
    README.md
    updates.md
    archive/
  hubctl/
    README.md
    src/
    scripts/
    target/
  taffish.com/
    README.md
    public/
    notes/
```

`taffish-hub.toml` anchors the workspace:

```toml
[hub]
name = "taffish-hub"

[paths]
repos_apps = "repos/apps"
apps_archive = "apps-archive"
update = "update"
```

`hubctl` uses it to identify the Hub root and locate app staging, archives, and update queue.

## Directory Responsibilities

| Directory | Role | Published to users? |
| --- | --- | --- |
| `repos/` | GitHub-facing repository source area | Children are published separately. |
| `repos/apps/` | taf-app staging area | App children become independent app repositories. |
| `repos/taffish-index/` | Static index repository source | Published as `taffish/taffish-index`. |
| `repos/interface-catalog/` | Catalog v2 manifest and versioned archives of English descriptions | Published as `taffish/interface-catalog`. |
| `repos/taffish.github.io/` | Web Hub source | Published as `taffish/taffish.github.io`. |
| `repos/.github/` | GitHub organization profile | Published as `taffish/.github`. |
| `repos/taffish-docs/` | Public documentation repository source | Published as `taffish/taffish-docs`. |
| `taffish.com/` | Official homepage workspace | `public/` can be deployed to `taffish.com`. |
| `apps-archive/` | Published app snapshot archive | Not directly published; maintainer record. |
| `update/` | upstream update queue | Not directly published; maintainer record. |
| `hubctl/` | Hub control tool source and build artifacts | Maintainer-side tool. |

The most important boundary: `repos/apps/` is not meant to become a `taffish/apps` repository. It is a staging area. Each app inside it should become its own GitHub repository.

## repos: GitHub-Facing Repository Area

Direct children under `repos/` usually map to GitHub repositories:

```text
repos/taffish-index       -> github.com/taffish/taffish-index
repos/interface-catalog   -> github.com/taffish/interface-catalog
repos/taffish.github.io   -> github.com/taffish/taffish.github.io
repos/.github             -> github.com/taffish/.github
repos/taffish-docs        -> github.com/taffish/taffish-docs
```

For directories that represent public repositories, follow these conventions.

1. Directory name should match the target GitHub repository name when possible.
2. Each child should work as an independent repository root.
3. Each child owns its own `.git`, README, workflows, and release cadence.
4. `repos/` itself is a local collection, not the final user-facing repository.

This layout lets maintainers manage multiple public repositories in one workspace while preserving repository independence.

## repos/apps: App Staging Area

`repos/apps/` contains taf-app worktrees being added, migrated, developed, or maintained.

Current organization can be domain/category based:

```text
repos/apps/
  bio/
    tools/
      augustus/
      autodock-vina/
```

This is local maintainer organization, not canonical repository path. After publishing to GitHub, the app's canonical identity remains:

```text
github.com/taffish/<app>
```

not:

```text
github.com/taffish/bio/tools/<app>
```

A containerized App worktree with a local Release draft typically contains the following files.

```text
<app>/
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

`release.md` is a local draft for `taf publish --release`. Keep it out of the published source tree.

Maintainers follow these steps.

1. Run `taf new` or migrate an old app.
2. Update the source, metadata, help and release notes. Verify the English `help-v1` description for the full package version and mark it `ready`.
3. Run `taf check`, `taf run`, `taf build`, and required scientific smoke tests.
4. Run `taf publish --release --dry-run`. Before handoff, check that the Hub worktree contains only `target/.gitkeep` under `target/`.
5. Run `taf publish --release --yes`.
6. Verify the published version and archive its source in `apps-archive/`.

## apps-archive: Published Snapshot Archive

`apps-archive/` stores maintainer-side snapshots of published app versions. Suggested layout:

```text
apps-archive/
  taf-example/
    versions/
      1.2.3/
        r1/
          taffish.toml
          src/
          docker/
          README.md
```

It exists to:

1. Keep a local record of published versions.
2. Compare multiple releases of the same app.
3. Inspect previous packaging when upstream changes.
4. Support batch review inside the Hub workspace.

It is not canonical source. Public source remains the GitHub app repository and release tag. Do not let `apps-archive/` become a second publishing source.

## update: Maintenance Queue

The review queue in `update/updates.md` records upstream checks. A full
`hubctl check --all` can append a scan batch when no blocking items remain.
Use the queue view and the instructions for your version to identify those
items. The original batch counts describe the scan at the time it ran.

Read queue entries in context.

1. The queue distinguishes available updates, deferred targets and detection errors. An error leaves the upstream version unresolved.
2. For an unregistered item, `check --finish` can record a successful recheck. A closed item (`[x]`) alone does not prove publication.
3. For a registered candidate, follow the version-specific publication checks. A candidate ready for publication, a pushed commit and a confirmed release are different states. A network error leaves the outcome of that check unknown.

## hubctl: Maintainer Control Tool

`hubctl` finds the Hub root via `taffish-hub.toml`. It reads App metadata and
local watch rules to check upstream sources. Some versions can also synchronize
publication evidence for registered candidates during a full check, even when
a new batch cannot be appended. Separate commands can preview or explicitly
apply changes to GitHub About and Topics.

From the **Hub workspace root**, use `hubctl/target/hubctl` for a local build.
Inside an App directory, use the command on `PATH` or the absolute path to
the executable. See the [single-App preview](automation-pipelines.md#maintainer-automation-hubctl)
and the `hubctl/README.md` and `update/README.md` for your workspace version.

App edits, image builds, publication, archiving and mirror synchronization
remain separate operations.

## taffish-index: Static Index Repository

`repos/taffish-index/` is the `taffish-index` repository source. It turns GitHub app repositories into static JSON consumed by users.

Key files:

```text
repos/taffish-index/
  .github/workflows/build-index.yml
  scripts/index-phase.lisp
  src/
  index/
    index.json
    packages/
    commands/
```

The [index workflow](automation-pipelines.md#automation-2-index-scanning-and-generation)
runs on a schedule or by manual request. Scheduled checks run every 4 hours
and skip the update if the last published report is less than 20 hours old.
Production uses immutable GitHub release tags. Local worktrees can be used for
tests without adding them to the public index.

The `plan`, `inspect` and `smoke` stages collect release metadata,
image identities and backend results. Only `aggregate` can publish changes
under `index/`. Each containerized App's own workflow builds its images.

## taffish.github.io: Web Hub

`repos/taffish.github.io/` holds the Web Hub source. The build pins a
`taffish-index` commit and the `interface-catalog` snapshot it selects, then
verifies each release's bundled description or Catalog archive. Releases
without descriptions still have version pages. Only verified English
`help-v1` descriptions marked `ready` produce structured guides. An ambiguous
binding or failed verification stops the build.

Users can search Apps, check dependencies and platforms, and copy install
commands. The command generator only produces editable drafts. The
[Pages workflow](automation-pipelines.md#automation-3-web-hub-display)
checks for updates periodically and deploys the static site when eligible.
The published `/build-receipt.json` records build inputs and description coverage.

The CLI reads the index independently of Web Hub. If no explicit `latest`
points to a listed version, a version displayed by the site can still be
selected by its exact ID. Display order does not determine the default
installation version.

## taffish-docs: Public Documentation Repository

`repos/taffish-docs/` is the public documentation repository for users, app authors, and Hub maintainers.

| Source | Audience | Contents |
| --- | --- | --- |
| `taffish/docs/` | Core maintainers and contributors | Implementation, versioned specifications and architecture. |
| `taffish-hub/repos/taffish-docs/` | Users and App authors | Tutorials, development guides and troubleshooting. |
| Local Hub maintainer handbook | Hub maintainers | Workspace procedures and operational guidance. |

Check the version covered by a tutorial before applying it to a local installation.

## .github: Organization Profile

`repos/.github/` publishes to:

```text
github.com/taffish/.github
```

GitHub renders:

```text
profile/README.md
```

at:

```text
https://github.com/taffish
```

It should contain:

1. One-line TAFFISH positioning.
2. Install entry.
3. Hub and docs entries.
4. `taffish-index` and app ecosystem entry.
5. Directions to the main repository’s Discussions for questions and experience sharing, and to the affected repository’s Issues for reproducible bugs.

The organization profile should not carry detailed tutorials. Tutorials belong in `taffish-docs`; app browsing belongs in `taffish.github.io`.

## taffish.com: Official Homepage Workspace

`taffish.com/` is the official project homepage workspace. It is currently static:

```text
taffish.com/
  public/
    index.html
    assets/
  notes/
```

Site roles:

| Site | Role |
| --- | --- |
| `taffish.com` | Project homepage and stable public entry point. |
| `taffish.github.io` | App registry / Web Hub. |
| `github.com/taffish` | Developer and source-code entry point. |
| `taffish/taffish-docs` | Documentation entry point. |

`public/` can be deployed to the website hosting root; `notes/` is for maintainer drafts and deployment notes and should not be uploaded.

## Maintainer Data Flow

From a maintainer's perspective:

```mermaid
flowchart TD
    A["repos/apps<br/>app staging"] --> B["taf check / taf build / taf publish --yes"]
    B --> C["taffish/&lt;app&gt;<br/>GitHub app repo"]
    C --> D["GHCR image<br/>app workflow"]
    C --> E["taffish-index<br/>scan organization"]
    E --> F["index JSON<br/>taf update"]
    E -.->|interface_source| K["taffish/interface-catalog<br/>pinned v2 manifest"]
    K --> L["taf update<br/>verified local manifest"]
    L --> M["install / repair / upgrade --interfaces<br/>verify selected ZIP on demand"]
    F --> M
    E --> N["Web Hub build<br/>hub-pages.yml"]
    K --> N
    N -->|validated update| G["taffish.github.io<br/>GitHub Pages"]
    H["hubctl check --all"] --> I["update/updates.md<br/>review queue"]
    I --> A
    B --> J["apps-archive<br/>published snapshots"]
```

The dotted branch applies when the index advertises an interface catalog. The other public resources are the App repository, its container image when applicable, the index and Web Hub. Maintainers use `repos/apps`, `update/` and `apps-archive/` in their workspace.

## Current Automation Boundary

Current automated or semi-automated capabilities:

| Capability | Current form |
| --- | --- |
| app skeleton | generated by TAFFISH main project `taf new`. |
| app publishing | `taf publish` previews the plan. `--yes` applies it through Git and the GitHub CLI. |
| app image build | performed by each app repository's GitHub Actions. |
| index generation | performed by `taffish-index` GitHub Actions. |
| update review | `hubctl` checks upstream sources and helps maintain the local review queue. |
| Web Hub display | `taffish.github.io` verifies the Index and descriptions at build time and deploys to GitHub Pages as needed. |

Still manual maintainer work:

1. app addition, migration, and curation.
2. scientific validity checks.
3. Dockerfile fixes and image debugging.
4. pre-publish review.
5. GHCR visibility checks.
6. archive snapshots.
7. Gitee mirror sync.
8. deciding whether to accept upstream updates.

## Boundary With User-Side taf

User-side `taf` does not read the `taffish-hub/` workspace. Users care that:

1. `taf update` refreshes the Index and optional v2 manifest. If the Index succeeds but manifest retrieval fails, the CLI warns and exits 0. Installed generations stay intact. See [Index update](../../standards/en/hub-index-spec.md#index-update).
2. `taf search` / `taf info` query the local index.
3. For each exact App release the Index selects a bundled file, a catalog ZIP or no description. `taf install` checks the selected source and English [`help-v1`](../../standards/en/taffish-project-spec.md#app-parameter-description). Only a cache miss for a selected archive needs a ZIP download. Use [description-only updates or repair](../../dev/en/taf-core/hub-maintenance.md#updating-only-installed-descriptions) for installed releases.
4. Installation builds the command locally. Run the versioned command separately to verify its behavior.
5. Containerized app images can be pulled by the local runtime.

Therefore, staging, archive, update queue, and hubctl should not leak into concepts users must understand. They serve maintainers, not users.

## Ongoing Maintenance Suggestions

While `taffish-hub` continues to migrate:

1. Put every new publishable repository under `repos/<repo-name>/` and ensure it can be published independently.
2. Put each added or updated app under `repos/apps/<domain>/<kind>/<app>/`, but keep `taffish.toml` repository URL as `https://github.com/taffish/<app>`.
3. After app publication, copy the snapshot to `apps-archive/<app>/versions/<version>/r<release>/`.
4. Review upstream findings before changing any App source.
5. `taffish-index` should index canonical GitHub state, not local staging as a formal source.
6. `taffish.github.io` builds version pages from pinned Index and Catalog data. The Index determines the App list.
7. Keep public guides in `taffish-docs` and workspace procedures in the local Hub maintainer handbook.
8. `taffish.com` should remain the homepage and not become the app registry.

## Maintenance Checklist

When changing `taffish-hub` structure, check:

1. `taffish-hub.toml` paths remain correct.
2. `hubctl check --all` can still find `repos/apps`.
3. `apps-archive/` only stores release snapshots and does not become source of truth.
4. `update/updates.md` remains a human review queue.
5. `repos/<name>` can still act as an independent GitHub repository root.
6. `taffish-index` still scans GitHub organization, not local staging as formal source.
7. The published `taffish.github.io` receipt identifies the Index commit and Catalog snapshot used for the build.
8. `taffish-docs` aligns with the public documentation entry point.
9. `taffish.com/public` contains only deployable public content.
