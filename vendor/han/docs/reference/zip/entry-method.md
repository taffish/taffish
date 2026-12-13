# `han.zip:entry-method`

[简体中文](entry-method.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-method entry) → method
```

## Description

Return the numeric ZIP compression method in the directory. Method 0 stores the bytes directly and method 8 uses raw DEFLATE. An unsupported method is rejected when the archive is opened.

## Examples

Inspect the method numbers in directory order.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (mapcar #'han.zip:entry-method (han.zip:list-entries archive))))
;; => (0 8 0)
```

Select only the names that require DEFLATE decoding.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          when (= 8 (han.zip:entry-method entry))
            collect (han.zip:entry-name entry))))
;; => ("data/repeat.bin")
```

[`entry-name`](entry-name.md) · [`entry-compressed-size`](entry-compressed-size.md) · [`unsupported-zip-feature`](unsupported-zip-feature.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)
