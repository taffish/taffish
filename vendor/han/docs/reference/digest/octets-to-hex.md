# `han.digest:octets-to-hex`

[简体中文](octets-to-hex.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:octets-to-hex bytes) → string
```

## Description

Encode a `(vector (unsigned-byte 8))` in input order. Every byte contributes exactly two lowercase hexadecimal digits, including leading zeros. An empty vector yields the empty string.

## Examples

Render bytes that include a leading zero and a single-digit value.

```lisp
(han.digest:octets-to-hex
 (make-array 4 :element-type '(unsigned-byte 8) :initial-contents '(0 5 16 255)))
;; => "000510ff"
```

Turn a binary SHA-256 result into the default text form.

```lisp
(han.digest:octets-to-hex (han.digest:sha256-string "abc" :format :octets))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

[`hex-to-octets`](hex-to-octets.md) · [`sha256-octets`](sha256-octets.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)
