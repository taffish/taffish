# `han.host:atomic-replacement-error`

[简体中文](atomic-replacement-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:atomic-replacement-error → condition type
```

## Description

A `file-error` subtype for invalid native filename strings, inspection failures, rejected file identities and failed renames. `file-error-pathname` identifies the relevant input string. Inspect the [reason](atomic-replacement-error-reason.md) instead of parsing the report. Non-string arguments still signal `type-error`.

## Examples

Reject an empty source before inspecting the target.

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (han.host:atomic-replacement-error (e)
    (han.host:atomic-replacement-error-reason e)))
;; => :INVALID-PATH
```

Inspect the input in a file error handler.

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (file-error (e) (list (typep e 'han.host:atomic-replacement-error)
                        (file-error-pathname e))))
;; => (T "")
```

[`han.host:atomic-replace-file`](atomic-replace-file.md) · [`han.host:atomic-replacement-error-reason`](atomic-replacement-error-reason.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
