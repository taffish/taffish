# `han.zip:entry-crc32`

[English](entry-crc32.md)

*函数*

## 语法

```text
(han.zip:entry-crc32 entry) → checksum
```

## 说明

返回目录中记录的原始内容 CRC-32/ISO-HDLC 校验值，类型为 32 位无符号整数。读取成员或验证归档时才会对内容重新计算 CRC 并核对。

## 示例

只查看记录的校验值，不读成员内容。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-crc32 (han.zip:find-entry archive "note.txt"))))
;; => #x572413D3
```

用读取到的字节再次计算校验值。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((name "data/repeat.bin"))
      (= (han.zip:entry-crc32 (han.zip:find-entry archive name))
         (han.digest:crc32-octets (han.zip:read-entry archive name))))))
;; => T
```

[`read-entry`](read-entry.zh-CN.md) · [`verify-archive`](verify-archive.zh-CN.md) · [`han.digest:crc32-octets`](../digest/crc32-octets.zh-CN.md) · [源码](../../../zip/directory.lisp) · [索引](../README.zh-CN.md)
