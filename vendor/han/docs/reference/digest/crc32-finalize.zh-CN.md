# `han.digest:crc32-finalize`

[English](crc32-finalize.md)

*函数*

## 语法

```text
(han.digest:crc32-finalize context) → checksum
```

## 说明

结束计算并返回所有已提交字节的 CRC-32。结果是 32 位无符号整数。只有在文件中读写这个字段时才需要处理字节序。重复调用会得到相同数值。此后再次更新会报错。

## 示例

连续读取两次结果，确认校验值稳定。

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "616263"))
  (list (han.digest:crc32-finalize ctx) (han.digest:crc32-finalize ctx)))
;; => (#x352441C2 #x352441C2)
```

将结果拆成 ZIP 字段使用的小端字节序。

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "313233343536373839"))
  (let ((crc (han.digest:crc32-finalize ctx)))
    (loop for shift below 32 by 8 collect (ldb (byte 8 shift) crc))))
;; => (#x26 #x39 #xF4 #xCB)
```

[`make-crc32-context`](make-crc32-context.zh-CN.md) · [`crc32-update`](crc32-update.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
