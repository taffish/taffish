# `han.host:terminate-child`

[简体中文](terminate-child.zh-CN.md)

*Function*

## Syntax

```text
(han.host:terminate-child child &key force) → requested-p
```

## Description

Ask a running direct child to stop with TERM, or KILL when FORCE is true. Returns false for an already observed final state. A request may race with exit. Check `child-status` to learn what happened. This operation cannot take an integer PID or an old `host-process`. Descendants are outside its scope.

[Process supervision](../../user/process.md)

## Examples

Request termination and collect the child.

```lisp
(let ((child (han.host:start-child '("/bin/sleep" "10"))))
  (unwind-protect
      (progn (han.host:terminate-child child) (han.host:child-status child :timeout 5))
    (han.host:close-child child)))
;; => :signaled
```

Do nothing after exit.

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (han.host:terminate-child child :force t))
    (han.host:close-child child)))
;; => nil
```
