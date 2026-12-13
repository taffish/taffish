# `han.digest:octets-to-hex`

[English](octets-to-hex.md)

*函数*

## 语法

```text
(han.digest:octets-to-hex bytes) → string
```

## 说明

按输入顺序将 `(vector (unsigned-byte 8))` 转成小写十六进制字符串。每字节固定占两位，保留前导零。空向量得到空字符串。

## 示例

保留首字节的零值，也保留单个数字前的补零。

```lisp
(han.digest:octets-to-hex
 (make-array 4 :element-type '(unsigned-byte 8) :initial-contents '(0 5 16 255)))
;; => "000510ff"
```

把二进制 SHA-256 摘要转换成默认的文本形式。

```lisp
(han.digest:octets-to-hex (han.digest:sha256-string "abc" :format :octets))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

[`hex-to-octets`](hex-to-octets.zh-CN.md) · [`sha256-octets`](sha256-octets.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
