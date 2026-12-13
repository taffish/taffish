# `han.host:monotonic-time`

[简体中文](monotonic-time.zh-CN.md)

*Function*

## Syntax

```text
(han.host:monotonic-time) → seconds
```

## Description

Return rational seconds on the current host’s monotonic clock. Subtract two readings on the same host to measure elapsed time. Do not persist an absolute reading. Convert a floating-point duration to a rational before adding it to a large reading.

[Process supervision](../../user/process.md)

## Examples

Measure elapsed time.

```lisp
(let ((start (han.host:monotonic-time)))
  (>= (- (han.host:monotonic-time) start) 0))
;; => t
```

Form a precise deadline.

```lisp
(let ((start (han.host:monotonic-time)))
  (- (+ start 1/20) start))
;; => 1/20
```
