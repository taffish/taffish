# `han.zip:map-entry-chunks`

[简体中文](map-entry-chunks.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:map-entry-chunks function archive name) → byte-count
```

## Description

Read the named entry in order. Each callback receives a borrowed octet vector, a start index and an exclusive end index. Consume that range during the call or make a copy. Do not change or keep the buffer. The return value counts decoded bytes.

Pass a function designator as the callback, either a function or a symbol naming a function. Han resolves it before reading member data, even for an empty member. An empty member delivers zero bytes and never calls the function.

The final length and CRC checks can fail after the callback has run. Commit results only on normal return. Starting another read or closing the same archive inside the callback signals [`zip-state-error`](zip-state-error.md). A missing member signals [`zip-entry-not-found`](zip-entry-not-found.md) and corrupted data signals `zip-integrity-error`.

Han ignores the callback’s return values. Errors raised by the callback propagate unchanged. If you catch one inside the open archive’s scope, you can read another member using the same handle.

## Examples

Hash the decoded bytes incrementally and finalize only after the entry passes verification.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((ctx (han.digest:make-sha256-context)))
      (han.zip:map-entry-chunks
       (lambda (buffer start end)
         (han.digest:sha256-update ctx buffer :start start :end end))
       archive "note.txt")
      (string= (han.digest:sha256-finalize ctx) (han.digest:sha256-string "Han")))))
;; => T
```

Count the occurrences of one byte across chunk boundaries.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let* ((hits 0)
           (size (han.zip:map-entry-chunks
                  (lambda (buffer start end)
                    (incf hits (count 97 buffer :start start :end end)))
                  archive "data/repeat.bin")))
      (list size hits))))
;; => (30 10)
```

An empty member has no chunks to deliver.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
      (calls 0))
  (han.zip:with-open-archive (archive path)
    (let ((size (han.zip:map-entry-chunks
                 (lambda (buffer start end)
                   (declare (ignore buffer start end))
                   (incf calls))
                 archive "空.txt")))
      (list size calls))))
;; => (0 0)
```

[`read-entry`](read-entry.md) · [`verify-archive`](verify-archive.md) · [`han.digest:sha256-update`](../digest/sha256-update.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)
