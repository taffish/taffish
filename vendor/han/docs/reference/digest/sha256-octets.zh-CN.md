# `han.digest:sha256-octets`

[English](sha256-octets.md)

*函数*

## 语法

```text
(han.digest:sha256-octets bytes &key (start 0) end (format :hex)) → digest
```

## 说明

对指定范围的原始字节计算 SHA-256。输入应为 `(vector (unsigned-byte 8))`。范围包含 `start`，不含 `end`，默认终点为向量的有效长度。范围非法时报错。默认的 `:format :hex` 返回 64 个小写十六进制字符。使用 `:format :octets` 得到新建的 32 字节向量。其他输出格式会触发 `type-error`。

## 示例

对 `abc` 的三个 ASCII 字节计算摘要。

```lisp
(han.digest:sha256-octets (han.digest:hex-to-octets "616263"))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

跳过首尾各一个字节，查看二进制摘要的前四个字节。

```lisp
(let* ((frame (han.digest:hex-to-octets "ff61626300"))
       (hash (han.digest:sha256-octets frame :start 1 :end 4 :format :octets)))
  (coerce (subseq hash 0 4) 'list))
;; => (186 120 22 191)
```

空区间得到零字节输入的摘要。

```lisp
(han.digest:sha256-octets (han.digest:hex-to-octets "ff") :start 1)
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

[`sha256-string`](sha256-string.zh-CN.md) · [`sha256-stream`](sha256-stream.zh-CN.md) · [`sha256-update`](sha256-update.zh-CN.md) · [`hex-to-octets`](hex-to-octets.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
