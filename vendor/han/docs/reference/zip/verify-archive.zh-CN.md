# `han.zip:verify-archive`

[English](verify-archive.md)

*函数*

## 语法

```text
(han.zip:verify-archive archive) → entry-count, byte-count
```

## 说明

逐一读取全部成员，核对各成员的压缩数据边界、解码后长度和 CRC-32。依次返回通过校验的成员数和解码后的总字节数。遇到首个损坏的成员时会触发 `zip-integrity-error` 并停止验证。读取过程中无须保留全部内容或将文件写到磁盘。此操作检查 ZIP 内部完整性。确认收到的是预期归档还需核对可信来源的外部摘要。在关闭的归档上调用此函数会触发 [`zip-state-error`](zip-state-error.zh-CN.md)。

## 示例

统计全部成员，空文件也计入成员数。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

空归档的成员数和解码后字节数都为零。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (0 0)
```

任一成员损坏都会导致整包校验失败。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-integrity-error
```

[`read-entry`](read-entry.zh-CN.md) · [`map-entry-chunks`](map-entry-chunks.zh-CN.md) · [`zip-integrity-error`](zip-integrity-error.zh-CN.md) · [`han.digest:sha256-file`](../digest/sha256-file.zh-CN.md) · [源码](../../../zip/reader.lisp) · [索引](../README.zh-CN.md)
