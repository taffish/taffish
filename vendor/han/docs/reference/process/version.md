# `han.process:version`

[简体中文](version.zh-CN.md)

*Function*

## Syntax

```text
(han.process:version &optional (stream *standard-output*)) → string
```

## Description

Return the library version and print the package and version to STREAM unless it is `nil`.

[Process supervision](../../user/process.md)

## Examples

Read the version silently.

```lisp
(han.process:version nil)
;; => "0.5.0"
```

Check the printed name.

```lisp
(search "han.process" (with-output-to-string (s) (han.process:version s)))
;; => 0
```
