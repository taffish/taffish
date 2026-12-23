# ASDF System And Module Map

The [main system](../../../taffish.asd) `taffish` and the [development system](../../../taffish.dev.asd) `taffish.dev` both require Han Lisp 0.5.1 or later. This checkout includes [Han Lisp 0.5.1](han/README.md).

## Main System Load Order

`taffish.asd` uses `:serial t`. This means files load in order, and later files may depend on definitions from earlier files. The order itself is a dependency chain and should not be adjusted casually.

The current order can be divided into five groups plus the AI-facing MCP layer:

```text
taffish-i18n
  package
  locale
  render
  catalog
  builtin

taffish-core
  package
  model
  lexer
  parser
  input
  binder
  emitter/model
  emitter/registry
  emitter/builtins/taf-app
  emitter/builtins/taffish
  emitter/builtins/shell
  emitter/builtins/container
  flow
  compiler
  main

taf-core
  package
  version
  display
  progress
  project/i18n
  project/common
  project/digest
  project/interface-reader
  project/interface-metadata
  project/interface-io
  project/interface-form-rules
  project/interface-bind-values
  project/interface-bind-conditions
  project/interface-bind-plan
  project/interface-profile
  project/interface-v1
  project/interface-v1-form
  project/interface-bind
  project/new
  project/check
  project/compile
  project/build
  project/run
  project/publish
  hub/i18n
  hub/catalog-common
  hub/info
  hub/catalog-manifest
  hub/catalog-verify
  hub/catalog-fetch
  hub/catalog-cache
  hub/catalog-history
  hub/catalog-object
  hub/update
  hub/search
  hub/install-interface-store
  hub/install-interface
  hub/install
  hub/uninstall
  hub/list
  hub/which
  hub/diagnostics
  hub/repair
  hub/upgrade
  hub/interface-upgrade
  hub/installed-view
  hub/interface-status
  hub/flow-help
  hub/invocation
  system/home
  system/config
  system/history-i18n
  system/history
  system/doctor-i18n
  system/doctor

taffish-cli
  package
  i18n
  run
  main

taf-cli
  package
  i18n
  run
  main

docs/standards/en
  taf-language-spec.md
  taffish-project-spec.md
  argument-passing.md
  generated-shell-contract.md
  runtime-container-spec.md

taffish-mcp
  package
  mode
  protocol
  reference
  i18n
  compiler
  app
  project
  tools
  interface
  runner-policy
  runner-oci
  runner
  invocation
  resources
  prompts
  server
  main
```

MCP embeds the five English specifications at compile time. Keep these inputs in source builds. The [MCP execution code](taffish-mcp/usage.md) builds into `taffish-mcp`. It uses [han.process](../../../vendor/han/docs/user/process.md) for process supervision and background launches. Execution stays disabled by default.

For `help-v1`, start with `interface-v1` and `interface-v1-form` for static checks. They reuse the earlier `interface-bind-*` modules to assess examples. `interface-bind` exposes the invocation planner and checks wrapper transport separately.

## Development System

`taffish.dev.asd` preserves the production load order and adds tests alongside the modules they cover. In `taffish-mcp`, these include `reference-test`, `interface-test`, `invocation-test` and `runner-test`. Test definitions stay out of release binaries.

Hub tests include `catalog-manifest-test`, `catalog-verify-test`, `catalog-fetch-test`,
`catalog-test`, `catalog-history-test`, `install-interface-store-test`,
`install-interface-test`, `interface-upgrade-test` and `interface-status-test`.
Production loads the
project interface checker before the Hub so that `taf check`, catalog verification
and post-install checks use the same CWL rules.

Shared `display` and `progress` helpers also have development-only test files.
`progress` depends on the existing display-width helper and must load before
the project and Hub command implementations that report human status.

Whenever a production component is added, removed, or reordered, update
`taffish.asd` and `taffish.dev.asd` together. The development system may add
tests, but it must not silently define business behavior required only for
tests.

## Meaning Behind Load Order

`taffish-i18n` loads after `han` and before the language/business layers. It
provides a narrow human-presentation API without depending on `taf-core`.
`taffish-core` then defines the complete TAF language compilation capability
from source to shell. `taffish-cli` only wraps a command-line entry point around
it.

`taf-core` integrates compilation with project, Hub and runtime services. `taffish-core/flow` reads inline calls and redirects from TAF source. `taf-core/hub/flow-help` uses the verified local installation to resolve child help one step at a time. `taf-cli` dispatches user commands. `taffish-mcp` uses the core APIs for queries and previews and keeps approval and isolated execution in the runner.

## han System

`vendor/han/han.asd` defines the built-in base library. It is currently split into:

```text
test
host
process
digest
deflate
zip
source
os
path
json
args
```

`han` is not TAFFISH business logic. It is the stable foundation TAFFISH needs. Argument specification parsing lives in `han.args`, JSON parsing in `han.json`, and path handling in `han.path`, so `taffish-core` and `taf-core` do not need to reimplement these basics.

## Relationship Between Packages And Systems

TAFFISH package boundaries mostly align with system boundaries:

| Package | Main directory | Meaning |
| --- | --- | --- |
| `taffish.i18n` | `taffish-i18n/` | Shared human-language resolution, catalogs, and safe fallback. |
| `taffish.core` | `taffish-core/` | Core TAF compiler API. |
| `taffish.cli` | `taffish-cli/` | `taffish` command implementation. |
| `taf.core` | `taf-core/` | Core business API behind the `taf` command. |
| `taf.cli` | `taf-cli/` | `taf` command implementation. |
| `taffish.mcp` | `taffish-mcp/` | MCP stdio server for AI clients. |
| `han.*` | `vendor/han/` | Base library subpackages. |

When adding a file, first decide which package responsibility it belongs to, then decide where the file should live. The directory is the concrete form of package and system boundaries.

## Checkpoints Before Editing ASDF

Before editing `taffish.asd`, `taffish.dev.asd`, or `vendor/han/han.asd`, check:

1. Whether the new file really needs to be loaded by the system.
2. Whether every structure, function, or macro it depends on has already loaded before it.
3. Whether it introduces a reverse dependency, such as `taffish-core` calling `taf-core`.
4. Whether the corresponding package needs an updated `:export`.
5. Whether this document and the relevant module docs need updates.

The most common risk is putting upper-level command behavior into the lower-level language core. Concepts such as Hub, install, and project metadata belong to `taf-core`; they should not leak into `taffish-core`.
