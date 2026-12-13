# `han.deflate:deflate-error`

[English](deflate-error.md)

*条件类型*

## 语法

```text
han.deflate:deflate-error  <:  simple-error
```

## 说明

捕获此条件可以处理 raw DEFLATE 解码失败，涵盖非法编码、无效的回溯引用、截断、尾随字节及长度不符。子类型 `deflate-limit-error` 表示超出资源限制。需要区分时，先处理该子类型。

为与 zlib 互通，长度码 284 的五个附加位全为 1 时，解码器与码 285 一样按 258 字节处理。这种写法仍受历史距离和输出上限检查。

参数错误、流读写错误以及回调自身的错误可能单独向上传递。例如，输出上限为负数时会在解码前触发 `type-error`。

## 示例

回溯引用不能越过已解码数据的起点。

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "030200"))
;; signals han.deflate:deflate-error
```

调用者预期恰好一个字节时，即使空消息本身合法也会拒绝。

```lisp
(handler-case
    (han.deflate:inflate-octets (han.digest:hex-to-octets "0300")
                                :expected-output-size 1)
  (han.deflate:deflate-error () :invalid-data))
;; => :INVALID-DATA
```

[`deflate-limit-error`](deflate-limit-error.zh-CN.md) · [`inflate-octets`](inflate-octets.zh-CN.md) · [`inflate-stream`](inflate-stream.zh-CN.md) · [源码](../../../deflate/package.lisp) · [索引](../README.zh-CN.md)
