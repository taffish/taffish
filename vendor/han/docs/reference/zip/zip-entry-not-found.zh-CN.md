# `han.zip:zip-entry-not-found`

[English](zip-entry-not-found.md)

*条件类型*

## 语法

```text
han.zip:zip-entry-not-found  <:  han.zip:zip-error
```

## 说明

打开的归档中找不到指定成员。`read-entry` 与 `map-entry-chunks` 要求名称精确匹配。可选查询 `find-entry` 查不到时返回 `nil`。读取一个确实存在的空成员会成功，字节数为零。

## 示例

成员名区分大小写。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "Note.txt")))
;; signals han.zip:zip-entry-not-found
```

单独处理成员缺失，保留其他 ZIP 错误。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (handler-case
        (han.zip:map-entry-chunks (constantly nil) archive "absent.bin")
      (han.zip:zip-entry-not-found () :missing))))
;; => :MISSING
```

[`find-entry`](find-entry.zh-CN.md) · [`read-entry`](read-entry.zh-CN.md) · [`map-entry-chunks`](map-entry-chunks.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
