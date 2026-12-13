# `han.process:result-close-error`

[简体中文](result-close-error.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-close-error result) → condition or nil
```

## Description

Return the condition raised by `close-child`, or `nil` if closing succeeded. On a partial result this can differ from the first cleanup error. For a `han.host:child-process-error` check `han.host:child-error-token`. If present, keep that token, finish waiting and close it again. Never relaunch the command to recover its status.

## Examples

Check a successful close after a nonzero exit.

```lisp
(han.process:result-close-error
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 9") :max-output-bytes 0))
;; => nil
```

An output limit can stop collection even when closing succeeds.

```lisp
(let ((r (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1)))
  (list (han.process:result-reason r) (han.process:result-close-error r)))
;; => (:output-limit nil)
```
