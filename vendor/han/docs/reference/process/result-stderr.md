# `han.process:result-stderr`

[简体中文](result-stderr.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-stderr result) → octets or nil
```

## Description

The captured stderr prefix. Empty captured output has length zero. An uncaptured stream returns `nil`. Check `result-stderr-status` before decoding.

[Process supervision](../../user/process.md)

## Examples

Write to standard error.

```lisp
(coerce (han.process:result-stderr
 (han.process:run-program-supervised '("/bin/sh" "-c" "printf Z >&2") :max-output-bytes 64)) 'list)
;; => (90)
```

Discard both channels.

```lisp
(han.process:result-stderr
 (han.process:run-program-supervised '("/usr/bin/true") :output :null :error-output :null))
;; => nil
```
