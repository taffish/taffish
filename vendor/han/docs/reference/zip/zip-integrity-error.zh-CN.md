# `han.zip:zip-integrity-error`

[English](zip-integrity-error.md)

*条件类型*

## 语法

```text
han.zip:zip-integrity-error  <:  han.zip:zip-error
```

## 说明

成员内容校验失败时发出此条件，例如 raw DEFLATE 数据非法、解码后长度不符或 CRC 不匹配。打开归档时只核对结构和范围，之后读取成员仍可能遇到内容错误。

## 示例

读取被改动的第一个成员并捕获 CRC 错误。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (handler-case (han.zip:read-entry archive "note.txt")
      (han.zip:zip-integrity-error () :discard))))
;; => :DISCARD
```

另一个成员仍可单独读取，但整包校验会发现损坏。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (assert (= 30 (length (han.zip:read-entry archive "data/repeat.bin"))))
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-integrity-error
```

[`read-entry`](read-entry.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [`zip-error`](zip-error.zh-CN.md) · [源码](../../../zip/package.lisp) · [索引](../README.zh-CN.md)
