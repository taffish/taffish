# `han.digest:crc32-octets`

[English](crc32-octets.md)

*函数*

## 语法

```text
(han.digest:crc32-octets bytes &key (start 0) end) → checksum
```

## 说明

对指定范围计算 ZIP 使用的 CRC-32/ISO-HDLC。输入应为 `(vector (unsigned-byte 8))`。范围包含 `start`，不含 `end`，默认终点为向量的有效长度。范围非法时报错。结果是 32 位无符号整数。只有在文件中读写这个字段时才需要处理字节序。

## 示例

验证 ASCII 字符串 `123456789` 的标准校验值。

```lisp
(han.digest:crc32-octets (han.digest:hex-to-octets "313233343536373839"))
;; => #xCBF43926
```

略过帧头、帧尾，对中间两个字节计算校验值。

```lisp
(let ((frame (han.digest:hex-to-octets "aa00ffbb")))
  (han.digest:crc32-octets frame :start 1 :end 3))
;; => #x6CDBFD72
```

[`crc32-update`](crc32-update.zh-CN.md) · [`crc32-stream`](crc32-stream.zh-CN.md) · [`hex-to-octets`](hex-to-octets.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
