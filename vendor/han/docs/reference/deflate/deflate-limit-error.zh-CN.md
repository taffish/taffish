# `han.deflate:deflate-limit-error`

[English](deflate-limit-error.md)

*条件类型*

## 语法

```text
han.deflate:deflate-limit-error  <:  han.deflate:deflate-error
```

## 说明

解码结果将超出 `max-output-size`，或 `expected-output-size` 本身已超过上限时，发出此条件。限额按解码后的字节数计算。应根据目标可接收的数据量设定上限。

## 示例

需要输出三个字节的块会超过两个字节的上限。

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "4b4c4a0600")
                             :max-output-size 2)
;; signals han.deflate:deflate-limit-error
```

区分超限的长度声明与其他解码错误。

```lisp
(handler-case
    (han.deflate:inflate-octets (han.digest:hex-to-octets "4b4c4a0600")
                                :expected-output-size 3 :max-output-size 2)
  (han.deflate:deflate-limit-error () :over-budget)
  (han.deflate:deflate-error () :invalid-data))
;; => :OVER-BUDGET
```

[`deflate-error`](deflate-error.zh-CN.md) · [`inflate-octets`](inflate-octets.zh-CN.md) · [`map-inflated-chunks`](map-inflated-chunks.zh-CN.md) · [源码](../../../deflate/package.lisp) · [索引](../README.zh-CN.md)
