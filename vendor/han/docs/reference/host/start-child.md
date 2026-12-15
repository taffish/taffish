# `han.host:start-child`

[简体中文](start-child.zh-CN.md)

*Function*

## Syntax

```text
(han.host:start-child command &key directory (environment-mode :inherit)
                      environment (input :null) (output :pipe)
                      (error-output :pipe) new-session) → child, pid
```

## Description

Launch COMMAND, a nonempty list of an absolute executable path and literal string arguments. No shell or path search is implied. DIRECTORY selects the child’s working directory. INPUT accepts `:null` and `:inherit`. Each output also accepts `:pipe`. Only the three designated standard descriptors pass through. NEW-SESSION requests a separate session.

Supply an alist of string pairs for `:merge` (override) or `:replace` (exact, even when empty). `:inherit` takes no overrides. Names must be unique, nonempty and free of equals signs. NUL is invalid in OS strings. Startup errors signal `child-process-error`. Keep one owner for the token. Drain captured output while the program runs, then use `close-child` for cleanup. PID is diagnostic only.

[Process supervision](../../user/process.md)

On x86-64 Linux, `:launcher` indicates a failure preparing the embedded launcher before target execution. A missing executable or directory reports `:spawn` with an OS error number. A program that starts and exits 127 has an exit status. [Runtime requirements](../../upgrade-0.5.md)

## Examples

Wait for a silent command.

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (han.host:child-status child :timeout 5)
    (han.host:close-child child)))
;; => :exited
```

Reject implicit path search.

```lisp
(han.host:start-child '("relative-program"))
;; signals han.host:child-process-error
```
