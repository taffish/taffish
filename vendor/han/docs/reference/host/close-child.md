# `han.host:close-child`

[简体中文](close-child.zh-CN.md)

*Function*

## Syntax

```text
(han.host:close-child child &key (defer-on-error nil)) → nil
```

## Description

Close local pipes and hand any pending wait to the host. No signal is sent. A writer may still notice loss of its reader. Call this in `unwind-protect`. Repeated closes are harmless. Other operations on a closed token signal `child-process-error`.

If the pending wait cannot be handed off, retrieve `han.host:child-error-token` from the `:reaper` condition. Wait on that token and retry closing it. The program has already started.

[Process supervision](../../user/process.md)

The default leaves a failed wait with the caller. During nonlocal exit, `:defer-on-error t` lets the host retain the wait if status collection or transfer fails. The token is then closed. Call [`reap-pending-children`](reap-pending-children.md) periodically if no more children will start.

On ECL the first transfer of a pending wait starts one shared Lisp thread. It stays available until Lisp exits and sleeps while idle.

## Examples

Release a silent child.

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (han.host:close-child child))
    (han.host:close-child child)))
;; => nil
```

Reject access after closing.

```lisp
(let ((p (han.host:start-child '("/usr/bin/true"))))
  (han.host:child-status p :timeout 5)
  (han.host:close-child p)
  (han.host:child-status p))
;; signals han.host:child-process-error
```
