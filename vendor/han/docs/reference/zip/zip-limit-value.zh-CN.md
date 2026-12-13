# `han.zip:zip-limit-value`

[English](zip-limit-value.md)

*函数*

## 语法

```text
(han.zip:zip-limit-value condition) → integer
```

## 说明

返回触发超限的实际检查值。`:max-entries` 对应成员数，其他选项以字节为单位。`:max-total-size` 对应首次越过限制时的声明大小累计值，归档中后续成员可能使最终总量更大。

## 示例

从目录取得成员数量。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 1)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-value e))))
;; => 3
```

首个成员就使累计大小超过两个字节。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-total-size 2)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-value e))))
;; => 3
```

[`zip-limit-error`](zip-limit-error.zh-CN.md) · [`zip-limit-kind`](zip-limit-kind.zh-CN.md) · [`zip-limit-maximum`](zip-limit-maximum.zh-CN.md) · [`open-archive`](open-archive.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
