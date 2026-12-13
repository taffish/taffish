# `han.process:result-stdout`

[简体中文](result-stdout.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-stdout result) → octets or nil
```

## Description

The captured stdout prefix, including an empty vector for zero bytes. Uncaptured output is `nil`. Check `result-stdout-status` first.

[Process supervision](../../user/process.md)

## Examples

Capture two bytes.

```lisp
(coerce (han.process:result-stdout
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 64)) 'list)
;; => (65 66)
```

Exceed the shared budget.

```lisp
(coerce (han.process:result-stdout
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1)) 'list)
;; => (65)
```
