# `han.zip:zip-limit-kind`

[English](zip-limit-kind.md)

*函数*

## 语法

```text
(han.zip:zip-limit-kind condition) → keyword
```

## 说明

返回使 `open-archive` 停止的选项名，取值为 `:max-archive-size`、`:max-directory-size`、`:max-entries`、`:max-entry-size` 或 `:max-total-size`。可能超出多项限制时，读取器报告最先检测到的一项。

## 示例

识别成员数量限制。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 2)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-kind e))))
;; => :MAX-ENTRIES
```

识别单个成员的解码大小限制。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 29)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-kind e))))
;; => :MAX-ENTRY-SIZE
```

[`zip-limit-error`](zip-limit-error.zh-CN.md) · [`zip-limit-value`](zip-limit-value.zh-CN.md) · [`zip-limit-maximum`](zip-limit-maximum.zh-CN.md) · [`open-archive`](open-archive.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
