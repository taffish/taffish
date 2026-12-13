# `han.digest:crc32-update`

[English](crc32-update.md)

*函数*

## 语法

```text
(han.digest:crc32-update context bytes &key (start 0) end) → context
```

## 说明

更新尚未结束的 CRC-32/ISO-HDLC 上下文，返回该上下文本身。输入应为 `(vector (unsigned-byte 8))`。范围包含 `start`，不含 `end`，默认终点为向量的有效长度。范围非法时报错。空区间不改变校验值。结束后再次更新会报错，即使传入空区间也一样。

## 示例

分两个缓冲区送入 `123456789`。

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "31323334"))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "3536373839"))
  (han.digest:crc32-finalize ctx))
;; => #xCBF43926
```

直接选出负载所在的区间，免去复制。

```lisp
(let ((ctx (han.digest:make-crc32-context))
      (frame (han.digest:hex-to-octets "ff61626300")))
  (han.digest:crc32-finalize
   (han.digest:crc32-update ctx frame :start 1 :end 4)))
;; => #x352441C2
```

结束后的上下文无法接收新数据。

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-finalize ctx)
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "01")))
;; signals simple-error
```

[`make-crc32-context`](make-crc32-context.zh-CN.md) · [`crc32-finalize`](crc32-finalize.zh-CN.md) · [`crc32-octets`](crc32-octets.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
