# `han.digest:make-sha256-context`

[English](make-sha256-context.md)

*函数*

## 语法

```text
(han.digest:make-sha256-context) → context
```

## 说明

创建独立的 SHA-256 上下文，表示一条尚未接收数据的消息。依次调用 `sha256-update` 送入各块，最后调用 `sha256-finalize` 取得摘要。每条新消息都使用新的上下文。

## 示例

直接结束计算，得到空消息的摘要。

```lisp
(han.digest:sha256-finalize (han.digest:make-sha256-context))
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

分别维护两条消息，向其中一条追加数据时不会影响另一条。

```lisp
(let ((a (han.digest:make-sha256-context))
      (b (han.digest:make-sha256-context)))
  (han.digest:sha256-update a (han.digest:hex-to-octets "616263"))
  (list (string= (han.digest:sha256-finalize a) (han.digest:sha256-string "abc"))
        (string= (han.digest:sha256-finalize b) (han.digest:sha256-string ""))))
;; => (T T)
```

[`sha256-update`](sha256-update.zh-CN.md) · [`sha256-finalize`](sha256-finalize.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
