# TAFFISH Documentation

[中文](README.zh-CN.md) · [Project README](../README.md) · [0.13.2 release notes](releases/v0.13.2.md)

## Start Here

Use the instructions in this checkout for TAFFISH 0.13.2. The separate [Quick Start](https://github.com/taffish/taffish-docs/blob/main/en/quick-start.en.md) may cover an earlier version.

| I want to… | Start with |
| --- | --- |
| Try TAFFISH | [Install the core commands](../README.md#quick-install), then [try a versioned App](../README.md#first-run). |
| Verify or upgrade an installation | [Verify a platform package](../install/README.md#release-verification) and [upgrade the core commands](../install/README.md#upgrade-and-removal). If the installer refuses to replace a command, [check the paths and receipt](../install/README.md#check-command-paths-and-the-installation-receipt). |
| Update the Hub index or installed Apps | [Refresh the index, repair App descriptions or preview App upgrades](../README.md#updates-and-upgrades). |
| Ask an AI assistant about tools or results | Use the [Reproducible Bioinformatics Skill](dev/en/taffish-mcp/usage.md#use-the-bundled-skill-without-client-setup) to look up a specific release, compare results or prepare a handoff. See [personal and shared Skill links](../install/README.md#agent-skill). |
| Connect an AI client over MCP | [Configure a read-only connection](dev/en/taffish-mcp/usage.md#connect-in-read-only-mode-first) to inspect installed App help and preview a call. Running an eligible plan requires separate configuration and individual approval. |
| Package a Tool or Flow | Read the [project specification](standards/en/taffish-project-spec.md) and try the [help-v1 examples](standards/en/help-v1-examples.md). Check [argument forwarding](standards/en/argument-passing.md) before exposing a step block. |
| Publish an App | Follow the [App release lifecycle](architecture/en/app-release-lifecycle.md) and [conformance checklist](standards/en/conformance-checklist.md). |
| Work on TAFFISH | Start with the [developer manual](dev/README.en.md), [source build](dev/en/build-from-source.md) or [installer manual](../install/README.md). |

## Documentation Scope

This directory prioritizes four kinds of content:

1. Code architecture: ASDF systems, packages, modules, and responsibility boundaries between files.
2. Specification drafts: system contracts for the TAF language, project format, Hub index, install metadata, config, and runtime environment.
3. System architecture: GitHub/Gitee organizations, Hub, index, release flow, mirror flow, and ecosystem operation.
4. Development workflow: what to read when changing a module, which invariants to keep, and how to avoid breaking upstream/downstream contracts.

This directory does not replace the website or public Hub user guides. Public
tutorials, system-administration guidance, app-author guides, and
application-specific examples live in `taffish/taffish-docs` or dedicated
ecosystem repositories. Paper narratives remain outside this source tree.

## Entries

- [Developer Manual](dev/README.en.md)
- [TAFFISH Specification Draft](standards/README.en.md)
- [TAFFISH System Architecture](architecture/README.en.md)
- [TAFFISH 0.13.2 release notes](releases/v0.13.2.md)
- [TAFFISH 0.13.1 release notes](releases/v0.13.1.md)
- [TAFFISH 0.13.0 release notes](releases/v0.13.0.md)
- [TAFFISH 0.12.0 release notes](releases/v0.12.0.md)

Chinese entries:

- [Chinese Developer Manual](dev/README.zh-CN.md)
- [Chinese TAFFISH Specification Draft](standards/README.zh-CN.md)
- [Chinese TAFFISH System Architecture](architecture/README.zh-CN.md)

## Writing Principles

Every developer document should first answer "why does this code exist", then answer "which APIs does it export". Listing function names alone is usually not enough, because TAFFISH's key complexity comes from contracts between modules rather than individual functions.

Specification documents should first answer "what does TAFFISH promise to the ecosystem", then explain how the current reference implementation satisfies that promise. Specifications may reference implementation, but should not be locked to concrete file layout.

System architecture documents should answer "which repositories, organizations, indexes, mirrors, and release paths make up the TAFFISH ecosystem". They may reference specification and developer docs, but their focus is not code implementation and not individual schema fields.

Recommended order:

1. Role.
2. System position.
3. Upstream and downstream interaction.
4. Core data structures or invariants.
5. Public API.
6. Implementation notes.
7. Modification guide.

## Status

This is a living documentation set. It should evolve with the source code
rather than be written only after the project is complete. The current set
contains paired Chinese and English developer, specification, and architecture
documents. Release notes are written in English. Public user documentation lives in the separate
`taffish-docs` repository; future additions here should remain source-adjacent,
such as deeper implementation topics, test contracts, and release runbooks.
