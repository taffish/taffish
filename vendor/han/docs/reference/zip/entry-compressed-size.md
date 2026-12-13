# `han.zip:entry-compressed-size`

[简体中文](entry-compressed-size.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-compressed-size entry) → byte-count
```

## Description

Return the number of bytes occupied by the compressed payload, excluding headers and directory records. For a STORE member this equals `entry-size`. DEFLATE sizes include the entire raw compressed stream.

## Examples

Compare the on-disk payload with its decoded length.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((entry (han.zip:find-entry archive "data/repeat.bin")))
      (list (han.zip:entry-compressed-size entry)
            (han.zip:entry-size entry)))))
;; => (7 30)
```

Sum only the payload lengths, excluding the directory and headers.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          sum (han.zip:entry-compressed-size entry))))
;; => 10
```

[`entry-size`](entry-size.md) · [`entry-method`](entry-method.md) · [`list-entries`](list-entries.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)
