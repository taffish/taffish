# Overall Architecture

TAFFISH is a shell-native reproducible execution and delivery layer for
bioinformatics command-line tools and lightweight workflows. Its local
reference implementation defines the TAF description language, compiles that
language into stable POSIX shell scripts, and uses `taf` to manage projects,
Hub consumption, installation, execution, and diagnostics. It is not a
general-purpose workflow engine.

## Command And Protocol Entrypoints

The current repository has two main command entry points and one AI protocol entry point:

| Entrypoint | Lisp package | Audience | Core responsibility |
| --- | --- | --- | --- |
| `taffish` | `taffish.cli` | TAF compiler users and low-level debuggers | Read `.taf`, run lexing, parsing, binding, emitting, and output shell. |
| `taf` | `taf.cli` | General users, taf-app authors, Hub users | Create projects, check projects, build, run, publish, install, search, and diagnose. |
| `taffish-mcp` | `taffish.mcp` | MCP-compatible AI clients | Inspect installed App interfaces and Flow steps, validate and compile TAF, preview invocations and review run results. |

The bundled [Reproducible Bioinformatics Skill](../../../skills/reproducible-bioinformatics/SKILL.md) guides agents through public Hub lookups and local checks. An agent can use an existing MCP connection or, with permission to use the local shell, start `taffish-mcp` through the Skill. [Check the mode of each connection](taffish-mcp/usage.md) separately.

The default `classic` mode exposes management tools and disables execution. An agent needs permission to make changes. In `execute` mode with a configured runner, each eligible plan requires separate human approval before it can run in an isolated container.

## Core Path

The path from TAF source text to shell is:

```text
.taf source
  -> lex-taf
  -> parse-taf
  -> normalize-input-args / normalize-input-context
  -> bind-taf
  -> compile-taf-result
  -> emitter
  -> shell script
```

This path is owned by `taffish-core`. Each step should remain as one-way, explicit, and debuggable as possible:

| Stage | Main file | Input | Output | Key responsibility |
| --- | --- | --- | --- | --- |
| Model | `model.lisp` | none | Conditions, tokens, lines, programs, results | Define data structures shared across stages. |
| Lexer | `lexer.lisp` | Text stream or string | List of `taf-line` | Split TAF text into positioned logical lines. |
| Parser | `parser.lisp` | List of `taf-line` | `taf-program` | Recognize ARGS, RUN, subtags, and argument specs. |
| Input | `input.lisp` | External args and context | Normalized input structures | Unify CLI, container, paths, CPU, and environment information. |
| Binder | `binder.lisp` | Program, args, context | `taf-result` | Bind arguments and built-ins into a compiler-ready result. |
| Emitter | `emitter/*` and `emitter/builtins/*` | Compiled blocks | Shell fragments | Convert TAF blocks to shell according to tags. |
| Compiler | `compiler.lisp` | Program or result | Shell string | Organize prelude, blocks, and finalization. |

## Upper Workflows

`taf-core` builds on `taffish-core` and turns the language compiler into a usable project system:

```text
taf new
  -> create a project with an English help-v1 template in docs/interface.cwl

taf check / publish
  -> check project metadata, entry point, dependencies and any interface locally
  -> publish requires a ready help-v1 description in the release commit

taf compile / build / run
  -> compile TAF, build a wrapper or run the project

taf update
  -> refresh the local Hub index and verify the optional catalog manifest

taf install / taf install --repair
  -> follow the index selection for the exact App release
  -> verify the bundled description or fetch the selected ZIP on demand
  -> skip new descriptions if interface is null, unknown or conflicting
  -> for legacy records without the interface field and private installs, check only the bundle

taf upgrade --interfaces
  -> preview description updates for one exact release or all installed releases
  -> apply with --yes without rebuilding Apps

taf info / search / outdated / upgrade / prune / list / which / uninstall
  -> query the Hub index or manage installed Apps and versions

taf config / history / doctor
  -> manage configuration, inspect history and diagnose the installation

taffish-mcp
  -> inspect installed options and trace static Flow steps
  -> validate, compile or preview a call without running it
  -> in execute mode, submit eligible plans for approval and retrieve receipts
```

## Directory Overview

| Path | Purpose |
| --- | --- |
| `taffish.asd` | Main TAFFISH ASDF system definition; determines load order and module boundaries. |
| `load-taffish.dev.lisp` | Development load entry point. |
| [`load-taffish.lisp`](../../../load-taffish.lisp) | Run commands from source or [build executables in `target/`](build-from-source.md#building-into-target). |
| [`scripts/build-from-source.sh`](../../../scripts/build-from-source.sh) and [`scripts/build-from-source.lisp`](../../../scripts/build-from-source.lisp) | The shell script stages and checks the executables. The Lisp adapter loads the local systems and builds each program. |
| `vendor/han/` | Built-in base library for cross-platform and common parsing capabilities. |
| `taffish-i18n/` | Shared human CLI language selection, catalogs, and safe fallback. |
| `taffish-core/` | TAF language core. |
| `taffish-cli/` | `taffish` command entry point. |
| `taf-core/` | Project, Hub, and system capabilities for `taf`. |
| `taf-cli/` | `taf` command entry point. |
| `taffish-mcp/` | MCP stdio server for AI clients. |
| `skills/reproducible-bioinformatics/` | Agent instructions, references, a handoff template and helper scripts. |
| `install/` | Platform installers and the [Skill file manifest](../../../install/skill-files.txt) shared by the packager and installer generator. |
| `completion/` | Shell completion. |
| `vim-highlight/` | TAF syntax highlighting. |

## Core Design Judgments

TAFFISH's core value comes from the combination of three things:

1. The TAF language describes tools, workflows, parameters, and container execution as compilable objects.
2. The compiled result is shell, so system boundaries are clear, runtime dependencies are light, and portability is strong.
3. `taf` and the Hub mechanism lift a single TAF program into a discoverable, installable, reproducible application ecosystem.

Maintenance work should protect these three properties. Any change that makes `.taf` hard to check statically, makes output shell opaque, or makes Hub apps hard to maintain long-term needs careful evaluation.

The current stable compilation path is `parse-taf -> bind-taf -> compile-taf-result`. `compile-taf-program` is an internal reserved function. It is not exported, not implemented, and should not be treated as a public entry point.
