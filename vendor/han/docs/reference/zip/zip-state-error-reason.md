# `han.zip:zip-state-error-reason`

[简体中文](zip-state-error-reason.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:zip-state-error-reason condition) → keyword
```

## Description

Return `:closed` for access through a closed archive, or `:busy` for an attempt to close or start another payload read on the same handle during a read. After unwinding the outer read you can reuse an open handle.

## Examples

A closed archive cannot be verified.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:close-archive archive)
        (han.zip:verify-archive archive))
    (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
;; => :CLOSED
```

Detect a nested read from the callback.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:map-entry-chunks
         (lambda (chunk start end)
           (declare (ignore chunk start end))
           (han.zip:read-entry archive "note.txt"))
         archive "data/repeat.bin"))
    (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
;; => :BUSY
```

[`zip-state-error`](zip-state-error.md) · [`map-entry-chunks`](map-entry-chunks.md) · [`close-archive`](close-archive.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
