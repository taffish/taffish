# Automation Pipeline Architecture

App repositories build any container images their Apps need. `taffish-index`
checks releases and publishes static data for `taf` and Web Hub. Gitee mirrors
repositories. Maintainers use `hubctl` locally to review updates.

This page describes how those components interact. For exact fields and
options, consult the workflows, the [project specification](../../standards/en/taffish-project-spec.md)
and the [index specification](../../standards/en/hub-index-spec.md).

## Current State

| Task | Owner | Trigger and result |
| --- | --- | --- |
| App image | Each App repository | `taf new NAME --tool --docker` generates `.github/workflows/build-image.yml`. A version tag or manual run can start the build. |
| Index | `taffish-index` | A scheduled check or manual request can start an update. Only the aggregation job can publish changes. |
| Web Hub | `taffish.github.io` | The build verifies the Index and descriptions. Eligible builds deploy to GitHub Pages. |
| Update review | Hub maintainers | `hubctl` checks upstream sources and helps maintain the review queue. A full check can change queue records. |

Maintainers review migrations, licenses, test results and scientific validity.
They decide whether to publish a release and archive its source.

## Overall Data Flow

```mermaid
flowchart TD
    A["maintainer<br/>taf new / edit / taf check"] --> B["taf publish --yes<br/>commit + tag + push"]
    B --> C["taffish/&lt;app&gt;<br/>canonical app repository"]
    C --> D["app image workflow<br/>build-image.yml"]
    D --> E["GHCR image<br/>ghcr.io/taffish/&lt;app&gt;:&lt;version&gt;-r&lt;release&gt;"]
    C --> F["index workflow<br/>taffish-index build-index.yml"]
    F --> G["taffish-index<br/>index/index.json"]
    G --> H["taf update/search/info/install"]
    G -.->|interface_source| N["taffish/interface-catalog<br/>pinned manifest and ZIPs"]
    N --> H
    G --> O["Web Hub build<br/>hub-pages.yml"]
    N --> O
    O -->|validated update| I["taffish.github.io<br/>GitHub Pages"]
    C --> J["Gitee mirror<br/>taffish-org/&lt;app&gt;"]
    G --> K["Gitee mirror<br/>taffish-org/taffish-index"]
    N --> P["Gitee mirror<br/>taffish-org/interface-catalog"]
    L["hubctl<br/>update review"] --> M["update/updates.md<br/>maintainer queue"]
```

The arrows show data dependencies. Pushing an App tag does not directly trigger an index update.

## Automation 1: App Image Publishing

App image publishing belongs to each taf-app repository. It does not belong to `taffish-index` or `taffish.github.io`.

Typical layout:

```text
taffish/<app>/
  taffish.toml
  docker/Dockerfile
  .github/workflows/build-image.yml
```

Run `taf new NAME --tool --docker` with your App name in place of `NAME`.
The generated workflow handles the following steps.

1. Runs on tag push `v*` or manual `workflow_dispatch`.
2. Checks out the triggering ref, or an explicit `source_ref` for a manual recovery.
3. Reads and validates package version/release plus `[container].image`,
   `[container].dockerfile`, and `[container].build_platforms` with Python
   `tomllib`.
4. Requires the source tag and image tag to match the declared
   `<version>-r<release>` identity.
5. Builds declared platforms independently on native GitHub-hosted runners:
   `linux/amd64` on `ubuntu-24.04` and `linux/arm64` on
   `ubuntu-24.04-arm`.
6. Uses a separate Buildx cache scope and a source-commit-specific temporary
   image for each architecture.
7. Publishes the final manifest only after every declared platform image for
   that source commit is available.
8. Verifies that the final manifest contains exactly the declared platforms,
   ignoring BuildKit attestation entries reported as `unknown/unknown`.

`build_platforms` is a publication contract, not a best-effort preference. A
failed declared architecture fails the workflow; the template does not fall
back to QEMU and does not publish an incomplete manifest. Manual
`workflow_dispatch` accepts `source_ref` and a `platforms` subset so a failed
architecture can be rebuilt without rebuilding successful architectures. The
manifest step still requires all declared architecture images from the same
source commit, so recovery cannot silently reuse stale outputs.

The default generated template supports native `linux/amd64` and
`linux/arm64`. Declaring arm64 does not prove that an upstream tool or its
dependencies support arm64; app maintainers must validate that separately.
GitHub-hosted runner availability and billing can differ for public and private
repositories, according to current GitHub policy.

