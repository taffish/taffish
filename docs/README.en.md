# TAFFISH Documentation

This directory records implementation, specification, and ecosystem design knowledge for TAFFISH. It is written for maintainers, contributors, taf-app authors who need deeper contracts, and users who want to understand how the local CLI, Hub index, containers, mirrors, and MCP interface fit together.

Ordinary users can start from the root [README](../README.md) and the public
[TAFFISH documentation](https://github.com/taffish/taffish-docs). The documents
here go deeper than installation and basic command usage.

## Start Here

- New users: start with the [core installation](../README.md#quick-install), then [try a versioned app](../README.md#first-run).
- Guided users: use the public
  [TAFFISH Quick Start](https://github.com/taffish/taffish-docs/blob/main/en/quick-start.en.md).
- Source builders and contributors: begin with the
  [Developer Manual](dev/README.en.md) and
  [Build From Source](dev/en/build-from-source.md).
- Flow authors: read [Argument Substitution, Forwarding, And Display](standards/en/argument-passing.md)
  before combining ordinary parameters, `@:`, `*ARGV*`, and taf-app command mode.
- Installer maintainers: use the source-adjacent
  [Installer Manual](../install/README.md) for provider generation,
  verification, transaction, permission, and conformance-test contracts.
- App authors: use the [English `help-v1` CWL profile and checked example](standards/en/taffish-project-spec.md#app-parameter-description) when preparing a version for publication.
- To verify a platform package, follow the [release verification instructions](../install/README.md#release-verification).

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
