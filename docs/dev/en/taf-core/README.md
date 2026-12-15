# taf-core

`taf-core` is the business core behind the `taf` command. It extends the compilation capability of `taffish-core` into project, build, run, Hub, install, config, and diagnostic workflows.

## Role

`taffish-core` answers "how to compile TAF into shell", while `taf-core` answers "how to use TAF as a distributable, installable, runnable, maintainable application ecosystem".

## System Position

```text
taffish-core
  -> taf-core
  -> taf-cli / taffish-mcp
```

`taf-core` calls `taffish-core` for compilation. Both `taf-cli` and `taffish-mcp`
use `taf-core`. The language core stays independent of installation state.

## Subsystems

| Subsystem | Path | Role |
| --- | --- | --- |
| project | `project/` | Create, check, compile, build, run and publish Apps. Validate interface descriptions and plan arguments. |
| hub | `hub/` | Update the Index and interface catalog, query and manage installations, and read verified App descriptions. |
| system | `system/` | Home directories, config, history, and diagnostics. |

## Public API

Human-only [command status](command-progress.md) is shared internally by slow
operations; it does not add a public API or alter machine results.

The main `taf-core/package.lisp` exports are grouped by use.

| Category | Examples |
| --- | --- |
| Project | `project-new`, `project-check`, `project-compile`, `project-build`, `project-run`, `project-publish` |
| Hub | `hub-update`, `hub-info`, `hub-search`, `hub-install`, `hub-install-all`, `hub-outdated`, `hub-upgrade`, `hub-prune`, `hub-uninstall`, `hub-list`, `hub-which` |
| [App interfaces and Flow help](../api/taf-core-api.md#interface-api) | `installed-interface-view`, `evaluate-interface-invocation`, `plan-interface-invocation`, `flow-step-help`, `flow-slot-help` |
| System | `system-config`, `system-config-path`, `system-config-init`, `system-doctor`, `system-history`, `system-record-history-event` |

For the complete export list, see `taf-core/package.lisp`. Internal adapters
such as `decode-utf8-octets` and `compile-isolated-invocation` are exported for
use between modules. The latter compiles local source for an MCP plan without
running it.

## Design Boundaries

`taf-core` is the business layer, but its boundaries should remain clear:

1. Project metadata checking belongs in `project/check.lisp`.
2. Hub index schema and package parsing belong in Hub files such as `hub/info.lisp`.
3. Config defaults and source merging belong in `system/config.lisp`.
4. Filesystem directory conventions belong in `system/home.lisp`.
5. CLI help, argument parsing, and subcommand dispatch belong in `taf-cli`;
   business-layer human messages belong beside the `taf-core` renderer that
   owns their semantics and use `taffish.i18n`.
6. Human localization must not alter JSON, persisted state, generated shell,
   external process output, or MCP projections.

## Related Topics

- [Project System](project-system.md)
- [project/common And package](project-common.md)
- [project/new](project-new.md)
- [project/check](project-check.md)
- [project/compile And project/run](project-compile-run.md)
- [project/build](project-build.md)
- [project/publish](project-publish.md)
- [Hub System](hub-system.md)
- [hub/update, info, search](hub-index-query.md)
- [hub/install, uninstall](hub-install-uninstall.md)
- [hub/outdated, install-all, upgrade, prune](hub-maintenance.md)
- [hub/list, which](hub-list-which.md)
- [System Layer](system-layer.md)
- [system/home And config](system-home-config.md)
- [system/history And doctor](system-history-doctor.md)
