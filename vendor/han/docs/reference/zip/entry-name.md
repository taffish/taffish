# `han.zip:entry-name`

[简体中文](entry-name.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-name entry) → string
```

## Description

Return a copy of the exact member name, including any path components separated by `/`. Unmarked names use ASCII. A name marked as UTF-8 must decode strictly. Han does not change case or normalize Unicode.

## Examples

Inspect the full name of the second directory record.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-name (second (han.zip:list-entries archive)))))
;; => "data/repeat.bin"
```

Use the name obtained from the directory to read the corresponding empty file.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let* ((entry (third (han.zip:list-entries archive)))
           (name (han.zip:entry-name entry)))
      (list name (length (han.zip:read-entry archive name))))))
;; => ("空.txt" 0)
```

[`find-entry`](find-entry.md) · [`list-entries`](list-entries.md) · [`read-entry`](read-entry.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)
