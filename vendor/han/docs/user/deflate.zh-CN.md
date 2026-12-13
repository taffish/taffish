# han.deflate · 按指定边界解码 raw DEFLATE

[用户手册](README.zh-CN.md) · [English](deflate.md) · [本包符号参考](../reference/README.zh-CN.md#deflate)

当外层协议已经给出一条 raw DEFLATE 流的准确起止位置时，可以使用 `han.deflate`。读取 ZIP 文件时，用 [han.zip](zip.zh-CN.md) 定位边界并校验成员 CRC。原始解码器支持未压缩块、固定和动态 Huffman 编码、多块以及 32 KiB 历史窗口。它不解析 gzip 或 zlib 封装，也不提供压缩写入。

## 解码字节向量中的一个字段

下面的压缩流位于一个字节的标识和一个字节的尾部字段之间。传入从下标 1 开始、不含下标 6 的区间。第二个返回值是消耗的压缩字节数。区间之外的字节不会参与解码。

```lisp
(let ((frame (han.digest:hex-to-octets "ff4b4c4a0600ee")))
  (multiple-value-bind (bytes consumed)
      (han.deflate:inflate-octets frame :start 1 :end 6
                                 :max-output-size 8 :expected-output-size 3)
    (list (coerce bytes 'list) consumed)))
;; => ((97 98 99) 5)
```

输入类型为 `(vector (unsigned-byte 8))`。起点默认为零，终点默认为向量有效长度。所选范围须恰好包含一条完整的压缩流。允许最后一个字节留有未使用的位。多出完整字节、缺少结束码或引用了历史窗口中不存在的数据都会触发 `deflate-error`。字节 `03 00` 可以解码为空结果。完全没有输入字节则属于截断。

## 为下一条记录保留输入

以 `(unsigned-byte 8)` 为元素类型打开二进制流。`input-size` 是从当前位置算起的非负字节数。传入准确的压缩长度，解码器就不会越界读取。输入流和输出流均由调用者负责关闭。

流实际报告的元素类型必须等价于 `(unsigned-byte 8)`。逐块读取前，Han 先把回调解析为函数。可以传函数或指向普通函数的符号。即使没有输出也必须提供有效回调，空输出时不会调用它。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff414243ee") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream target :element-type '(unsigned-byte 8))
      (multiple-value-bind (written consumed)
          (han.deflate:inflate-stream in target 8 :max-output-size 3)
        (list written consumed (read-byte in))))))
;; => (3 8 238)
```

这个未压缩块占八个输入字节，产生三个输出字节。下一个字节 `#xEE` 仍然可以读取。解码失败时，输入流可能已读到字段内的某个位置，输出流也可能已有部分数据。若要继续读取下一条记录，请按外层协议重新确定起点。可以先写入临时目标，等函数成功返回后再正式使用。

## 设置限额并逐块处理

硬上限 `:max-output-size` 默认为 67,108,864 字节（64 MiB）。根据接收方可用资源设定它，不要直接采用未经验证的输入声明。可选的 `:expected-output-size` 指定解码后应有的确切字节数。两者均为非负整数。实际输出或预期长度超过硬上限时触发 `deflate-limit-error`。限额内的长度不匹配触发 `deflate-error`。解码器在写入字面量、复制匹配数据或写出未压缩区间之前检查剩余额度。

长度 258 通常使用码 285。为与 zlib 互通，本实现也接受码 284 后五个附加位全为 1 的表示。两种表示执行相同的长度、距离和输出限额检查。

只需要校验值时，可直接消费数据块。回调收到可复用的缓冲区、包含在内的起点和不包含在内的终点。仅读取给定区间，需要保留数据时先复制。下面逐块更新 CRC，无须保存完整的解码结果。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "4b4c4a4ec48d00") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((crc (han.digest:make-crc32-context)))
      (multiple-value-bind (written consumed)
          (han.deflate:map-inflated-chunks
           (lambda (buffer start end)
             (han.digest:crc32-update crc buffer :start start :end end))
           in 7 :max-output-size 64 :expected-output-size 30)
        (list written consumed (han.digest:crc32-finalize crc))))))
;; => (30 7 #x48B1FC81)
```

请勿修改或保留缓冲区。Han 忽略回调的返回值，回调发出的错误会原样传递。即使回调成功，压缩流的结束位置或长度仍可能有误。整个操作失败时应丢弃此前的临时结果。原始 DEFLATE 流本身不带校验值，计算出的摘要需要与外部可信值比较。

## 公开接口

| 操作 | 约定 |
| --- | --- |
| [`inflate-octets`](../reference/deflate/inflate-octets.zh-CN.md) | 返回新建的结果向量和消耗的压缩字节数。 |
| [`inflate-stream`](../reference/deflate/inflate-stream.zh-CN.md) | 从输入流解码至输出流，返回写出和消耗的字节数。 |
| [`map-inflated-chunks`](../reference/deflate/map-inflated-chunks.zh-CN.md) | 逐块调用函数，返回交付和消耗的字节数。 |
| [`deflate-error`](../reference/deflate/deflate-error.zh-CN.md) | 捕获非法编码、截断、输入多余或长度不符。 |
| [`deflate-limit-error`](../reference/deflate/deflate-limit-error.zh-CN.md) | 若要单独报告超限，先捕获该子类型，再处理 `deflate-error`。 |
| [`help`](../reference/deflate/help.zh-CN.md) · [`version`](../reference/deflate/version.zh-CN.md) | 返回内置帮助或版本字符串。流参数传 `nil` 时不打印。 |

[导出列表](../../deflate/package.lisp) · [位读取与码表](../../deflate/codes.lisp) · [解码器](../../deflate/inflate.lisp) · [回归测试](../../deflate/test.lisp)
