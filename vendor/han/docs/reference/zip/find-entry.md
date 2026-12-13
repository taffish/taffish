# `han.zip:find-entry`

[简体中文](find-entry.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:find-entry archive name) → entry-or-nil
```

## Description

Look up an exact, case-sensitive member name in the open archive. Supply a string with forward slashes for nested names. A missing member returns `nil`. No payload is decoded. A non-string name signals `type-error`. Calling this on a closed archive signals [`zip-state-error`](zip-state-error.md).

## Examples

Inspect the size of a nested entry.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin"))))
;; => 30
```

Changing the case changes the lookup key.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (list (not (null (han.zip:find-entry archive "note.txt")))
          (han.zip:find-entry archive "Note.txt"))))
;; => (T NIL)
```

An empty file still has an entry object.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "空.txt"))))
;; => 0
```

[`list-entries`](list-entries.md) · [`entry-name`](entry-name.md) · [`read-entry`](read-entry.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)
