# `han.process:result-state`

[简体中文](result-state.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-state result) → keyword
```

## Description

Child state at the last observation. `:exited` and `:signaled` are final. `:running` or `:unknown` means termination was not confirmed.

[Process supervision](../../user/process.md)

## Examples

Observe a silent program.

```lisp
(han.process:result-state
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => :exited
```

Observe a signal.

```lisp
(han.process:result-state
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => :signaled
```
