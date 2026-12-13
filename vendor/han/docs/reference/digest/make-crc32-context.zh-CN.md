# `han.digest:make-crc32-context`

[English](make-crc32-context.md)

*函数*

## 语法

```text
(han.digest:make-crc32-context) → context
```

## 说明

创建 CRC-32/ISO-HDLC 上下文。用 `crc32-update` 依次追加字节，最后用 `crc32-finalize` 读取校验值。每个上下文独立记录一条消息。

## 示例

尚未放入数据就结束，得到空消息的校验值。

```lisp
(han.digest:crc32-finalize (han.digest:make-crc32-context))
;; => 0
```

在循环内为每条记录创建独立上下文。

```lisp
(loop for record in '("616263" "00ff")
      for ctx = (han.digest:make-crc32-context)
      do (han.digest:crc32-update ctx (han.digest:hex-to-octets record))
      collect (han.digest:crc32-finalize ctx))
;; => (#x352441C2 #x6CDBFD72)
```

[`crc32-update`](crc32-update.zh-CN.md) · [`crc32-finalize`](crc32-finalize.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