The image workflow may run repository-local smoke checks, but the canonical
accept/reject decision for the public package index belongs to the index
builder, because it can inspect the final published image digest/platform set.

Required permissions:

```yaml
permissions:
  contents: read
  packages: write
```

Image tags should match TAFFISH version ids:

```text
ghcr.io/taffish/<app>:<version>-r<release>
```

The app workflow should not:

1. Edit `taffish-index` by hand.
2. Generate the global index.
3. Synchronize Gitee.
4. Overwrite published tags.
5. Use `latest` as a formal app reference.

Changing TAFFISH does not rewrite workflows already committed to existing app
repositories. Migrating an existing app to a newer generated workflow is a
separate, reviewed maintenance change.

## Automation 2: Index Scanning And Generation

The [index workflow](https://github.com/taffish/taffish-index/blob/main/.github/workflows/build-index.yml)
checks every **4 hours**. A scheduled run skips both App processing and the
interface catalog check if the last commit on `main` that changed
`index/reports/latest.json` is less than **20 hours** old. A successful run
can therefore leave the index unchanged.

Manual runs bypass the interval. Leave all inputs at their defaults for a
normal update, or select one of these mutually exclusive options.

| Input | Effect |
| --- | --- |
| `catalog_only=true` | Verify the interface catalog without scanning Apps or publishing an index. Verification alone never changes the catalog pointer. |
| `backfill_limit` | Select 1–50 as the maximum number of additional historical releases to check in this batch. |
| `retry_failed=true` | Retry only failed or unchecked records that still match the exact inputs. |

The production workflow uses `scripts/index-phase.lisp` in four stages.

1. `plan` scans the `taffish` organization for immutable release tags. Default-branch snapshots are excluded.
2. `inspect` checks the published image digests and platforms for planned container tasks.
3. `smoke` records separate results for Docker, Podman and Apptainer. The App repository supplies the image.
4. `aggregate` combines and checks the results. Only this job has `contents: write` and can commit and push changes under `index/` to `main`.

When no container tasks are needed, the planning job supplies empty results
and the workflow still checks the aggregate. See the [index repository](https://github.com/taffish/taffish-index#readme)
for the full procedure.

The index records the source commit for release tags. When `source.commit`
is present, `taf install` checks the resolved source against it before
building the command, including when using a mirror.

## Automation 3: Web Hub Display

The Web Hub build pins a `taffish-index` commit and the `interface-catalog` snapshot
it selects, then verifies the descriptions for each release. Browsers use the
deployed static pages and data. Newly indexed releases appear after a new build
and deployment.

`.github/workflows/hub-pages.yml` checks pushes and pull requests to `main`.
Manual runs default to validation only. With `HUB_PAGES_ENABLED=true` in the
official repository, a scheduled job compares the Index with the published
`/build-receipt.json` at minute 43 of each hour (UTC). A change in generation
time alone can reuse the previous build. Only validated builds from `main`
that need an update can deploy.

If Web Hub and the CLI disagree, check the last successful Pages deployment
and the published receipt's `index_commit` and `interface_source.commit`.
Compare these with the CLI's index URL, cached index and exact version ID.
`taf update` refreshes the local index independently.

## Automation 4: Gitee Mirror Sync

Gitee organization:

```text
taffish-org
```

It is an access and install optimization layer for users in China, not the canonical publishing source. Mirror sync can be done manually, by Gitee mirror features, or by a separate GitHub Actions pipeline. The principles stay the same:

1. GitHub `taffish` remains canonical.
2. Gitee `taffish-org` mirrors repositories, tags, the Index and the `interface-catalog` commit it pins, including `catalog.json` and the `interface.zip` files required by individual releases.
3. Index source records should not be rewritten to Gitee.
4. The official Gitee index URL also selects the Gitee Catalog site. `[[source.rewrite]]` changes only App source URLs.
5. `taf publish` still targets GitHub only.

Typical China profile:

```toml
[index]
url = "https://gitee.com/taffish-org/taffish-index/raw/main/index/index.json"

[[source.rewrite]]
from = "https://github.com/taffish/"
to = "https://gitee.com/taffish-org/"
enabled = true
```

GitHub Actions workflow files may be mirrored to Gitee, but that does not mean Gitee will execute them with GitHub Actions semantics. The mirror layer is a distribution path, not a second canonical CI/CD layer.

Container registries are separate. `source.rewrite` rewrites app repository clone URLs only; it does not automatically rewrite `ghcr.io/taffish/<app>`. If some users cannot reach GHCR, the app must publish or declare an image source those users can access, or TAFFISH must later add container-image rewrite support.

## Maintainer Automation: hubctl

Hub maintainers use `hubctl` to check upstream sources and manage
`update/updates.md`. A full `hubctl check --all` can write to the queue
and, in versions that support it, record publication checks for registered
candidates. A closed item alone does not establish that an App was published.

To preview a single App from the **Hub workspace root**, use the local build
and replace the example path with the project directory.

```sh
hubctl/target/hubctl check --app-root repos/apps/bio/tools/augustus --no-write
```

From inside that App, use `hubctl check --no-write` if `hubctl` is on
`PATH`. See [Hub workspace and queue](taffish-hub-architecture.md) and the
`hubctl/README.md` that accompanies your build. Maintainers review changes
and publish Apps separately.

## Recommended Trigger Matrix

| Automation | Repository | Trigger | Writes | Failure impact |
| --- | --- | --- | --- | --- |
| app image build | `taffish/<app>` | tag push `v*` / manual | GHCR package | Affects that app's container runtime. |
| index build | `taffish/taffish-index` | scheduled interval check / manual | `index/` JSON | Affects app discovery/search/install metadata freshness. |
| Web Hub | `taffish.github.io` | hourly check, push or PR to `main`, or manual run | GitHub Pages after deployment checks pass | Affects website display only. |
| Gitee mirror sync | mirror pipeline | scheduled / manual | `gitee.com/taffish-org/*` | Affects China mirror path only. |
| update review | local `taffish-hub` | maintainer request | `update/updates.md` | Affects maintainer update queue only. |

## Why Split Automations

The split is for responsibility isolation:

1. App image builds can be slow, costly, and sensitive to upstream build failures; they should not block the global index.
2. Index generation should be lightweight, repeatable, and manually rerunnable; it should not own all app build permissions.
3. Web Hub is presentation; failures should not break CLI use.
4. Gitee mirrors optimize access paths and must not change canonical metadata.
5. Upstream checks are maintainer reminders and should not auto-upgrade scientific software.

This design also lets early single-maintainer work scale to multiple maintainers: each app can have its own maintainer while `taffish-index` and organization governance remain under core maintainers.

## Suggested Release Order

For a containerized app:

1. Run `taf check` and the required scientific checks. Build the wrapper and image locally with `taf build --all`, then test them separately. The publishing command accepts source without prebuilt artifacts.
2. Preview the release with `taf publish --release --dry-run`. Even a dry run requires a valid [`help-v1` description](../../standards/en/taffish-project-spec.md#app-parameter-description) in `docs/interface.cwl` that matches the full App version and sets `taffish:status` to `ready`.
3. Run `taf publish --release --yes`.
4. Wait for the app repository `build-image.yml`, then confirm GHCR package is public.
5. Request or wait for a normal update by `build-index.yml` in `taffish-index`. Check the index entry and `[smoke]` results for the exact version.
6. Run `taf update` and `taf install <app> <selector>`. Verify the source commit, then run the versioned command on a small example and check its output and exit status. Check `version_id` before reusing a [selector](../../standards/en/hub-index-spec.md#version-id) from compact `taf info` JSON. For ID `v1.2.3-r1`, pass `vv1.2.3-r1`.
7. Sync the Gitee mirror and verify installation of the same release in a separate test home with the China profile. Follow the [mirror checks](app-release-lifecycle.md#phase-10-gitee-and-china-mirror-verification) for a release that uses the Catalog.

For the full app state model, manual checkpoints, and failure recovery, see [App Release Lifecycle](app-release-lifecycle.md).

## Maintenance Checklist

When changing the automation system, check:

1. The workflow generated by `taf new NAME --tool --docker` still reads `[container]`.
2. App image tags still equal `<version>-r<release>`.
3. `taf publish --yes` still verifies or creates the `v<version>-r<release>` tag.
4. `taffish-index` still scans GitHub `taffish`.
5. `taffish-index` still writes static JSON only and does not build images.
6. Gitee mirrors preserve canonical GitHub identity and serve the Catalog manifest and selected ZIP at the pinned commit.
7. Checks in `hubctl` leave App source and published releases unchanged.
