# `han.deflate:inflate-stream`

[English](inflate-stream.md)

*函数*

## 语法

```text
(han.deflate:inflate-stream input output input-size &key (max-output-size 67108864) expected-output-size) → written, consumed
```

## 说明

从二进制输入流的当前位置解码恰好 `input-size` 个 raw DEFLATE 字节，把结果写入二进制输出流。两个流均由调用者管理。依次返回写出的解码字节数和消耗的压缩字节数。读取不会越过指定范围。失败时不会回退输入流，也不保证已经读到区间末尾。

默认最多输出 64 MiB。提供 `expected-output-size` 时，解码结果的字节数必须与它相等。数据非法、截断、多出完整的尾随字节或实际长度不符都会触发 `deflate-error`。输出超限或预期长度超过上限时触发 `deflate-limit-error`。出错时 `output` 里可能已有部分内容。应在成功返回后再发布目标文件。

输入和输出流的实际元素类型都必须等价于 `(unsigned-byte 8)`。字符流和保留较窄位宽的流会在读取前触发错误。

## 示例

解码一个未压缩块，保留后面属于下一条记录的字节。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff414243ee") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (multiple-value-bind (written used) (han.deflate:inflate-stream in out 8)
        (list written used (read-byte in))))))
;; => (3 8 238)
```

此块声明含三个原始字节，实际只剩一个。读取不足会报错。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff41") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (han.deflate:inflate-stream in out 6))))
;; signals han.deflate:deflate-error
```

允许输出零字节时，仍可解码压缩后的空消息。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "0300") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (multiple-value-list (han.deflate:inflate-stream in out 2 :max-output-size 0)))))
;; => (0 2)
```

[`map-inflated-chunks`](map-inflated-chunks.zh-CN.md) · [`inflate-octets`](inflate-octets.zh-CN.md) · [`deflate-error`](deflate-error.zh-CN.md) · [源码](../../../deflate/inflate.lisp) · [索引](../README.zh-CN.md)
