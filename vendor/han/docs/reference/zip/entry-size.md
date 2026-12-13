# `han.zip:entry-size`

[简体中文](entry-size.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-size entry) → byte-count
```

## Description

Return the declared number of bytes after decoding. Reading the member checks that the actual length matches this value. An empty member has size zero.

## Examples

Inspect the decoded length before reading the member.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin"))))
;; => 30
```

Sum all declared sizes using only the directory.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (reduce #'+ (han.zip:list-entries archive)
            :key #'han.zip:entry-size :initial-value 0)))
;; => 33
```

[`entry-compressed-size`](entry-compressed-size.md) · [`read-entry`](read-entry.md) · [`verify-archive`](verify-archive.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)
