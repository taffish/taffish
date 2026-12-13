# `han.host:read-child-events`

[简体中文](read-child-events.zh-CN.md)

*Function*

## Syntax

```text
(han.host:read-child-events child &key (timeout 0)) → stdout-event, stderr-event
```

## Description

Observe both pipes together. Each value is an octet vector, `:eof` once at end of that pipe, or `nil` when no event occurred. One call reads at most 32 KiB per pipe. Use a nonnegative wait in seconds. Zero polls. Track both end events independently and check child status separately. A closed token signals `child-process-error`.

[Process supervision](../../user/process.md)

A positive finite interval rounds up to whole milliseconds, capped at 2,147,483,647 ms per call. Check the remaining deadline after each call.

## Examples

Collect a short block after a small command has exited.

```lisp
(let ((child (han.host:start-child '("/usr/bin/printf" "AB"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (coerce (han.host:read-child-events child :timeout 2) 'list))
    (han.host:close-child child)))
;; => (65 66)
```

Observe both pipe ends.

```lisp
(let ((child (han.host:start-child '("/usr/bin/true"))))
  (unwind-protect
      (progn (han.host:child-status child :timeout 5) (multiple-value-list (han.host:read-child-events child :timeout 2)))
    (han.host:close-child child)))
;; => (:eof :eof)
```
