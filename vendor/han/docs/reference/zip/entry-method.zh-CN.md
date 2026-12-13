# `han.zip:entry-method`

[English](entry-method.md)

*函数*

## 语法

```text
(han.zip:entry-method entry) → method
```

## 说明

返回中央目录中的 ZIP 压缩方法编号。0 直接保存原始字节，8 使用 raw DEFLATE。打开归档时会拒绝其他未支持的方法。

## 示例

按目录顺序列出方法编号。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (mapcar #'han.zip:entry-method (han.zip:list-entries archive))))
;; => (0 8 0)
```

只选出需要 DEFLATE 解码的成员名。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (loop for entry in (han.zip:list-entries archive)
          when (= 8 (han.zip:entry-method entry))
            collect (han.zip:entry-name entry))))
;; => ("data/repeat.bin")
```

[`entry-name`](entry-name.zh-CN.md) · [`entry-compressed-size`](entry-compressed-size.zh-CN.md) · [`unsupported-zip-feature`](unsupported-zip-feature.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
