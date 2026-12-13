# `han.zip:zip-state-error`

[English](zip-state-error.md)

*条件类型*

## 语法

```text
han.zip:zip-state-error  <:  han.zip:zip-error
```

## 说明

操作需要一个仍然打开的归档，或与正在进行的读取冲突。用 `zip-state-error-reason` 区分 `:closed` 与 `:busy`。成功关闭后可以重复关闭。逐块回调可以查询打开的归档的元数据。

## 示例

列出成员时句柄必须仍然打开。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:close-archive archive)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-state-error
```

回调尚未结束时关闭同一句柄会报错。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:map-entry-chunks
     (lambda (chunk start end)
       (declare (ignore chunk start end))
       (han.zip:close-archive archive))
     archive "note.txt")))
;; signals han.zip:zip-state-error
```

[`zip-state-error-reason`](zip-state-error-reason.zh-CN.md) · [`close-archive`](close-archive.zh-CN.md) · [`map-entry-chunks`](map-entry-chunks.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
