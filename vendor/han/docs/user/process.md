# han.process · Supervise a child or start a background program

[User guide](README.md) · [简体中文](process.zh-CN.md) · [Package reference](../reference/README.md#process)

| What you need | Entry point |
| --- | --- |
| Text on stdout and stderr plus an exit code | [`han.os:run-program`](../reference/os/run-program.md) |
| Deadlines, cancellation and bounded binary output with separate channel statuses | [`run-program-supervised`](../reference/process/run-program-supervised.md) |
| An independent launch without reading output or waiting for completion | [`start-background-program`](../reference/process/start-background-program.md) |
| Your own event loop and control of the pipes | [`han.host:start-child`](../reference/host/start-child.md) |

## Check both collection and exit status

The supervisor reads the pipes, waits for the direct child, arranges reaping and returns one [`result`](../reference/process/result.md). Both channels can be complete even when the program exits with a nonzero status. This example explicitly launches a shell to write two binary bytes to stdout and a diagnostic to stderr, then exit with status 7.

```lisp
(let ((r (han.process:run-program-supervised
          '("/bin/sh" "-c" "printf '\\000\\377'; printf warn >&2; exit 7")
          :timeout 5 :max-output-bytes 64)))
  (list (han.process:result-reason r)
        (han.process:result-state r)
        (han.process:result-code r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)
        (han.process:result-stderr-status r)
        (coerce (han.process:result-stderr r) 'list)))
;; => (:COMPLETED :EXITED 7 :COMPLETE (0 255) :COMPLETE (119 97 114 110))
```

| What to check | How to read it |
| --- | --- |
| [`result-reason`](../reference/process/result-reason.md) | `:completed` means the child exited or received a terminating signal and all captured channels reached EOF. Other reasons are `:output-limit`, `:cancelled`, `:timeout`, `:drain-timeout` and `:error`. |
| [`result-state`](../reference/process/result-state.md) | For `:exited` read [`result-code`](../reference/process/result-code.md). For `:signaled` read [`result-signal`](../reference/process/result-signal.md). Inapplicable fields are `nil`. A state of `:running` or `:unknown` leaves termination unconfirmed. |
| [`result-stdout`](../reference/process/result-stdout.md), [`result-stderr`](../reference/process/result-stderr.md) | Each captured stream has its own byte vector, empty for zero bytes. Uncaptured streams return `nil`. Ordering is preserved within each stream only. |
| [`result-stdout-status`](../reference/process/result-stdout-status.md), [`result-stderr-status`](../reference/process/result-stderr-status.md) | Only `:complete` confirms a full stream. `:truncated` means a byte exceeded a limit. `:incomplete` means EOF was never observed. Treat both as prefixes. `:uncaptured` means no pipe was requested. |
| [`result-reaped-p`](../reference/process/result-reaped-p.md) | Did this call confirm reaping of the direct child? Check the status of any descendants separately. |

## Limit the output

Give every capture pipe a nonnegative integer budget. Use `:max-output-bytes` across both streams, `:max-stdout-bytes` and `:max-stderr-bytes` for individual streams, or both kinds of limit together. Zero allows empty output. Exactly filling the budget can succeed. One more byte stops collection. [`result-limit`](../reference/process/result-limit.md) records the first limit reached as `:stdout`, `:stderr` or `:combined`. The individual limit wins a tie on the same byte. If both pipes have data in one pass, stdout uses the shared budget first.

```lisp
(let ((r (han.process:run-program-supervised
          '("/usr/bin/printf" "%s" "ABCD")
          :timeout 5 :max-stdout-bytes 3 :error-output :null)))
  (list (han.process:result-reason r)
        (han.process:result-limit r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)
        (han.process:result-stderr-status r)))
;; => (:OUTPUT-LIMIT :STDOUT :TRUNCATED (65 66 67) :UNCAPTURED)
```

## Choose the program, environment and pipes

On x86-64 Linux, supervision and background launch share the embedded launcher. Neither needs to write files in the working directory, HOME or a temporary directory. Failure to load the module signals `child-process-error` with operation `:launcher` before the target runs. If a supervised program starts and exits 127, `result-state` is `:exited` and `result-code` is 127. A successful background launch returns only the PID. See [deployment requirements](../upgrade-0.5.md).

Both launchers take a nonempty list. Supply an absolute executable path followed by separate string arguments. Spaces, empty arguments and special characters pass through literally. Han performs no PATH search or implicit shell expansion. `:directory` sets the child’s working directory alone.

- `:environment-mode :inherit` is the default. Supplying a nonempty override list is an error.
- Use `:merge` to add or override inherited variables, for example `:environment '(("LANG" . "C") ("LABEL" . ""))`.
- Use `:replace` to pass exactly the listed variables. With `:environment nil` this gives an empty environment. Keys must be unique, nonempty and free of equals signs. Values can be empty or contain equals signs. NUL is invalid in OS strings.

Supervision connects stdin to the null device by default and gives stdout and stderr separate pipes. Choose `:null` or `:inherit` for `:input`. Each of `:output` and `:error-output` also accepts `:pipe`. Inheritance uses the corresponding OS descriptor. Han 0.5 offers no asynchronous stdin pipe. Applications choose how to frame messages and decode bytes.

## Timeouts, cancellation and cleanup

Durations are nonnegative real numbers of seconds. The default `:timeout nil` leaves running time unlimited. The clock starts after launch. Zero allows an immediate observation. Use `:cancel-p` with a zero-argument function that returns true to cancel. It runs on the calling thread, so keep it brief and nonblocking.

- If the pipes close first, the supervisor still waits for the child. If the child exits first, a descendant may still hold a pipe. `:drain-timeout` allows one extra second by default for trailing data, subject to the running deadline. Check each channel for completeness.
- On each pass, a limit violation takes priority. An unknown child state stops collection with `:error`. A confirmed complete result ends collection. Otherwise, cancellation takes precedence over a running timeout, which takes precedence over a drain timeout on the same pass.
- On early stop, the supervisor requests TERM only for a running direct child. `:grace-period` defaults to one second. If still running, the child receives a KILL request followed by up to one more second of waiting. Cleanup retains no new bytes. Launch, callbacks and cleanup can push total elapsed time past `:timeout`.

## Start a background program

A background launch creates a new session, connects all three standard descriptors to the null device and closes the rest. The host arranges reaping. A worker can continue after its parent exits. Use the PID for diagnostics only. For proof of completion, have the application record a receipt.

```lisp
(plusp (han.process:start-background-program
        '("/usr/bin/true") :environment-mode :replace :environment nil))
;; => T
```

On ECL, Han starts a single wait thread when it first has a pending wait to transfer. It can reap a short job while longer jobs are running. It sleeps when idle and stays available for the lifetime of the Lisp process.

## Handle errors

- Invalid arguments or missing output budgets fail before launch. On [`han.host:child-process-error`](../reference/host/child-process-error.md), check [`child-error-token`](../reference/host/child-error-token.md). A returned token means the child started but the handoff for reaping failed. Keep that token and use the [host operations](host.md) to wait or retry closing. Do not relaunch. If execution is uncertain, check for external effects first.
- A failed host operation during supervision or an error during cleanup can signal [`supervision-error`](../reference/process/supervision-error.md). Use [`supervision-error-cause`](../reference/process/supervision-error-cause.md) for the original condition, [`supervision-error-result`](../reference/process/supervision-error-result.md) for partial results and [`result-cleanup-error`](../reference/process/result-cleanup-error.md) for the first cleanup error. A cancellation callback’s own error or nonlocal exit continues after cleanup.
- Check [`result-close-error`](../reference/process/result-close-error.md) separately. If the condition carries a token, finish the wait and close the token. A pipe failure during the grace period leaves the deadline in force. If a callback unwinds without a result and a wait cannot be transferred, the host retains it. In a long-running service, periodically call [`reap-pending-children`](../reference/host/reap-pending-children.md) if no further launches are planned.

Han targets Apple Silicon macOS and x86-64 Linux. Native launch relies on the system C library. Recheck [reaping and descriptor inheritance](../developer/README.md#who-owns-a-controlled-child) when porting or upgrading runtimes. CCL on Apple Silicon has an [intermittent host process exit issue](../developer/README.md#ccl-process-exit-on-apple-silicon). Verify the calling program’s exit status separately from the status of the child it launched.

At the REPL use [`help`](../reference/process/help.md) and [`version`](../reference/process/version.md) for usage and version information. [Implementation](../../process/supervise.lisp) · [Tests](../../process/test.lisp)
