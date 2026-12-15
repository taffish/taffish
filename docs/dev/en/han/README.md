# han Base Library

TAFFISH uses the Common Lisp library in `vendor/han/` for host access, process supervision, argument parsing, paths, JSON, digests and archive reading.

This checkout includes all 764 files from [Han Lisp v0.5.1](https://github.com/HermitHan/han-lisp/releases/tag/v0.5.1), pinned to commit [`585923c43dfae5aab1ad21668eb2ac1b575439e3`](https://github.com/HermitHan/han-lisp/commit/585923c43dfae5aab1ad21668eb2ac1b575439e3). The [ASDF system](../../../../vendor/han/han.asd) selects the runtime components. The snapshot also includes tests, documentation and the [MIT license](../../../../vendor/han/LICENSE).

The `han-lisp-0.5.1.tar.gz` archive used for this import had SHA-256 `51806f4b56018834451b46998b2744c0952e75c4187df9ae03164f6429f7ebe9`.

## Upgrading to Han 0.5

Replace the entire snapshot, verify its file contents and modes, then rebuild all three commands in a fresh Lisp process. Check that ASDF resolves the local copy. Han 0.5.1 preserves the 0.5.0 calling conventions. If upgrading from 0.4, also rebuild argument specifications because their internal layout changed. See the [Han migration guide](../../../../vendor/han/docs/upgrade-0.5.md) and [TAFFISH build steps](../build-from-source.md).

Before switching or rolling back on a shared installation, stop writers and check history and lock paths. See the [installer upgrade checklist](../../../../install/README.md#upgrade-and-removal).

## Role

TAFFISH needs stable handling for paths, environment variables, external commands, JSON, argument specifications, and testing across systems. If these capabilities were scattered through `taffish-core` and `taf-core`, the business logic would quickly become hard to maintain.

`han` exists to centralize these common capabilities, allowing upper layers to depend on stable interfaces instead of repeatedly handling low-level details.

## System Position

```text
vendor/han
  -> taffish-core
  -> taf-core
  -> taffish-mcp
```

`han` sits at the bottom of the TAFFISH dependency chain. It should not depend on `taffish-core` or `taf-core`. If `han` starts knowing about the TAF language or Hub concepts, the boundary has been polluted.

## Subsystems

| Subsystem | Path | Role |
| --- | --- | --- |
| `han.test` | `test/` | Small test framework or test helpers. |
| `han.host` | `host/` | Host implementation differences, arguments, and platform-specific implementation. |
| [`han.process`](../../../../vendor/han/docs/user/process.md) | `process/` | Supervise a child with output limits and cancellation, or launch a background program. |
| [`han.digest`](../../../../vendor/han/docs/user/digest.md) | `digest/` | SHA-256 and ZIP-compatible CRC-32 for files, streams and bytes. |
| [`han.deflate`](../../../../vendor/han/docs/user/deflate.md) | `deflate/` | Raw DEFLATE decoding with an output limit. |
| [`han.zip`](../../../../vendor/han/docs/user/zip.md) | `zip/` | Read-only access to classic ZIP archives with STORE or DEFLATE entries. |
| `han.source` | `source/` | Character source abstraction. |
| `han.os` | `os/` | OS capabilities such as IO, environment variables, and shell command execution. |
| `han.path` | `path/` | Path handling and normalization. |
| `han.json` | `json/` | JSON encoding and decoding. |
| `han.args` | `args/` | Command-line argument specs, lexing, binding, and query. |

## Special Position Of han.args

`han.args` is the foundation of the TAFFISH argument system. TAF `ARGS` blocks are eventually converted by the parser into argument specs that `han.args` understands. The binder then uses `han.args` to bind external input into program results.

This means:

1. Advanced semantics of TAF arguments should not be scattered into the CLI layer.
2. Rules for defaults, required arguments, flags, repetition, and related behavior should remain inside the `han.args` contract as much as possible.
3. If the return structures of `han.args` change, check `taffish-core/parser.lisp`, `taffish-core/input.lisp`, and `taffish-core/binder.lisp`.

## Role Of han.host

`han.host` isolates Common Lisp implementation differences. The vendored library has backends for SBCL, LispWorks, Unicode ECL on macOS/Linux, and 64-bit Clozure CL on macOS/Linux. TAFFISH 0.13.0 uses SBCL built without core compression for the macOS arm64 release and LispWorks for Linux x86_64. CCL and ECL remain available for development and compatibility testing. The component selection is defined in [han.asd](../../../../vendor/han/han.asd).

If an upper module needs to branch on Lisp implementation, first consider whether that branch should move down into `han.host`.

## Modification Guide

Changes to `han` require more care than changes to upper layers because the impact surface is larger:

1. Do not introduce dependencies on TAFFISH business concepts.
2. Keep return values simple, explicit, and composable.
3. Error messages may help locate low-level problems, but should not assume the caller is necessarily `taf` or `taffish`.
4. After changing `han.args`, `han.json`, or `han.path`, inspect all direct call sites.

## Detailed Docs

- [ASDF And Package Boundaries](system-map.md)
- [han.args Overview](args-overview.md)
- [han.args Input Lexer](args-lexer.md)
- [han.args Argument Specification](args-spec.md)
- [han.args Binding And Query](args-bind-query.md)
- [han.source Character Source](source.md)
- [han.path Path Tools](path.md)
- [han.json JSON Tools](json.md)
- [han.os OS Tools](os.md)
- [han.host Host Adaptation Layer](host.md)
- [han.test Test Tools](test.md)
