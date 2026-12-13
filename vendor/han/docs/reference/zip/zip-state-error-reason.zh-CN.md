# `han.zip:zip-state-error-reason`

[English](zip-state-error-reason.md)

*函数*

## 语法

```text
(han.zip:zip-state-error-reason condition) → keyword
```

## 说明

访问已关闭的归档时返回 `:closed`。读取过程中试图关闭同一句柄或再次从中读取内容时返回 `:busy`。外层读取退出后仍可以复用尚未关闭的句柄。

## 示例

已关闭的归档无法校验。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:close-archive archive)
        (han.zip:verify-archive archive))
    (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
;; => :CLOSED
```

检查逐块回调中的嵌套读取。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path)
        (han.zip:map-entry-chunks
         (lambda (chunk start end)
           (declare (ignore chunk start end))
           (han.zip:read-entry archive "note.txt"))
         archive "data/repeat.bin"))
    (han.zip:zip-state-error (e) (han.zip:zip-state-error-reason e))))
;; => :BUSY
```

[`zip-state-error`](zip-state-error.zh-CN.md) · [`map-entry-chunks`](map-entry-chunks.zh-CN.md) · [`close-archive`](close-archive.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
