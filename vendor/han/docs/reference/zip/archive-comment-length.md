# `han.zip:archive-comment-length`

[简体中文](archive-comment-length.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:archive-comment-length archive) → length
```

## Description

Return the byte count of the archive comment recorded at the end of the ZIP file. The result ranges from 0 through 65,535. Han does not decode the comment or count individual member comments. The handle must be open. A closed handle signals [`zip-state-error`](zip-state-error.md).

## Examples

Check whether the example archive meets a no-comment policy.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (zerop (han.zip:archive-comment-length archive))))
;; => T
```

This empty archive has a two-byte comment, `C3 A9`. The count is in bytes regardless of the text encoding.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence
   (han.digest:hex-to-octets "504b0506000000000000000000000000000000000200c3a9") out)
  :close-stream
  (han.zip:with-open-archive (archive path)
    (han.zip:archive-comment-length archive)))
;; => 2
```

Querying a closed handle signals an error.

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip"))
       (archive (han.zip:open-archive path)))
  (han.zip:close-archive archive)
  (han.zip:archive-comment-length archive))
;; signals han.zip:zip-error
```

[`open-archive`](open-archive.md) · [`close-archive`](close-archive.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)
