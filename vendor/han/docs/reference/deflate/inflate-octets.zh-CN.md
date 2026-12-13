# `han.deflate:inflate-octets`

[English](inflate-octets.md)

*函数*

## 语法

```text
(han.deflate:inflate-octets bytes &key (start 0) end (max-output-size 67108864) expected-output-size) → octets, consumed
```

## 说明

从 `(vector (unsigned-byte 8))` 中解码一条原始 DEFLATE 流。所选区间包含 `start`，不含 `end`，默认终点为向量的有效长度。区间无效时会在解码前报错。只传入压缩数据，去掉 gzip 或 zlib 封装。成功时依次返回解码后的字节向量和消耗的压缩字节数。

默认最多输出 64 MiB。提供 `expected-output-size` 时，解码结果的字节数必须与它相等。数据非法、截断、多出完整的尾随字节或实际长度不符都会触发 `deflate-error`。输出超限或预期长度超过上限时触发 `deflate-limit-error`。

## 示例

解码以短 Huffman 码结束的数据，并核对消耗的压缩字节数。

```lisp
(let ((bytes (han.digest:hex-to-octets "9b3071d2e4295301")))
  (multiple-value-bind (data used)
      (han.deflate:inflate-octets bytes :expected-output-size 6)
    (list (han.digest:octets-to-hex data) used)))
;; => ("909192939495" 8)
```

指定压缩区间，排除帧首和帧尾的字节。

```lisp
(let ((frame (han.digest:hex-to-octets "ff4b4c4a0600ee")))
  (coerce (han.deflate:inflate-octets frame :start 1 :end 6) 'list))
;; => (97 98 99)
```

空消息的压缩数据只占两个字节。区间内多出一个字节会报错。

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "030000"))
;; signals han.deflate:deflate-error
```

[`inflate-stream`](inflate-stream.zh-CN.md) · [`map-inflated-chunks`](map-inflated-chunks.zh-CN.md) · [`deflate-error`](deflate-error.zh-CN.md) · [`deflate-limit-error`](deflate-limit-error.zh-CN.md) · [源码](../../../deflate/inflate.lisp) · [索引](../README.zh-CN.md)
