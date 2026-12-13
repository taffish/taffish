# `han.zip:read-entry`

[English](read-entry.md)

*函数*

## 语法

```text
(han.zip:read-entry archive name) → octets
```

## 说明

按传入的字符串精确匹配成员名，只解码该成员。检查压缩数据边界、解码后长度和 CRC-32 后才返回新建的字节向量。找不到成员会触发 [`zip-entry-not-found`](zip-entry-not-found.zh-CN.md)，内容损坏会触发 `zip-integrity-error`。若不便在内存中保留完整结果，可以使用 `map-entry-chunks`。在关闭的归档上调用此函数会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。

## 示例

读取原样存储的三个字节，不做文本转码。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (coerce (han.zip:read-entry archive "note.txt") 'list)))
;; => (72 97 110)
```

用完整名称读取 DEFLATE 成员并计算校验值。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.digest:crc32-octets (han.zip:read-entry archive "data/repeat.bin"))))
;; => #x48B1FC81
```

成员内容在 CRC 记录后被改动，读取时会报错。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "note.txt")))
;; signals han.zip:zip-integrity-error
```

[`find-entry`](find-entry.zh-CN.md) · [`map-entry-chunks`](map-entry-chunks.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [`zip-integrity-error`](zip-integrity-error.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
