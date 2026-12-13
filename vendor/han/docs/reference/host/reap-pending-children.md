# `han.host:reap-pending-children`

[简体中文](reap-pending-children.zh-CN.md)

*Function*

## Syntax

```text
(han.host:reap-pending-children) → pending-count
```

## Description

Poll each deferred wait once without waiting for a child to exit. Return the number still pending, including waits whose status could not be checked. This counts only fallback waits held by Han. It excludes live tokens held by callers and normal background waiters. LispWorks manages its own wait records and returns zero.

`start-child` also runs a sweep before launching a program. In a long-lived application with no further launches, call this function periodically after a nonlocal exit from supervision. A sweep never sends a signal.

## Examples

Check the count.

```lisp
(not (null (typep (han.host:reap-pending-children) '(integer 0))))
;; => t
```

Closing an already exited child requires no deferred wait.

```lisp
(let ((p (han.host:start-child '("/usr/bin/true") :output :null :error-output :null)))
  (unwind-protect (han.host:child-status p :timeout 5)
    (han.host:close-child p :defer-on-error t)))
(zerop (han.host:reap-pending-children))
;; => t
```
