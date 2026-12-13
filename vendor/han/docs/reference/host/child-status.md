# `han.host:child-status`

[简体中文](child-status.zh-CN.md)

*Function*

## Syntax

```text
(han.host:child-status child &key (timeout 0)) → state, value, timed-out-p
```

## Description

Poll a token returned by `start-child`. Return `:running`, `:exited`, `:signaled` or `:unknown`. VALUE is the exit code or signal number, otherwise `nil`. TIMEOUT is a nonnegative number of seconds or `nil` for an indefinite wait. Only an expired positive wait sets the third value to true. A wait does not read pipes or send signals. Final states are cached until close.

[Process supervision](../../user/process.md)

## Examples

Read all three values.

```lisp
(let ((child (han.host:start-child '("/bin/sh" "-c" "exit 12"))))
  (unwind-protect
      (multiple-value-list (han.host:child-status child :timeout 5))
    (han.host:close-child child)))
;; => (:exited 12 nil)
```

Poll an already collected child.

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (nth-value 1 (han.host:child-status child)))
    (han.host:close-child child)))
;; => 0
```
