# `han.deflate:version`

[简体中文](version.zh-CN.md)

*Function*

## Syntax

```text
(han.deflate:version &optional (stream *standard-output*)) → version-string
```

## Description

Return the package version as a string. The default stream receives a line with the package name and version. Pass `nil` to suppress the banner.

## Examples

Check that this package and the host layer report the same version.

```lisp
(string= (han.deflate:version nil) (han.host:version nil))
;; => T
```

Capture the banner for a diagnostic report.

```lisp
(let ((banner (with-output-to-string (out)
                (han.deflate:version out))))
  (string= banner (format nil "han.deflate v~A~%" (han.deflate:version nil))))
;; => T
```

[`help`](help.md) · [Source](../../../deflate/package.lisp) · [Index](../README.md)
