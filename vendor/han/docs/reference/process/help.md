# `han.process:help`

[简体中文](help.zh-CN.md)

*Function*

## Syntax

```text
(han.process:help &optional (stream *standard-output*)) → string
```

## Description

Return short usage notes and write them to STREAM unless it is `nil`.

[Process supervision](../../user/process.md)

## Examples

Read the help text.

```lisp
(stringp (han.process:help nil))
;; => t
```

Capture help on a stream.

```lisp
(equal (han.process:help nil) (with-output-to-string (s) (han.process:help s)))
;; => t
```
