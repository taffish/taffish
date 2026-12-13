# `han.digest:crc32-stream`

[English](crc32-stream.md)

*函数*

## 语法

```text
(han.digest:crc32-stream stream) → checksum
```

## 说明

从二进制输入流的当前位置开始分块读取，直到流末尾，计算 CRC-32/ISO-HDLC。输入流的元素类型应为 `(unsigned-byte 8)`，以流实际报告的元素类型为准。字符流和保留较窄位宽的流会在读取前报错。由调用者关闭流。结果是 32 位无符号整数。只有在文件中读写这个字段时才需要处理字节序。

## 示例

先取出应用标识，再校验余下的字节。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "fe00ff") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (list (read-byte in) (han.digest:crc32-stream in))))
;; => (254 #x6CDBFD72)
```

第一次计算后流停在末尾，再计算一次时空后缀的校验值为零。

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (list (han.digest:crc32-stream in)
          (han.digest:crc32-stream in)
          (open-stream-p in))))
;; => (#x352441C2 0 T)
```

[`crc32-file`](crc32-file.zh-CN.md) · [`crc32-update`](crc32-update.zh-CN.md) · [`crc32-finalize`](crc32-finalize.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
