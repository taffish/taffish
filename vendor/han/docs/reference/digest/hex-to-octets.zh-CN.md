# `han.digest:hex-to-octets`

[English](hex-to-octets.md)

*函数*

## 语法

```text
(han.digest:hex-to-octets text) → bytes
```

## 说明

将成对的 ASCII 十六进制数字解码成新的 `(vector (unsigned-byte 8))`，字母大小写均可。奇数位、`0x` 前缀、空白或其他非十六进制字符都会触发错误。空字符串得到零长度向量。

## 示例

查看大小写混用的字符串对应的字节值。

```lisp
(coerce (han.digest:hex-to-octets "00aBfF") 'list)
;; => (0 171 255)
```

统一字母大小写，并保留前导零。

```lisp
(han.digest:octets-to-hex (han.digest:hex-to-octets "000ABC"))
;; => "000abc"
```

末尾只有半个字节时会报错。

```lisp
(han.digest:hex-to-octets "123")
;; signals simple-error
```

[`octets-to-hex`](octets-to-hex.zh-CN.md) · [`sha256-octets`](sha256-octets.zh-CN.md) · [源码](../../../digest/core.lisp) · [索引](../README.zh-CN.md)
