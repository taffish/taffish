# `han.deflate:deflate-limit-error`

[简体中文](deflate-limit-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.deflate:deflate-limit-error  <:  han.deflate:deflate-error
```

## Description

Signals that decoding would exceed `max-output-size` or that `expected-output-size` itself exceeds that budget. The limit counts uncompressed bytes. Raising it permits more output, so choose a bound appropriate for the destination.

## Examples

A block that yields three bytes exceeds a two-byte limit.

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "4b4c4a0600")
                             :max-output-size 2)
;; signals han.deflate:deflate-limit-error
```

Handle an over-budget declaration separately from other decoding errors.

```lisp
(handler-case
    (han.deflate:inflate-octets (han.digest:hex-to-octets "4b4c4a0600")
                                :expected-output-size 3 :max-output-size 2)
  (han.deflate:deflate-limit-error () :over-budget)
  (han.deflate:deflate-error () :invalid-data))
;; => :OVER-BUDGET
```

[`deflate-error`](deflate-error.md) · [`inflate-octets`](inflate-octets.md) · [`map-inflated-chunks`](map-inflated-chunks.md) · [Source](../../../deflate/package.lisp) · [Index](../README.md)
