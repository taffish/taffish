# `han.zip:help`

[简体中文](help.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:help &optional (stream *standard-output*)) → text
```

## Description

Return the built-in guide to reading and checking ZIP archives. By default, the function also writes the text to standard output. Pass `nil` to retrieve it silently or supply a character output stream.

## Examples

Check for a particular operation without printing the guide.

```lisp
(let ((text (han.zip:help nil)))
  (not (null (search "read-entry" text :test #'char-equal))))
;; => T
```

Capture the guide and compare it with the returned text.

```lisp
(let* ((out (make-string-output-stream))
       (text (han.zip:help out)))
  (string= text (get-output-stream-string out)))
;; => T
```

[`version`](version.md) · [`read-entry`](read-entry.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
