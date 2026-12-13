# `han.zip:zip-state-error`

[简体中文](zip-state-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-state-error  <:  han.zip:zip-error
```

## Description

An operation requires an open archive or conflicts with a read already in progress. Use `zip-state-error-reason` to distinguish `:closed` from `:busy`. Repeated closes after a successful close remain valid. A callback may inspect metadata on an open archive.

## Examples

Listing entries requires an open handle.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:close-archive archive)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-state-error
```

Closing a handle while its callback is running signals an error.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:map-entry-chunks
     (lambda (chunk start end)
       (declare (ignore chunk start end))
       (han.zip:close-archive archive))
     archive "note.txt")))
;; signals han.zip:zip-state-error
```

[`zip-state-error-reason`](zip-state-error-reason.md) · [`close-archive`](close-archive.md) · [`map-entry-chunks`](map-entry-chunks.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
