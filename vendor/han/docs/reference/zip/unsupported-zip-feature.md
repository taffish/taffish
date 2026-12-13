# `han.zip:unsupported-zip-feature`

[简体中文](unsupported-zip-feature.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:unsupported-zip-feature  <:  han.zip:zip-error
```

## Description

Signals that the archive requests a feature outside the supported subset. Examples include ZIP64, multiple disks, encryption, data descriptors, compression methods other than STORE and DEFLATE, and non-ASCII names without a UTF-8 flag. Opening the archive fails even if the caller intended to read a different entry.

## Examples

Reject a directory record with compression method 99.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/unsupported.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; signals han.zip:unsupported-zip-feature
```

Distinguish an unsupported archive from an invalid structure when reporting the result.

```lisp
(loop for file in '("zip/fixtures/unsupported.zip" "zip/fixtures/unsafe-name.zip")
      for path = (asdf:system-relative-pathname "han" file)
      collect (handler-case
                  (han.zip:with-open-archive (archive path)
                    (han.zip:verify-archive archive))
                (han.zip:unsupported-zip-feature () :unsupported)
                (han.zip:zip-format-error () :invalid)))
;; => (:UNSUPPORTED :INVALID)
```

[`open-archive`](open-archive.md) · [`zip-format-error`](zip-format-error.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)
