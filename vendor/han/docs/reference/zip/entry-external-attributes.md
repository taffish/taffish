# `han.zip:entry-external-attributes`

[简体中文](entry-external-attributes.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-external-attributes entry) → attributes
```

## Description

Return the external file attributes from the central directory as an unsigned 32-bit integer. This field is stored in the entry and remains available after the archive is closed. Its meaning depends on the ZIP producer. For a Unix mode in the upper 16 bits, bits 28 through 31 hold the file type. A value of 8 denotes a regular file. Zero in those four bits leaves the type unspecified.

## Examples

Inspect the raw attribute word of a stored entry.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-external-attributes
     (han.zip:find-entry archive "note.txt"))))
;; => #x81A40000
```

Keep the entry after closing the archive, then read the Unix file type and permission bits used by this example.

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
       (entry (han.zip:with-open-archive (archive path)
                (han.zip:find-entry archive "data/repeat.bin")))
       (attributes (han.zip:entry-external-attributes entry)))
  (list (ldb (byte 4 28) attributes)
        (ldb (byte 9 16) attributes)))
;; => (8 #o644)
```

[`find-entry`](find-entry.md) · [`entry-method`](entry-method.md) · [`entry-name`](entry-name.md) · [`unsupported-zip-feature`](unsupported-zip-feature.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)
