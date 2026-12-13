# `han.zip:list-entries`

[English](list-entries.md)

*函数*

## 语法

```text
(han.zip:list-entries archive) → entries
```

## 说明

返回按中央目录顺序排列的成员对象列表。修改返回列表的结构不会更改内部目录。空归档返回 `nil`。列举成员不会读取各自的内容。归档关闭后，仍可查看已返回的成员对象。通过成员访问函数可查看名称、压缩方法、长度和 CRC。在关闭的归档上调用此函数会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。

## 示例

按原有顺序查看名称，包括 UTF-8 文件名。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (mapcar #'han.zip:entry-name (han.zip:list-entries archive))))
;; => ("note.txt" "data/repeat.bin" "空.txt")
```

按声明的大小筛选成员，无须解压。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          when (> (han.zip:entry-size entry) 10)
            collect (han.zip:entry-name entry))))
;; => ("data/repeat.bin")
```

空归档没有任何成员。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:list-entries archive)))
;; => NIL
```

[`find-entry`](find-entry.zh-CN.md) · [`entry-name`](entry-name.zh-CN.md) · [`entry-size`](entry-size.zh-CN.md) · [`entry-method`](entry-method.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
