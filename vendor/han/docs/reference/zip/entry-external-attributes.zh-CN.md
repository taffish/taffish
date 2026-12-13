# `han.zip:entry-external-attributes`

[English](entry-external-attributes.md)

*函数*

## 语法

```text
(han.zip:entry-external-attributes entry) → attributes
```

## 说明

返回中央目录记录的外部文件属性，结果是 32 位无符号整数。此字段保存在成员对象中，关闭归档后仍可读取。属性的含义取决于创建 ZIP 的程序。若高 16 位记录 Unix 模式，第 28 到 31 位表示文件类型。值 8 表示普通文件，这四位全为零表示未明确指定类型。

## 示例

查看原样存储成员的完整属性值。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-external-attributes
     (han.zip:find-entry archive "note.txt"))))
;; => #x81A40000
```

保留成员对象，关闭归档后再读取示例中的 Unix 文件类型和权限位。

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))
       (entry (han.zip:with-open-archive (archive path)
                (han.zip:find-entry archive "data/repeat.bin")))
       (attributes (han.zip:entry-external-attributes entry)))
  (list (ldb (byte 4 28) attributes)
        (ldb (byte 9 16) attributes)))
;; => (8 #o644)
```

[`find-entry`](find-entry.zh-CN.md) · [`entry-method`](entry-method.zh-CN.md) · [`entry-name`](entry-name.zh-CN.md) · [`unsupported-zip-feature`](unsupported-zip-feature.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
