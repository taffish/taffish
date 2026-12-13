# `han.digest:sha256-finalize`

[English](sha256-finalize.md)

*函数*

## 语法

```text
(han.digest:sha256-finalize context &key (format :hex)) → digest
```

## 说明

结束一条 SHA-256 消息的计算。默认的 `:format :hex` 返回 64 个小写十六进制字符。使用 `:format :octets` 得到新建的 32 字节向量。如果输出格式无效，会触发 `type-error`，尚未封存的上下文仍可继续更新。可以重复调用并切换输出格式。修改已返回的结果不会改变保存的摘要。此后再调用 `sha256-update` 会报错。

## 示例

分两次追加字节后读取摘要。

```lisp
(let ((ctx (han.digest:make-sha256-context)))
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "6162"))
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "63"))
  (han.digest:sha256-finalize ctx))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

修改二进制副本，再取十六进制结果，确认原摘要仍然有效。

```lisp
(let* ((ctx (han.digest:make-sha256-context))
       (bytes (han.digest:sha256-finalize ctx :format :octets)))
  (setf (aref bytes 0) 0)
  (han.digest:sha256-finalize ctx :format :hex))
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

[`make-sha256-context`](make-sha256-context.zh-CN.md) · [`sha256-update`](sha256-update.zh-CN.md) · [`octets-to-hex`](octets-to-hex.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
