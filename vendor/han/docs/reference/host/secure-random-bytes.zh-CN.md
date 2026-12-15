# `han.host:secure-random-bytes`

[English](secure-random-bytes.md)

*函数*

## 语法

```text
(han.host:secure-random-bytes count) → octets
```

## 说明

从操作系统取得指定数量的字节，返回新建的 `(vector (unsigned-byte 8))`。零对应空向量。负数或非整数触发 `type-error`。请求长度须能分配为向量。

x86-64 Linux 直接调用内核的 `getrandom`（标志为 0），系统随机源初始化前可能等待。macOS 使用 `getentropy`。每次至多请求 256 字节，短读后继续读取，中断时重试。缺少系统调用、零进度或其他错误触发操作为 `:entropy` 的 `file-operation-error`。不会返回部分结果，也不会改用 Lisp 伪随机数。

## 示例

检查需要多次系统调用的结果类型和长度。

```lisp
(let ((data (han.host:secure-random-bytes 257)))
  (list (typep data '(vector (unsigned-byte 8))) (length data)))
;; => (T 257)
```

请求空向量。

```lisp
(length (han.host:secure-random-bytes 0))
;; => 0
```

拒绝负数长度。

```lisp
(han.host:secure-random-bytes -1)
;; signals type-error
```

[`han.host:make-private-directory`](make-private-directory.zh-CN.md) · [`han.host:file-operation-error`](file-operation-error.zh-CN.md) · [源码](../../../host/files.lisp) · [索引](../README.zh-CN.md)
