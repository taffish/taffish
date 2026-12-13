# `han.digest:sha256-string`

[简体中文](sha256-string.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-string string &key (format :hex)) → digest
```

## Description

Hash the UTF-8 encoding of `string`. Han preserves line endings, a leading U+FEFF and the original Unicode sequence. A character with no Unicode scalar mapping signals an error. The default `:format :hex` returns 64 lowercase hexadecimal digits. Use `:format :octets` for a fresh vector of 32 bytes. Other formats signal `type-error`.

## Examples

Compare Chinese text with its six explicit UTF-8 bytes.

```lisp
(string= (han.digest:sha256-string "汉字")
         (han.digest:sha256-octets (han.digest:hex-to-octets "e6b189e5ad97")))
;; => T
```

An explicit CR followed by LF contributes two bytes to the digest.

```lisp
(han.digest:sha256-string (coerce '(#\Return #\Linefeed) 'string))
;; => "7eb70257593da06f682a3ddda54a9d260d4fc514f645237f5ca74b08f8da61a6"
```

Request bytes for a protocol field, then render them as text for inspection.

```lisp
(han.digest:octets-to-hex (han.digest:sha256-string "abc" :format :octets))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

[`sha256-octets`](sha256-octets.md) · [`sha256-file`](sha256-file.md) · [`octets-to-hex`](octets-to-hex.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)
