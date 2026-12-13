# `han.zip:close-archive`

[English](close-archive.md)

*函数*

## 语法

```text
(han.zip:close-archive archive) → t
```

## 说明

关闭 `archive` 持有的输入文件。允许重复关闭，每次都返回 `t`。从已关闭的归档中读取成员，或在逐块读取的回调中关闭同一句柄，都会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。若只在一个表达式中使用归档，可以用 `with-open-archive` 管理它。

## 示例

连续关闭两次。

```lisp
(let ((archive (han.zip:open-archive (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip"))))
  (list (han.zip:close-archive archive)
        (han.zip:close-archive archive)))
;; => (T T)
```

归档关闭后，即使成员存在也无法读取。

```lisp
(let ((archive (han.zip:open-archive (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))))
  (han.zip:close-archive archive)
  (han.zip:read-entry archive "note.txt"))
;; signals han.zip:zip-error
```

[`open-archive`](open-archive.zh-CN.md) · [`with-open-archive`](with-open-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
