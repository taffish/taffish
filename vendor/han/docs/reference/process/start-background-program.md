# `han.process:start-background-program`

[简体中文](start-background-program.zh-CN.md)

*Function*

## Syntax

```text
(han.process:start-background-program command &key directory
                                      (environment-mode :inherit) environment) → pid
```

## Description

Start an absolute executable in a new session. Standard input, output and error use the null device. Other descriptors are closed. Environment and directory options follow `han.host:start-child`. The host takes care of reaping while the parent is alive. A worker can continue after its parent exits. A returned PID identifies a launch, never proof of completion or permission to signal it. Never retry an ambiguous handoff automatically.

If the pending wait cannot be handed off, retrieve `han.host:child-error-token` from the `:reaper` condition. Wait on that token and retry closing it. The program has already started.

[Process supervision](../../user/process.md)

On x86-64 Linux a failure to prepare the embedded launcher signals a child error with operation `:launcher` before the target runs. A missing executable or directory reports `:spawn`. This interface returns no exit status. [Runtime requirements](../../upgrade-0.5.md)

On ECL the first transfer of a pending wait starts one shared Lisp thread. It stays available until Lisp exits and sleeps while idle.

## Examples

Start a silent worker.

```lisp
(plusp (han.process:start-background-program '("/usr/bin/true")))
;; => t
```

Request an empty environment.

```lisp
(integerp (han.process:start-background-program '("/usr/bin/true")
                                                :directory "/" :environment-mode :replace))
;; => t
```
