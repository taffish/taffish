# `han.host:child-error-token`

[简体中文](child-error-token.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:child-error-token condition) → child or nil
```

## Description

If transfer of a pending wait fails, the `:reaper` condition carries the still-owned child. Save it, finish waiting and retry `close-child`. Its local pipes have already been closed. Do not start a second copy. Other errors normally carry `nil`. The handoff example models a failure without exhausting OS resources.

[Process supervision](../../user/process.md)

A status check that fails inside `close-child` may also carry the token. With `:defer-on-error t` the host takes responsibility instead.

## Examples

Check validation errors.

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (e) (han.host:child-error-token e)))
;; => nil
```

Recover a waiting token.

```lisp
(let ((p (han.host:start-child '("/usr/bin/true") :output :null :error-output :null)))
  (unwind-protect
       (let ((c (make-condition 'han.host:child-process-error :operation :reaper :token p)))
         (han.host:child-status (han.host:child-error-token c) :timeout 5))
    (han.host:close-child p)))
;; => :exited
```
