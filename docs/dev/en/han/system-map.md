# han ASDF And Package Boundaries

The [main and development systems](../01-asdf-system-map.md) both use `han` from [Han Lisp 0.5.1](README.md). All eleven packages load together.

## Load Order

`vendor/han/han.asd` uses `:serial t`. The current order is:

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

On x86-64 Linux, `han.host` includes [child-linux.lisp](../../../../vendor/han/host/child-linux.lisp), which compiles and embeds [child-linux.c](../../../../vendor/han/host/child-linux.c). Keep both files in the source tree. See the [build requirements](../build-from-source.md#requirements).

This order reflects dependency direction:

1. `test` is minimal and supports tests for other han subsystems.
2. `host` owns native child tokens. `process` uses them to supervise direct children.
3. `digest` and `deflate` load before `zip`, which uses them to check CRC-32 and decode compressed entries.
4. `source` provides a character cursor abstraction.
5. `os` wraps files, environment, and shell on top of host.
6. `path` wraps pathname behavior on top of host.
7. `json` provides JSON needed by index/config/metadata.
8. `args` provides the TAFFISH argument system.

## Package Responsibilities

| Package | Directory | Role |
| --- | --- | --- |
| `han.test` | `test/` | Tiny test framework. |
| `han.host` | `host/` | Host operations for SBCL, LispWorks, Unicode ECL and 64-bit CCL. |
| [`han.process`](../../../../vendor/han/docs/user/process.md) | `process/` | Supervise a child with output limits and cancellation, or launch a background program. |
| [`han.digest`](../../../../vendor/han/docs/user/digest.md) | `digest/` | SHA-256 and ZIP-compatible CRC-32 for files, streams and bytes. |
| [`han.deflate`](../../../../vendor/han/docs/user/deflate.md) | `deflate/` | Raw DEFLATE decoding with an output limit. |
| [`han.zip`](../../../../vendor/han/docs/user/zip.md) | `zip/` | Read-only access to classic ZIP archives with STORE or DEFLATE entries. |
| `han.source` | `source/` | Character source, mark, span, match, and consume. |
| `han.os` | `os/` | IO, environment variables, executable lookup, shell command execution. |
| `han.path` | `path/` | Pathname normalization, join, relative path, file and directory operations. |
| `han.json` | `json/` | JSON parsing, encoding, reading, and writing. |
| `han.args` | `args/` | argv lexing, argument specifications, binding, and query. |

## Dependency Boundary

`han` should not depend on TAFFISH business packages. In particular, it should not know about:

1. The TAF language.
2. taf-apps.
3. Hub index schema.
4. GitHub/Gitee organization structure.
5. Bioinformatics tool semantics.

If a capability is reused by multiple TAFFISH layers and is not business-specific, it may belong in `han`. If it only serves Hub, project, or the TAF compiler, keep it in the corresponding upper layer.

## Checkpoints Before Editing ASDF

When adding a han file, check:

1. Whether it truly belongs to the base library.
2. Whether it introduces a reverse dependency on upper TAFFISH packages.
3. Whether an API needs to be exported.
4. Whether ASDF load order is affected.
5. Whether corresponding detailed docs need to be added.

