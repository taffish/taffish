# `han.zip:zip-entry-not-found`

[简体中文](zip-entry-not-found.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-entry-not-found  <:  han.zip:zip-error
```

## Description

A requested member is absent from an open archive. `read-entry` and `map-entry-chunks` require an exact name. `find-entry` returns `nil` for an optional lookup. An existing empty entry is a successful read with zero bytes.

## Examples

Member names are case-sensitive.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "Note.txt")))
;; signals han.zip:zip-entry-not-found
```

Handle an absent member separately from other ZIP errors.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (handler-case
        (han.zip:map-entry-chunks (constantly nil) archive "absent.bin")
      (han.zip:zip-entry-not-found () :missing))))
;; => :MISSING
```

[`find-entry`](find-entry.md) · [`read-entry`](read-entry.md) · [`map-entry-chunks`](map-entry-chunks.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
