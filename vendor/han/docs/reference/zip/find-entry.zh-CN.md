# `han.zip:find-entry`

[English](find-entry.md)

*函数*

## 语法

```text
(han.zip:find-entry archive name) → entry-or-nil
```

## 说明

在已打开的归档中按字符串精确查找成员。名称区分大小写，使用正斜杠分隔各段。找不到时返回 `nil`。查询不解码成员内容。传入非字符串名称会触发 `type-error`。在关闭的归档上调用此函数会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。

## 示例

查询子目录中一个成员的大小。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin"))))
;; => 30
```

改变大小写后，查询使用了另一个名称。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (list (not (null (han.zip:find-entry archive "note.txt")))
          (han.zip:find-entry archive "Note.txt"))))
;; => (T NIL)
```

空文件也有对应的成员对象。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "空.txt"))))
;; => 0
```

[`list-entries`](list-entries.zh-CN.md) · [`entry-name`](entry-name.zh-CN.md) · [`read-entry`](read-entry.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
