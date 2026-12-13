# `han.zip:archive-comment-length`

[English](archive-comment-length.md)

*函数*

## 语法

```text
(han.zip:archive-comment-length archive) → length
```

## 说明

返回 ZIP 目录结束记录中声明的整包注释字节数，范围为 0 到 65,535。Han 不解码注释内容，单个成员的注释也不计入此值。句柄必须处于打开状态，关闭后调用会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。

## 示例

检查示例归档是否满足不允许整包注释的约定。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (zerop (han.zip:archive-comment-length archive))))
;; => T
```

这个空归档带有两个注释字节 `C3 A9`。返回值按字节计算，与文本编码无关。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence
   (han.digest:hex-to-octets "504b0506000000000000000000000000000000000200c3a9") out)
  :close-stream
  (han.zip:with-open-archive (archive path)
    (han.zip:archive-comment-length archive)))
;; => 2
```

在关闭句柄后查询会报错。

```lisp
(let* ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip"))
       (archive (han.zip:open-archive path)))
  (han.zip:close-archive archive)
  (han.zip:archive-comment-length archive))
;; signals han.zip:zip-error
```

[`open-archive`](open-archive.zh-CN.md) · [`close-archive`](close-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
