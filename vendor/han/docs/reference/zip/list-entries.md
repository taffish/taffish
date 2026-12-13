# `han.zip:list-entries`

[简体中文](list-entries.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:list-entries archive) → entries
```

## Description

Return a fresh list of entry objects in central directory order. An empty archive gives `nil`. Listing reads no member contents. You can still inspect the returned entries after closing the archive. Use the entry accessors to inspect names, compression methods, lengths and CRCs. Calling this on a closed archive signals [`zip-state-error`](zip-state-error.md).

## Examples

Inspect the original order, including the UTF-8 name.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (mapcar #'han.zip:entry-name (han.zip:list-entries archive))))
;; => ("note.txt" "data/repeat.bin" "空.txt")
```

Select members by their declared size without decompressing them.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          when (> (han.zip:entry-size entry) 10)
            collect (han.zip:entry-name entry))))
;; => ("data/repeat.bin")
```

An empty archive has no entries.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; => NIL
```

[`find-entry`](find-entry.md) · [`entry-name`](entry-name.md) · [`entry-size`](entry-size.md) · [`entry-method`](entry-method.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)
