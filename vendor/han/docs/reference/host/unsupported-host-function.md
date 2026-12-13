# `han.host:unsupported-host-function`

[简体中文](unsupported-host-function.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:unsupported-host-function → condition type
```

## Description

Every backend defines this `error` subtype, so shared code can name it in a handler. The fallback backend signals it for unsupported primitives such as `argv`. The class being present does not indicate whether a particular operation is supported.

## Examples

Check the condition hierarchy.

```lisp
(nth-value 0 (subtypep 'han.host:unsupported-host-function 'error))
;; => T
```

Use empty arguments when the host has no argv primitive.

```lisp
(listp (handler-case (han.host:argv)
         (han.host:unsupported-host-function () nil)))
;; => T
```

[`han.host:*supported-implementations*`](var-supported-implementations.md) · [`han.host:argv`](argv.md) · [parameters.lisp](../../../host/parameters.lisp) · [unsupported.lisp](../../../host/unsupported.lisp) · [Index](../README.md)
