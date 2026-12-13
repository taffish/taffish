# `han.zip:zip-limit-maximum`

[English](zip-limit-maximum.md)

*函数*

## 语法

```text
(han.zip:zip-limit-maximum condition) → integer
```

## 说明

返回触发超限时生效的上限。`:max-entries` 以成员数计，其他限制以字节计。读取器接受恰好等于上限的值。

## 示例

查看归档总字节数上限。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-archive-size 300)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-maximum e))))
;; => 300
```

这项设置只允许打开没有成员的归档。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 0)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-maximum e))))
;; => 0
```

[`zip-limit-error`](zip-limit-error.zh-CN.md) · [`zip-limit-kind`](zip-limit-kind.zh-CN.md) · [`zip-limit-value`](zip-limit-value.zh-CN.md) · [`open-archive`](open-archive.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
