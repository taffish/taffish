# `han.digest:help`

[简体中文](help.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:help &optional (stream *standard-output*)) → text
```

## Description

Return the built-in guide to SHA-256 and CRC-32. By default, the function also writes the text to standard output. Pass `nil` to retrieve it silently or supply a character output stream.

## Examples

Check for a particular operation without printing the guide.

```lisp
(let ((text (han.digest:help nil)))
  (not (null (search "sha256-file" text :test #'char-equal))))
;; => T
```

Capture the guide and compare it with the returned text.

```lisp
(let* ((out (make-string-output-stream))
       (text (han.digest:help out)))
  (string= text (get-output-stream-string out)))
;; => T
```

[`version`](version.md) · [`sha256-file`](sha256-file.md) · [Source](../../../digest/package.lisp) · [Index](../README.md)
