# `han.process:run-program-supervised`

[简体中文](run-program-supervised.zh-CN.md)

*Function*

## Syntax

```text
(han.process:run-program-supervised command &key directory (environment-mode :inherit)
    environment (input :null) (output :pipe) (error-output :pipe)
    max-output-bytes max-stdout-bytes max-stderr-bytes
    timeout cancel-p (grace-period 1) (drain-timeout 1)) → result
```

## Description

Run an absolute program and literal arguments. Pass the directory, environment and channels accepted by `han.host:start-child`. Bound every captured channel with a nonnegative individual or shared octet budget. The first byte beyond a limit stops collection. Missing limits signal `simple-error`. Check both byte vectors and their separate completion statuses.

TIMEOUT in seconds starts after launch. Its default `nil` has no running deadline. A nonblocking zero-argument CANCEL-P function requests cancellation by returning true. After exit, allow DRAIN-TIMEOUT seconds for trailing data. On early stop, allow GRACE-PERIOD seconds after TERM before KILL, then wait up to one further second. Nonzero exits and signals are data. Host launch failures signal `han.host:child-process-error`. A failed supervisor can signal `supervision-error` with partial results. A callback’s own error propagates after cleanup.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

On x86-64 Linux, failure to prepare the embedded launcher signals a child error with operation `:launcher`. A missing executable or directory reports `:spawn`. A successfully started program that exits 127 returns a result with `result-code` 127. [Runtime requirements](../../upgrade-0.5.md)

## Examples

Read a bounded binary result.

```lisp
(coerce (han.process:result-stdout
         (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 64)) 'list)
;; => (65 66)
```

Observe a nonzero exit.

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => 12
```
