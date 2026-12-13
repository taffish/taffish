# `han.zip:zip-format-error`

[简体中文](zip-format-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-format-error  <:  han.zip:zip-error
```

## Description

Signals that the archive structure or names are invalid. Examples include missing or inconsistent headers, unsafe paths, duplicate names and overlapping member regions. These checks take place when the archive is opened.

The local and central DOS timestamps must agree. The required extraction version must be at least 1.0 for STORE and 2.0 for DEFLATE.

## Examples

Reject a name that contains a parent-directory component.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/unsafe-name.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-format-error
```

An empty file lacks an end record. A valid ZIP with no entries still contains that record.

```lisp
(uiop:with-temporary-file (:pathname path)
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:verify-archive archive))
    (han.zip:zip-format-error () :missing-record)))
;; => :MISSING-RECORD
```

[`open-archive`](open-archive.md) · [`zip-error`](zip-error.md) · [`unsupported-zip-feature`](unsupported-zip-feature.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
