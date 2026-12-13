# `han.host:secure-random-bytes`

[English](secure-random-bytes.md)

*函数*

## 语法

```text
(han.host:secure-random-bytes count) → octets
```

## 说明

通过操作系统的 `getentropy` 取得指定数量的字节，返回新建的 `(vector (unsigned-byte 8))`。零对应空向量。负数或非整数触发 `type-error`。请求长度须能分配为向量。

每次系统调用至多获取 256 个字节，必须全部取得才算成功。随机源出错时触发操作为 `:entropy` 的 `file-operation-error`。不会返回部分结果，也不会改用 Lisp 伪随机数。如何编码或使用字节由调用者决定。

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
