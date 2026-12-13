# `han.digest:sha256-update`

[English](sha256-update.md)

*函数*

## 语法

```text
(han.digest:sha256-update context bytes &key (start 0) end) → context
```

## 说明

将选中的字节追加到尚未结束的 SHA-256 上下文，返回该上下文本身。输入应为 `(vector (unsigned-byte 8))`。范围包含 `start`，不含 `end`，默认终点为向量的有效长度。范围非法时报错。空区间不改变状态。累计长度必须小于 2^61 字节。结束后再次更新会报错，即使传入空区间也一样。

## 示例

把连续两段按顺序送入同一上下文。

```lisp
(let ((ctx (han.digest:make-sha256-context))
      (bytes (han.digest:hex-to-octets "616263")))
  (han.digest:sha256-update ctx bytes :end 1)
  (han.digest:sha256-update ctx bytes :start 1)
  (han.digest:sha256-finalize ctx))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

跳过前缀，把更新后的上下文直接交给结束函数。

```lisp
(let ((chunk (han.digest:hex-to-octets "ff00ff")))
  (han.digest:sha256-finalize
   (han.digest:sha256-update (han.digest:make-sha256-context) chunk :start 1)))
;; => "06eb7d6a69ee19e5fbdf749018d3d2abfa04bcbd1365db312eb86dc7169389b8"
```

计算结束后，追加空数据也会报错。

```lisp
(let ((ctx (han.digest:make-sha256-context)))
  (han.digest:sha256-finalize ctx)
  (han.digest:sha256-update ctx (han.digest:hex-to-octets "")))
;; signals simple-error
```

[`make-sha256-context`](make-sha256-context.zh-CN.md) · [`sha256-finalize`](sha256-finalize.zh-CN.md) · [`sha256-octets`](sha256-octets.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
