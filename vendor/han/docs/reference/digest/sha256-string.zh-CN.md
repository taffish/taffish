# `han.digest:sha256-string`

[English](sha256-string.md)

*函数*

## 语法

```text
(han.digest:sha256-string string &key (format :hex)) → digest
```

## 说明

按 UTF-8 编码后计算摘要。保留原始换行、开头已有的 U+FEFF 和原有的 Unicode 序列。遇到无法映射到 Unicode 标量的字符时报错。默认的 `:format :hex` 返回 64 个小写十六进制字符。使用 `:format :octets` 得到新建的 32 字节向量。其他输出格式会触发 `type-error`。

## 示例

核对两个汉字与对应的六个 UTF-8 字节。

```lisp
(string= (han.digest:sha256-string "汉字")
         (han.digest:sha256-octets (han.digest:hex-to-octets "e6b189e5ad97")))
;; => T
```

显式传入回车和换行，两个字节都参与计算。

```lisp
(han.digest:sha256-string (coerce '(#\Return #\Linefeed) 'string))
;; => "7eb70257593da06f682a3ddda54a9d260d4fc514f645237f5ca74b08f8da61a6"
```

取得协议字段需要的二进制结果，再转成十六进制文本核对。

```lisp
(han.digest:octets-to-hex (han.digest:sha256-string "abc" :format :octets))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

[`sha256-octets`](sha256-octets.zh-CN.md) · [`sha256-file`](sha256-file.zh-CN.md) · [`octets-to-hex`](octets-to-hex.zh-CN.md) · [源码](../../../digest/sha256.lisp) · [索引](../README.zh-CN.md)
