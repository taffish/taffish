# `han.zip:entry-size`

[English](entry-size.md)

*函数*

## 语法

```text
(han.zip:entry-size entry) → byte-count
```

## 说明

返回目录声明的解码后字节数。读取成员时会核对实际长度与声明值是否相符。空成员的长度为零。

## 示例

读取成员前查看解码后的长度。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-size (han.zip:find-entry archive "data/repeat.bin"))))
;; => 30
```

仅使用目录记录计算声明的总长度。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (reduce #'+ (han.zip:list-entries archive)
            :key #'han.zip:entry-size :initial-value 0)))
;; => 33
```

[`entry-compressed-size`](entry-compressed-size.zh-CN.md) · [`read-entry`](read-entry.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
