# `han.deflate:map-inflated-chunks`

[English](map-inflated-chunks.md)

*函数*

## 语法

```text
(han.deflate:map-inflated-chunks function input input-size &key (max-output-size 67108864) expected-output-size) → written, consumed
```

## 说明

从二进制输入流当前位置解码恰好 `input-size` 个压缩字节。每次调用 `function` 时传入 `buffer`、`start` 和 `end`。读取从 `start` 开始、不含 `end` 的区间。解码器会复用缓冲区，回调应当场使用或复制数据，不得修改或保留该缓冲区。由调用者关闭流。依次返回交给回调的总字节数和消耗的压缩字节数。

默认最多输出 64 MiB。提供 `expected-output-size` 时，解码结果的字节数必须与它相等。数据非法、截断、多出完整的尾随字节或实际长度不符都会触发 `deflate-error`。输出超限或预期长度超过上限时触发 `deflate-limit-error`。解码全部成功后才能确认之前回调的处理结果。

输入流实际报告的元素类型须等价于 `(unsigned-byte 8)`。传入函数或命名普通函数的符号。读取前先解析回调，即使输出为空也会检查它。空输出不会调用回调。

Han 忽略回调的返回值，回调发出的错误会原样传递。操作失败时，输入流可能已在指定区间内前进，不能假定它正好停在下一条记录的起点。

## 示例

逐块更新 CRC-32，无须保存全部解码结果。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "4b4c4a0600") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((crc (han.digest:make-crc32-context)))
      (han.deflate:map-inflated-chunks
       (lambda (buffer start end)
         (han.digest:crc32-update crc buffer :start start :end end))
       in 5 :expected-output-size 3)
      (han.digest:crc32-finalize crc))))
;; => #x352441C2
```

需要保留片段时先复制，再核对各片段的总字节数。示例不依赖具体分块方式。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "9b3071d2e4295301") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((parts nil))
      (multiple-value-bind (written used)
          (han.deflate:map-inflated-chunks
           (lambda (buffer start end)
             (push (subseq buffer start end) parts))
           in 8 :max-output-size 6)
        (list written used (reduce #'+ parts :key #'length))))))
;; => (6 8 6)
```

[`inflate-stream`](inflate-stream.zh-CN.md) · [`inflate-octets`](inflate-octets.zh-CN.md) · [`han.digest:crc32-update`](../digest/crc32-update.zh-CN.md) · [源码](../../../deflate/inflate.lisp) · [索引](../README.zh-CN.md)
