# `han.host:with-cli-error-boundary`

[简体中文](with-cli-error-boundary.zh-CN.md)

*Macro*

## Syntax

```text
(han.host:with-cli-error-boundary (prefix) form*) → values of the body
```

## Description

Wrap the outermost entry point of a command-line program. Evaluates `prefix` once, returns all values on normal completion, and attempts to report an unhandled error to standard error with that prefix before calling `quit` with status 1. The application controls normal exit. Host adapters handle interrupts according to their runtime. A failed final output flush changes a requested success to a failure. Keep this process-exiting boundary outside library calls.

## Examples

Preserve both results of a successful computation.

```lisp
(han.host:with-cli-error-boundary ("[APP]")
  (floor 11 4))
;; => values (2 3)
```

Handle an expected condition inside the application.

```lisp
(han.host:with-cli-error-boundary ("[APP]")
  (handler-case (parse-integer "none")
    (parse-error () :invalid)))
;; => :INVALID
```

[`han.host:quit`](quit.md) · [`han.host:configure-runtime-io`](configure-runtime-io.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
