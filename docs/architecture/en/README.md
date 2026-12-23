# TAFFISH Architecture Docs

This directory records TAFFISH ecosystem architecture. It is not a user manual and not a source-code developer manual. It explains how TAFFISH operates as a multi-repository, multi-artifact, multi-mirror-source system.

## Current Documents

- [GitHub Organization Architecture](github-organization.md)
- [Automation Pipeline Architecture](automation-pipelines.md)
- [App Release Lifecycle](app-release-lifecycle.md)
- [taffish-hub Architecture](taffish-hub-architecture.md)

## Architecture Layers

TAFFISH can be viewed as five ecosystem layers:

| Layer | Representative objects | Main responsibility |
| --- | --- | --- |
| Core distribution layer | `taffish/taffish` | Distribute platform packages containing `taf`, `taffish`, `taffish-mcp` and the [Reproducible Bioinformatics Skill](../../../install/README.md#agent-skill). Provide installers, shell completions and editor files. |
| App source layer | `taffish/<app>` | Source, tags, releases, Actions, and container images for each taf-app. |
| Index layer | `taffish/taffish-index`, `taffish/interface-catalog` | The Index records App releases and description sources. The Catalog supplies versioned English descriptions. |
| Presentation layer | `taffish/taffish.github.io` | Web Hub builds a static site from a pinned Index commit and Catalog snapshot for browsing versions, dependencies and install commands. |
| Mirror layer | `gitee.com/taffish-org/*` | Mirror the core distribution, App sources, Index and Catalog. |

App repositories publish their own GHCR images. `taffish-index` scans the
GitHub organization and generates a static index. Web Hub deploys builds to
GitHub Pages while the CLI updates its local index independently with
`taf update`. Gitee mirrors change access paths and preserve canonical GitHub identity.

The app release lifecycle turns these layers into a maintainer workflow: from `taf new`, `taf check`, and `taf publish`, through GHCR, index, Gitee mirror, and user-side installation verification.

The `taffish-hub` architecture explains how the maintainer-side local factory organizes app staging, index, Web Hub, public docs, website, upstream update queue, and archive snapshots.

## Relationship To Standards

Architecture docs describe where things live and how they flow. Exact formats are still defined by standards:

1. Hub index schema: [Hub Index Specification](../../standards/en/hub-index-spec.md).
2. App project format: [TAFFISH Project Specification](../../standards/en/taffish-project-spec.md).
3. Configuration and source rewrite: [TAFFISH Configuration Specification](../../standards/en/system-config-spec.md).
4. Install metadata: [Install Metadata Specification](../../standards/en/install-metadata-spec.md).
5. MCP interface: [TAFFISH MCP Interface Specification](../../standards/en/mcp-interface-spec.md).
