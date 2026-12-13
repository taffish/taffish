# `han.host:atomic-replacement-error-reason`

[简体中文](atomic-replacement-error-reason.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:atomic-replacement-error-reason condition) → keyword
```

## Description

Returns `:invalid-path` for an invalid filename, `:inspect` for a failed metadata lookup, `:not-regular` for a non-regular endpoint, `:same-file` for aliases, `:cross-device` for a rename across filesystems, or `:rename` for another rename failure. The diagnostic includes the OS error number when applicable.

## Examples

Recognize an alias without changing the file.

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((name (han.host:native-namestring file)))
    (handler-case (han.host:atomic-replace-file name name)
      (han.host:atomic-replacement-error (e)
        (han.host:atomic-replacement-error-reason e)))))
;; => :SAME-FILE
```

Recognize an invalid source name.

```lisp
(handler-case (han.host:atomic-replace-file "" "unused")
  (han.host:atomic-replacement-error (e)
    (han.host:atomic-replacement-error-reason e)))
;; => :INVALID-PATH
```

[`han.host:atomic-replace-file`](atomic-replace-file.md) · [`han.host:atomic-replacement-error`](atomic-replacement-error.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)
