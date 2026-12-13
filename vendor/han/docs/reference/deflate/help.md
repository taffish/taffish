# `han.deflate:help`

[简体中文](help.zh-CN.md)

*Function*

## Syntax

```text
(han.deflate:help &optional (stream *standard-output*)) → text
```

## Description

Return the built-in guide to raw DEFLATE decoding. By default, the function also writes the text to standard output. Pass `nil` to retrieve it silently or supply a character output stream.

## Examples

Check for a particular operation without printing the guide.

```lisp
(let ((text (han.deflate:help nil)))
  (not (null (search "inflate-octets" text :test #'char-equal))))
;; => T
```

Capture the guide and compare it with the returned text.

```lisp
(let* ((out (make-string-output-stream))
       (text (han.deflate:help out)))
  (string= text (get-output-stream-string out)))
;; => T
```

[`version`](version.md) · [`inflate-octets`](inflate-octets.md) · [Source](../../../deflate/package.lisp) · [Index](../README.md)
